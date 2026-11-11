(** Classify a cross-module type as abstract or transparent by reading its
    declaring module's [.cmti]. Pure: uses [Cmt_format.read_cmt] only, never
    [Env] / [Load_path] global state. *)

module Cmt = Ocaml_typing.Cmt_format
module T = Ocaml_typing.Typedtree
module Types = Ocaml_typing.Types
module Ident = Ocaml_typing.Ident

type t = Abstract | Transparent of Types.type_expr list | Unknown

(* The modules and module types the compilation unit under analysis defines
   itself. A module bound here has no interface on disk, so a type it names
   resolves only from the module type the typechecker recorded for the binding.
   Keyed by the binding's source name, which is how [Project_index.Path.name] spells the head
   of such a type's path. *)
type locals = {
  modules : (string, Types.module_type) Hashtbl.t;
  module_types : (string, Types.module_type) Hashtbl.t;
  memo : (string option * string, t) Hashtbl.t;
}

let local_module locals name =
  match locals with None -> None | Some l -> Hashtbl.find_opt l.modules name

let local_module_type locals name =
  match locals with
  | None -> None
  | Some l -> Hashtbl.find_opt l.module_types name

let head path =
  match String.split_on_char '.' path with first :: _ -> first | [] -> path

let names_local locals path =
  match locals with
  | None -> false
  | Some l -> Hashtbl.mem l.modules (head path)

(* [.cmti] basename without extension (e.g. "x509__Key_type") -> path, built
   once per project root from three roots in precedence order: the default
   build context, which a plain [dune build @check] keeps current for every
   in-tree package; the project's install layout; and the opam switch, so
   external (e.g. eio, bytesrw, cmarkit) types resolve too. A root's own
   interfaces win over any later root's, so a stale install never overrides a
   freshly built unit. *)
let indexes : (string, (string, string) Hashtbl.t) Hashtbl.t = Hashtbl.create 4

let is_dir path =
  try Sys.is_directory (Fpath.to_string path) with Sys_error _ -> false

let rec scan tbl ~suffix dir =
  match Sys.readdir (Fpath.to_string dir) with
  | exception Sys_error _ -> ()
  | entries ->
      Array.iter
        (fun entry ->
          let path = Fpath.(dir / entry) in
          if is_dir path then scan tbl ~suffix path
          else if Filename.check_suffix entry suffix then
            (* first writer wins: an earlier root, and a .cmti interface over
               a .cmt implementation *)
            let key = Filename.remove_extension entry in
            if not (Hashtbl.mem tbl key) then
              Hashtbl.replace tbl key (Fpath.to_string path))
        entries

let byte_units acc dir =
  match Sys.readdir (Fpath.to_string dir) with
  | exception Sys_error _ -> acc
  | entries ->
      Array.fold_left
        (fun acc entry ->
          match Filename.extension entry with
          | (".cmti" | ".cmt") as ext ->
              ( ext,
                Filename.remove_extension entry,
                Fpath.(to_string (dir / entry)) )
              :: acc
          | _ -> acc)
        acc entries

(* A directory itself, not a symlink to one: a test's runtime output in the
   build tree can link back to an ancestor. *)
let is_real_dir path =
  match Unix.lstat (Fpath.to_string path) with
  | { Unix.st_kind = Unix.S_DIR; _ } -> true
  | _ -> false
  | exception Unix.Unix_error _ -> false

(* The units of the default context's libraries, as [(extension, name, path)]
   for their [.cmti] and [.cmt] files, in one walk. They sit in [.<lib>.objs/byte]; every other dot
   directory is skipped, among them an executable's [.<exe>.eobjs], which no
   other unit can name, and so is every [_] directory, which dune never builds
   into (a test's [_build/_tests] output). *)
let rec default_units acc dir =
  match Sys.readdir (Fpath.to_string dir) with
  | exception Sys_error _ -> acc
  | entries ->
      Array.fold_left
        (fun acc entry ->
          let path = Fpath.(dir / entry) in
          if String.starts_with ~prefix:"." entry then
            if Filename.check_suffix entry ".objs" then
              byte_units acc Fpath.(path / "byte")
            else acc
          else if String.starts_with ~prefix:"_" entry then acc
          else if is_real_dir path then default_units acc path
          else acc)
        acc entries

(* Two libraries of one workspace may define the same unit name (private test
   helpers often do). Which one a citing unit sees depends on its own load
   path, so such a name is recorded in [ambiguous] and later dropped from the
   index: its types stay unresolved rather than read from the wrong library or
   from an install. *)
let add_default tbl ambiguous units =
  let found = Hashtbl.create 1024 in
  List.iter
    (fun (key, path) ->
      if not (Hashtbl.mem tbl key) then
        match Hashtbl.find_opt found key with
        | None -> Hashtbl.replace found key path
        | Some p when String.equal p path -> ()
        | Some _ -> Hashtbl.replace ambiguous key ())
    units;
  Hashtbl.iter (fun key path -> Hashtbl.replace tbl key path) found

let cmti_index root =
  match Hashtbl.find_opt indexes root with
  | Some tbl -> tbl
  | None ->
      let tbl = Hashtbl.create 4096 and ambiguous = Hashtbl.create 64 in
      let default = Fpath.v (Dune.Root.default_context_dir root) in
      let install =
        Fpath.(v (Dune.Root.build_dir root) / "install" / "default" / "lib")
      in
      let opam = Fpath.(v root / "_opam" / "lib") in
      (* Within a root, .cmti interfaces take priority; .cmt implementations
         then fill in modules that ship no .mli (e.g. eio's Eio__Fs). *)
      let units = default_units [] default in
      List.iter
        (fun suffix ->
          add_default tbl ambiguous
            (List.filter_map
               (fun (ext, key, path) ->
                 if String.equal ext suffix then Some (key, path) else None)
               units))
        [ ".cmti"; ".cmt" ];
      List.iter
        (fun dir ->
          scan tbl ~suffix:".cmti" dir;
          scan tbl ~suffix:".cmt" dir)
        [ install; opam ];
      Hashtbl.iter (fun key () -> Hashtbl.remove tbl key) ambiguous;
      Hashtbl.replace indexes root tbl;
      tbl

(* The member types a transparent declaration exposes: the aliased type for a
   manifest, the field types for a record, the argument types for a variant.
   A caller compares them in turn so a transparent type containing an abstract
   one is still rejected. *)
let decl_member_types (td : Types.type_declaration) =
  match td.Types.type_kind with
  (* Prefer the concrete representation over a manifest: a record/variant
     defined as [type t = M.t = { ... }] exposes its fields here as plain
     types, while the manifest [M.t] is a short sibling path we may not be
     able to resolve. *)
  | Types.Type_record (labels, _) ->
      List.map (fun (l : Types.label_declaration) -> l.ld_type) labels
  | Types.Type_variant (cstrs, _) ->
      List.concat_map
        (fun (cd : Types.constructor_declaration) ->
          match cd.cd_args with
          | Types.Cstr_tuple types -> types
          | Types.Cstr_record labels ->
              List.map (fun (l : Types.label_declaration) -> l.ld_type) labels)
        cstrs
  | Types.Type_abstract _ | Types.Type_open -> (
      match td.type_manifest with Some ty -> [ ty ] | None -> [])

(* A private type still exposes its representation (you may read it, only not
   build it), so its members are visible and comparing it structurally is as
   safe as the members allow - recurse rather than reject outright. *)
let classify_decl (td : Types.type_declaration) =
  match (td.Types.type_kind, td.type_manifest) with
  | Types.Type_abstract _, None -> Abstract
  | _ -> Transparent (decl_member_types td)

let memo : (string * string option * string, t) Hashtbl.t = Hashtbl.create 256

(* The library wrapper is lowercased, but a compiler-mangled component like
   "Eio__File" keeps its module suffix: lowercase only up to the first "__".
   "Eio__" is the namespace marker for library eio: strip the trailing "__" so
   it resolves to eio.cmti (its submodules live inside it). *)
let mangle_lib first =
  let n = String.length first in
  let first =
    if n >= 2 && String.equal (String.sub first (n - 2) 2) "__" then
      String.sub first 0 (n - 2)
    else first
  in
  match String.index_opt first '_' with
  | Some i
    when i + 1 < String.length first && Char.equal first.[i + 1] '_' && i > 0 ->
      String.lowercase_ascii (String.sub first 0 i)
      ^ String.sub first i (String.length first - i)
  | _ -> String.lowercase_ascii first

(* Joining a "Eio__" wrapper with the next module yields "eio____File"; a
   compilation-unit name never has three underscores in a row, so fold any
   such run back to two. *)
let collapse_underscores s =
  let buf = Buffer.create (String.length s) in
  let n = String.length s in
  let i = ref 0 in
  while !i < n do
    if Char.equal s.[!i] '_' then (
      let j = ref !i in
      while !j < n && Char.equal s.[!j] '_' do
        incr j
      done;
      let run = !j - !i in
      Buffer.add_string buf (if run >= 3 then "__" else String.make run '_');
      i := !j)
    else (
      Buffer.add_char buf s.[!i];
      incr i)
  done;
  Buffer.contents buf

let path_parts p = String.split_on_char '.' (Ocaml_typing.Path.name p)

(* Read the unit's own module and module-type bindings. Only the top level is
   recorded: a nested module is reached by navigating the enclosing binding's
   module type, which the resolver below already does for a submodule path. *)
let locals tree =
  let modules = Hashtbl.create 16 and module_types = Hashtbl.create 8 in
  let add tbl name mty =
    match name with Some n -> Hashtbl.replace tbl n mty | None -> ()
  in
  let add_modtype (mtd : T.module_type_declaration) =
    match mtd.mtd_type with
    | Some mty -> add module_types (Some mtd.mtd_name.txt) mty.T.mty_type
    | None -> ()
  in
  let structure_item (item : T.structure_item) =
    match item.str_desc with
    | T.Tstr_module mb -> add modules mb.mb_name.txt mb.mb_expr.mod_type
    | T.Tstr_recmodule mbs ->
        List.iter
          (fun (mb : T.module_binding) ->
            add modules mb.mb_name.txt mb.mb_expr.mod_type)
          mbs
    | T.Tstr_modtype mtd -> add_modtype mtd
    | _ -> ()
  in
  let signature_item (item : T.signature_item) =
    match item.sig_desc with
    | T.Tsig_module md -> add modules md.md_name.txt md.md_type.mty_type
    | T.Tsig_recmodule mds ->
        List.iter
          (fun (md : T.module_declaration) ->
            add modules md.md_name.txt md.md_type.mty_type)
          mds
    | T.Tsig_modtype mtd -> add_modtype mtd
    | _ -> ()
  in
  (match tree with
  | None -> ()
  | Some (`Implementation str) -> List.iter structure_item str.T.str_items
  | Some (`Interface sg) -> List.iter signature_item sg.T.sig_items);
  { modules; module_types; memo = Hashtbl.create 64 }

(* A wrapped library records a reference to a sibling compilation unit by its
   short alias, stored as ["Declaration.declaration"] rather than
   ["Cascade__Declaration.declaration"]. Such a name resolves only once the
   enclosing library is known. *)
let qualify lib path =
  match String.split_on_char '.' path with
  | first :: rest -> String.concat "." ((lib ^ "__" ^ first) :: rest)
  | [] -> path

let library_of ?enclosing path =
  let head =
    match String.split_on_char '.' path with first :: _ -> first | [] -> path
  in
  let m = mangle_lib head in
  match String.index_opt m '_' with
  (* "cascade__Css" -> "cascade": a wrapped sub-unit names its library before
     the "__". *)
  | Some i when i + 1 < String.length m && Char.equal m.[i + 1] '_' && i > 0 ->
      String.sub m 0 i
  (* A bare head ("Declaration", "Re") is either a short sibling alias - whose
     library only the [enclosing] context knows - or a library of its own. *)
  | _ -> ( match enclosing with Some l -> l | None -> m)

(* Navigate the typechecker's signatures for both types and values. The leaf
   lookup owns the namespace; aliases, includes and wrapped units share one
   traversal and never load compiler environment state. *)
let rec resolve_module ~lookup ~fuel ~locals index module_path mods name =
  if fuel <= 0 then None
  else
    match module_path with
    | [] -> None
    | first :: rest -> (
        match local_module locals first with
        | Some mty ->
            resolve_in_tmty ~lookup ~fuel:(fuel - 1) ~locals index mty
              (rest @ mods) name
        | None ->
            resolve_in_index ~lookup ~fuel ~locals index first rest mods name)

and resolve_in_index ~lookup ~fuel ~locals index first rest mods name =
  let lib = mangle_lib first in
  let rec try_depth taken remaining =
    let mangled =
      collapse_underscores (String.concat "__" (lib :: List.rev taken))
    in
    let here =
      match Hashtbl.find_opt index mangled with
      | Some cmti -> read_cmti ~lookup ~fuel ~locals index cmti remaining name
      | None -> None
    in
    match (here, remaining) with
    | None, m :: more -> try_depth (m :: taken) more
    | found, _ -> found
  in
  try_depth [] (rest @ mods)

and read_cmti ~lookup ~fuel ~locals index cmti mods name =
  match Cmt.read_cmt cmti with
  | exception
      ( Sys_error _ | End_of_file | Failure _
      | Ocaml_typing.Magic_numbers.Cmi.Error _ | Cmt.Error _ ) ->
      None
  | cmt -> (
      match cmt.Cmt.cmt_annots with
      | Cmt.Interface sg ->
          resolve_in_tsig ~lookup ~fuel ~locals index sg.T.sig_type mods name
      | Cmt.Implementation str ->
          resolve_in_tsig ~lookup ~fuel ~locals index str.T.str_type mods name
      | _ -> None)

and resolve_in_tsig ~lookup ~fuel ~locals index (sg : Types.signature) mods name
    =
  match mods with
  | [] -> lookup sg name
  | m :: rest -> (
      match
        List.find_map
          (function
            | Types.Sig_module (id, _, md, _, _)
              when String.equal (Ident.name id) m ->
                Some md.Types.md_type
            | _ -> None)
          sg
      with
      | Some mty -> resolve_in_tmty ~lookup ~fuel ~locals index mty rest name
      | None -> None)

and resolve_in_tmty ~lookup ~fuel ~locals index (mty : Types.module_type) mods
    name =
  if fuel <= 0 then None
  else
    match mty with
    | Types.Mty_signature sg ->
        resolve_in_tsig ~lookup ~fuel ~locals index sg mods name
    | Types.Mty_alias p ->
        resolve_module ~lookup ~fuel:(fuel - 1) ~locals index (path_parts p)
          mods name
    | Types.Mty_ident p -> (
        match local_module_type locals (Ocaml_typing.Path.name p) with
        | Some mty ->
            resolve_in_tmty ~lookup ~fuel:(fuel - 1) ~locals index mty mods name
        | None -> None)
    | _ -> None

let resolve_member ~lookup ~root ~locals ~path =
  let index = cmti_index root in
  match List.rev (String.split_on_char '.' path) with
  | name :: (_ :: _ as module_rev) ->
      resolve_module ~lookup ~fuel:10 ~locals index (List.rev module_rev) []
        name
  | _ -> None

let resolve ~root ~locals ~path =
  let lookup sg name =
    List.find_map
      (function
        | Types.Sig_type (id, td, _, _) when String.equal (Ident.name id) name
          ->
            Some (classify_decl td)
        | _ -> None)
      sg
  in
  resolve_member ~lookup ~root ~locals ~path |> Option.value ~default:Unknown

let has_value ~root ?locals ~path () =
  let lookup sg name =
    List.find_map
      (function
        | Types.Sig_value (id, _, _) when String.equal (Ident.name id) name ->
            Some ()
        | _ -> None)
      sg
  in
  Option.is_some (resolve_member ~lookup ~root ~locals ~path)

let classify ~root ?locals ?lib ~path () =
  let compute () =
    match (resolve ~root ~locals ~path, lib) with
    (* a short sibling that did not resolve on its own: retry it as a sub-unit
       of the enclosing library *)
    | Unknown, Some l -> resolve ~root ~locals ~path:(qualify l path)
    | k, _ -> k
  in
  (* A path headed by one of this unit's own modules answers differently per
     unit, so it is memoised in that unit's own table, not the shared one. *)
  match locals with
  | Some l when names_local locals path -> (
      match Hashtbl.find_opt l.memo (lib, path) with
      | Some k -> k
      | None ->
          let k = compute () in
          Hashtbl.replace l.memo (lib, path) k;
          k)
  | _ -> (
      match Hashtbl.find_opt memo (root, lib, path) with
      | Some k -> k
      | None ->
          let k = compute () in
          Hashtbl.replace memo (root, lib, path) k;
          k)

let pp ppf = function
  | Abstract -> Fmt.string ppf "abstract"
  | Transparent members ->
      Fmt.pf ppf "transparent (%d members)" (List.length members)
  | Unknown -> Fmt.string ppf "unknown"
