let src = Logs.Src.create "merlint.file_view" ~doc:"File view"

module Log = (val Logs.src_log src : Logs.LOG)
module Typedtree = Ocaml_typing.Typedtree
module Tast_iterator = Ocaml_typing.Tast_iterator
module Typed_ident = Ocaml_typing.Ident
module Typed_path = Ocaml_typing.Path
module Typed_predef = Ocaml_typing.Predef
module Typed_types = Ocaml_typing.Types
module Typed_btype = Ocaml_typing.Btype
open Ocaml_parsing

exception Analysis_error of string

let fail fmt = Fmt.kstr (fun s -> raise (Analysis_error s)) fmt

let clean_name_part s =
  match String.index_opt s '!' with None -> s | Some i -> String.sub s 0 i

let name_of_parts parts =
  match List.map clean_name_part parts with
  | [] -> { Merlin.Refs.prefix = []; base = "" }
  | parts ->
      let rev = List.rev parts in
      { Merlin.Refs.prefix = List.rev (List.tl rev); base = List.hd rev }

let name_of_string_path path =
  path |> String.split_on_char '.'
  |> List.filter (fun s -> s <> "")
  |> name_of_parts

let predef_path_name path =
  [
    (Typed_predef.path_int, "int");
    (Typed_predef.path_char, "char");
    (Typed_predef.path_string, "string");
    (Typed_predef.path_bytes, "bytes");
    (Typed_predef.path_float, "float");
    (Typed_predef.path_bool, "bool");
    (Typed_predef.path_unit, "unit");
    (Typed_predef.path_list, "list");
    (Typed_predef.path_int32, "int32");
    (Typed_predef.path_int64, "int64");
  ]
  |> List.find_map (fun (predef, name) ->
      if Typed_path.same path predef then Some name else None)

let name_of_path path =
  match predef_path_name path with
  | Some name -> name_of_parts [ name ]
  | None -> (
      match Typed_path.flatten path with
      | `Ok (base, suffix) ->
          let name = name_of_parts (Typed_ident.name base :: suffix) in
          if name.Merlin.Refs.base = "" then
            name_of_string_path (Typed_path.name path)
          else name
      | `Contains_apply -> name_of_string_path (Typed_path.name path))

let name_of_ident ident = name_of_parts [ Typed_ident.name ident ]

let name_of_longident lid =
  let rec parts acc = function
    | Longident.Lident s -> s :: acc
    | Ldot (prefix, s) -> parts (s.txt :: acc) prefix.txt
    | Lapply _ -> acc
  in
  name_of_parts (parts [] lid)

let loc_of_typed_loc ~filename loc =
  if loc.Location.loc_ghost then None else Some (Loc.of_typed ~filename loc)

(* A source range as a view keeps it once its tree is gone: lines and columns,
   with the file named once by the view rather than by every position. *)
type span = { start_line : int; start_col : int; end_line : int; end_col : int }

let span_of_loc (loc : Location.t) =
  {
    start_line = loc.loc_start.pos_lnum;
    start_col = loc.loc_start.pos_cnum - loc.loc_start.pos_bol;
    end_line = loc.loc_end.pos_lnum;
    end_col = loc.loc_end.pos_cnum - loc.loc_end.pos_bol;
  }

let loc_of_span ~filename s =
  Merlin.Location.v ~file:filename ~start_line:s.start_line
    ~start_col:s.start_col ~end_line:s.end_line ~end_col:s.end_col

(* A use site, flat: a whole-tree run holds millions of them to its end, so
   each costs its name, shared through {!site}'s table, and four ints. A ghost
   location is no location. *)
type reference =
  | Unplaced of Merlin.Refs.name
  | Placed of {
      name : Merlin.Refs.name;
      file : string;
      start_line : int;
      start_col : int;
      end_line : int;
      end_col : int;
    }

(* One walk's context: the file it names every location with, and the names it
   has already recorded, so a name used a thousand times is held once. *)
type site = {
  filename : string;
  names : (Merlin.Refs.name, Merlin.Refs.name) Hashtbl.t;
}

let site filename = { filename; names = Hashtbl.create 256 }

let intern site name =
  match Hashtbl.find_opt site.names name with
  | Some name -> name
  | None ->
      Hashtbl.replace site.names name name;
      name

let elt_of_name ~site name (loc : Location.t) =
  let name = intern site name in
  if loc.loc_ghost then Unplaced name
  else
    let s = span_of_loc loc in
    Placed
      {
        name;
        file = site.filename;
        start_line = s.start_line;
        start_col = s.start_col;
        end_line = s.end_line;
        end_col = s.end_col;
      }

let reference_name = function Unplaced name | Placed { name; _ } -> name
let elt_of_path ~site path loc = elt_of_name ~site (name_of_path path) loc
let elt_of_ident ~site ident loc = elt_of_name ~site (name_of_ident ident) loc

let elt_of_longident ~site (lid : Longident.t Asttypes.loc) loc =
  elt_of_name ~site (name_of_longident lid.txt) loc

let push r x = r := x :: !r

(* Arrays, not lists: a view holds these to the end of the run, and an array
   costs a word per element where a list costs three. *)
type collected_refs = {
  modules : reference array;
  types : reference array;
  exceptions : reference array;
  variants : reference array;
  identifiers : reference array;
  patterns : reference array;
  values : reference array;
  value_sigs : Merlin.Refs.value_sig array;
  variant_definitions : reference array;
  module_definitions : reference array;
  type_definitions : reference array;
}

type refs_acc = {
  modules : reference list ref;
  module_definitions : reference list ref;
  types : reference list ref;
  type_definitions : reference list ref;
  exceptions : reference list ref;
  variants : reference list ref;
  variant_definitions : reference list ref;
  identifiers : reference list ref;
  patterns : reference list ref;
  values : reference list ref;
  value_sigs : Merlin.Refs.value_sig list ref;
}

let refs_acc () =
  {
    modules = ref [];
    module_definitions = ref [];
    types = ref [];
    type_definitions = ref [];
    exceptions = ref [];
    variants = ref [];
    variant_definitions = ref [];
    identifiers = ref [];
    patterns = ref [];
    values = ref [];
    value_sigs = ref [];
  }

let empty_refs : collected_refs =
  {
    modules = [||];
    types = [||];
    exceptions = [||];
    variants = [||];
    identifiers = [||];
    patterns = [||];
    values = [||];
    value_sigs = [||];
    variant_definitions = [||];
    module_definitions = [||];
    type_definitions = [||];
  }

let rev_array l = Array.of_list (List.rev l)

let collected_refs_of_acc (acc : refs_acc) : collected_refs =
  {
    modules = rev_array !(acc.modules);
    types = rev_array !(acc.types);
    exceptions = rev_array !(acc.exceptions);
    variants = rev_array !(acc.variants);
    identifiers = rev_array !(acc.identifiers);
    patterns = rev_array !(acc.patterns);
    values = rev_array !(acc.values);
    value_sigs = rev_array !(acc.value_sigs);
    variant_definitions = rev_array !(acc.variant_definitions);
    module_definitions = rev_array !(acc.module_definitions);
    type_definitions = rev_array !(acc.type_definitions);
  }

let add_definition target definitions elt =
  push target elt;
  push definitions elt

let rec pattern_value_names : type k.
    site:site -> k Typedtree.general_pattern -> reference list =
 fun ~site pat ->
  let rest =
    match pat.pat_desc with
    | Tpat_alias (p, ident, loc, _, _) ->
        elt_of_ident ~site ident loc.loc :: pattern_value_names ~site p
    | Tpat_tuple fields ->
        List.concat_map (fun (_, p) -> pattern_value_names ~site p) fields
    | Tpat_construct (_, _, args, _) ->
        List.concat_map (pattern_value_names ~site) args
    | Tpat_variant (_, arg, _) -> (
        match arg with None -> [] | Some p -> pattern_value_names ~site p)
    | Tpat_record (fields, _) ->
        List.concat_map (fun (_, _, p) -> pattern_value_names ~site p) fields
    | Tpat_array (_, pats) -> List.concat_map (pattern_value_names ~site) pats
    | Tpat_or (lhs, rhs, _) ->
        pattern_value_names ~site lhs @ pattern_value_names ~site rhs
    | Tpat_lazy p | Tpat_exception p -> pattern_value_names ~site p
    | Tpat_value _ -> []
    | Tpat_var (ident, loc, _) -> [ elt_of_ident ~site ident loc.loc ]
    | Tpat_any | Tpat_constant _ -> []
  in
  rest

let type_path_of_core_type (ct : Typedtree.core_type) =
  match ct.ctyp_desc with
  | Ttyp_constr (path, _, _) -> Some (name_of_path path)
  | _ -> None

let add_typed_module_ident ~site acc id loc =
  Option.iter
    (fun id ->
      let elt = elt_of_ident ~site id loc in
      add_definition acc.modules acc.module_definitions elt)
    id

let add_value_sig ~site acc (vd : Typedtree.value_description) =
  push acc.value_sigs
    {
      Merlin.Refs.name = intern site (name_of_ident vd.val_id);
      location = loc_of_typed_loc ~filename:site.filename vd.val_loc;
      type_path = Option.map (intern site) (type_path_of_core_type vd.val_desc);
    }

let iter_typed_expr ~site acc this (expr : Typedtree.expression) =
  (match expr.exp_desc with
  | Texp_ident (path, _, _) ->
      push acc.identifiers (elt_of_path ~site path expr.exp_loc)
  | Texp_construct (lid, _, _) ->
      push acc.variants (elt_of_longident ~site lid lid.loc)
  | _ -> ());
  Tast_iterator.default_iterator.expr this expr

let iter_typed_pat ~site acc (type k) this (pat : k Typedtree.general_pattern) =
  (match pat.pat_desc with
  | Tpat_var (ident, loc, _) ->
      push acc.patterns (elt_of_ident ~site ident loc.loc)
  | Tpat_construct (lid, _, _, _) ->
      push acc.variants (elt_of_longident ~site lid lid.loc)
  | Tpat_variant (label, _, _) ->
      push acc.variants
        (elt_of_name ~site (name_of_parts [ label ]) pat.pat_loc)
  | _ -> ());
  Tast_iterator.default_iterator.pat this pat

let iter_typed_typ ~site acc this (typ : Typedtree.core_type) =
  (match typ.ctyp_desc with
  | Ttyp_constr (path, _, _) ->
      push acc.types (elt_of_path ~site path typ.ctyp_loc)
  | _ -> ());
  Tast_iterator.default_iterator.typ this typ

let iter_typed_module_expr ~site acc this (mexpr : Typedtree.module_expr) =
  (match mexpr.mod_desc with
  | Tmod_ident (path, _) ->
      push acc.modules (elt_of_path ~site path mexpr.mod_loc)
  | _ -> ());
  Tast_iterator.default_iterator.module_expr this mexpr

let iter_typed_type_declaration ~site acc this
    (decl : Typedtree.type_declaration) =
  let elt = elt_of_ident ~site decl.typ_id decl.typ_name.loc in
  add_definition acc.types acc.type_definitions elt;
  (match decl.typ_kind with
  | Ttype_variant constructors ->
      List.iter
        (fun (cd : Typedtree.constructor_declaration) ->
          let elt = elt_of_ident ~site cd.cd_id cd.cd_name.loc in
          add_definition acc.variants acc.variant_definitions elt)
        constructors
  | _ -> ());
  Tast_iterator.default_iterator.type_declaration this decl

let iter_typed_type_extension ~site acc this (ext : Typedtree.type_extension) =
  List.iter
    (fun (ec : Typedtree.extension_constructor) ->
      let elt = elt_of_ident ~site ec.ext_id ec.ext_name.loc in
      add_definition acc.variants acc.variant_definitions elt)
    ext.tyext_constructors;
  Tast_iterator.default_iterator.type_extension this ext

let iter_typed_type_exception ~site acc this (exn : Typedtree.type_exception) =
  let ec = exn.tyexn_constructor in
  push acc.exceptions (elt_of_ident ~site ec.ext_id ec.ext_name.loc);
  Tast_iterator.default_iterator.type_exception this exn

let iter_typed_value_binding ~site acc this (vb : Typedtree.value_binding) =
  List.iter (push acc.values) (pattern_value_names ~site vb.vb_pat);
  Tast_iterator.default_iterator.value_binding this vb

type application_arg = { callee : Merlin.Refs.name option; span : span }

type application_site = {
  callee : Merlin.Refs.name;
  span : span;
  args : application_arg list;
}

let typed_expr_callee_name ~site (expr : Typedtree.expression) =
  let rec aux (expr : Typedtree.expression) =
    match expr.exp_desc with
    | Texp_ident (path, _, _) -> Some (intern site (name_of_path path))
    | Texp_apply (fn, _) -> aux fn
    | Texp_construct (lid, _, _) ->
        Some (intern site (name_of_longident lid.txt))
    | Texp_open (_, body) -> aux body
    | _ -> None
  in
  aux expr

let application_args ~site args =
  List.filter_map
    (function
      | _, Typedtree.Omitted _ -> None
      | _, Typedtree.Arg (expr : Typedtree.expression) ->
          Some
            {
              callee = typed_expr_callee_name ~site expr;
              span = span_of_loc expr.exp_loc;
            })
    args

let push_application ~site calls expr fn args =
  Option.iter
    (fun callee ->
      push calls
        {
          callee;
          span = span_of_loc expr.Typedtree.exp_loc;
          args = application_args ~site args;
        })
    (typed_expr_callee_name ~site fn)

(* A [match] over the protocol message type whose wildcard arm silently
   accepts an unexpected message (the nqsb-tls "Messy State of the Union"
   shape). [loc] is the whole match expression. *)
type message_match = { type_path : Merlin.Refs.name; span : span }

(* [true] when [pat] is a catch-all wildcard arm: [_] or a plain variable. *)
let rec is_wildcard_pattern : type k. k Typedtree.general_pattern -> bool =
 fun pat ->
  match pat.pat_desc with
  | Tpat_any | Tpat_var _ -> true
  | Tpat_value vp ->
      is_wildcard_pattern (vp :> Typedtree.value Typedtree.general_pattern)
  | _ -> false

(* A catch-all arm SILENTLY ACCEPTS when its result is a normal value -- an [Ok]
   constructor, a tuple, a record, a bare identifier (the state itself), or [()]
   -- so the machine keeps going on a message it should have rejected. Returning
   an [Error] (including via an err-style helper call) or raising is a rejection,
   the correct shape for a catch-all, and is not flagged. Recurse through
   [let]/[open]/sequence/[if]/[match] to the result position(s); every result
   must accept for the arm to count as a silent accept. *)
let rec is_silent_accept (expr : Typedtree.expression) =
  match expr.exp_desc with
  | Texp_construct (lid, _, _) -> (
      match (name_of_longident lid.txt).base with
      | "Ok" | "()" -> true
      | _ -> false)
  | Texp_tuple _ | Texp_record _ | Texp_ident _ -> true
  | Texp_let (_, _, body) | Texp_open (_, body) | Texp_sequence (_, body) ->
      is_silent_accept body
  | Texp_ifthenelse (_, a, Some b) -> is_silent_accept a && is_silent_accept b
  | Texp_match (_, comp_cases, value_cases, _) ->
      let accepts (case : _ Typedtree.case) = is_silent_accept case.c_rhs in
      (comp_cases <> [] || value_cases <> [])
      && List.for_all accepts comp_cases
      && List.for_all accepts value_cases
  | _ -> false

(* Split [s] on the [__] dune-mangling separator (e.g. [Ssh__Message] becomes
   [Ssh; Message]) so the [Message] component is visible whether the path is
   written [Ssh.Message.t] or [Ssh__Message.t]. *)
let split_on_double_underscore s =
  let rec aux acc start i =
    if i + 1 >= String.length s then
      List.rev (String.sub s start (String.length s - start) :: acc)
    else if s.[i] = '_' && s.[i + 1] = '_' then
      aux (String.sub s start (i - start) :: acc) (i + 2) (i + 2)
    else aux acc start (i + 1)
  in
  if s = "" then [ "" ] else aux [] 0 0

(* The scrutinee's type is the protocol message type when its [exp_type] is a
   [Tconstr] whose path has a module component named [Message]
   (e.g. [Ssh.Message.t], [Ssh__Message.t]). *)
let message_type_path (expr : Typedtree.expression) =
  match Typed_types.get_desc expr.exp_type with
  | Typed_types.Tconstr (path, _, _) ->
      let dotted = Typed_path.name path in
      let components =
        dotted |> String.split_on_char '.'
        |> List.concat_map split_on_double_underscore
      in
      if List.mem "Message" components then Some (name_of_path path) else None
  | _ -> None

(* A structure-level [let] of a single name, and the span of the whole
   binding, its body included. *)
type binding_site = { name : string; span : span }

let push_bindings bindings (si : Typedtree.structure_item) =
  match si.str_desc with
  | Tstr_value (_, vbs) ->
      List.iter
        (fun (vb : Typedtree.value_binding) ->
          match vb.vb_pat.pat_desc with
          | Tpat_var (_, name, _) ->
              push bindings { name = name.txt; span = span_of_loc vb.vb_loc }
          | _ -> ())
        vbs
  | _ -> ()

type walk_result = {
  refs : collected_refs;
  applications : application_site array;
  asserts : span array;  (** [assert ...] expression locations. *)
  bindings : binding_site array;  (** Structure-level single-name [let]s. *)
  message_matches : message_match array;
      (** [match] over the message type with a silent-accept catch-all arm. *)
}

(* A [match] over the message type is flagged when a catch-all wildcard arm
   silently accepts the unexpected message (its body returns a normal value
   rather than rejecting it). A catch-all that rejects -- [| _ -> Error _],
   [| s -> Error (`Unexpected s)] -- is the correct shape and is not flagged. *)
let message_match_of ~scrutinee value_cases =
  match message_type_path scrutinee with
  | None -> None
  | Some type_path ->
      List.find_map
        (fun (case : _ Typedtree.case) ->
          if is_wildcard_pattern case.c_lhs && is_silent_accept case.c_rhs then
            Some (type_path, case.c_lhs.pat_loc)
          else None)
        value_cases

let push_message_match ~site message_matches ~scrutinee cases =
  match message_match_of ~scrutinee cases with
  | Some (type_path, loc) ->
      push message_matches
        { type_path = intern site type_path; span = span_of_loc loc }
  | None -> ()

let collect_walk ~filename (tree : Merlin.typedtree) =
  let site = site filename in
  let acc = refs_acc () in
  let calls = ref [] in
  let asserts = ref [] in
  let bindings = ref [] in
  let message_matches = ref [] in
  let iterator =
    {
      Tast_iterator.default_iterator with
      structure_item =
        (fun this si ->
          push_bindings bindings si;
          Tast_iterator.default_iterator.structure_item this si);
      expr =
        (fun this (expr : Typedtree.expression) ->
          (match expr.exp_desc with
          | Texp_apply (fn, args) -> push_application ~site calls expr fn args
          | Texp_assert _ -> asserts := span_of_loc expr.exp_loc :: !asserts
          | Texp_match (scrutinee, cases, _, _) ->
              (* The 2nd field is the full case list; a pure value match leaves
                 the 3rd (value-only) field empty, so read the cases here. *)
              push_message_match ~site message_matches ~scrutinee cases
          | _ -> ());
          iter_typed_expr ~site acc this expr);
      pat =
        (fun (type k) this (pat : k Typedtree.general_pattern) ->
          iter_typed_pat ~site acc this pat);
      typ = iter_typed_typ ~site acc;
      module_expr = iter_typed_module_expr ~site acc;
      module_binding =
        (fun this mb ->
          add_typed_module_ident ~site acc mb.mb_id mb.mb_name.loc;
          Tast_iterator.default_iterator.module_binding this mb);
      module_declaration =
        (fun this md ->
          add_typed_module_ident ~site acc md.md_id md.md_name.loc;
          Tast_iterator.default_iterator.module_declaration this md);
      type_declaration = iter_typed_type_declaration ~site acc;
      type_extension = iter_typed_type_extension ~site acc;
      type_exception = iter_typed_type_exception ~site acc;
      value_binding = iter_typed_value_binding ~site acc;
      value_description =
        (fun this vd ->
          add_value_sig ~site acc vd;
          Tast_iterator.default_iterator.value_description this vd);
    }
  in
  (match tree with
  | `Implementation structure -> iterator.structure iterator structure
  | `Interface signature -> iterator.signature iterator signature);
  {
    refs = collected_refs_of_acc acc;
    applications = rev_array !calls;
    asserts = rev_array !asserts;
    bindings = rev_array !bindings;
    message_matches = rev_array !message_matches;
  }

type file_item_kind =
  | Value
  | Type
  | Module
  | Module_type
  | Class
  | Class_type
  | Constructor
  | Exception
  | Extension
  | Field
  | Method
  | Instance_variable

(* Where a declaration sits: its span, and the byte offsets its doc comment is
   found by. *)
type place = { span : span; start_offset : int; end_offset : int }

let place_of_loc (loc : Location.t) =
  {
    span = span_of_loc loc;
    start_offset = loc.loc_start.pos_cnum;
    end_offset = loc.loc_end.pos_cnum;
  }

(* A declared type in merlint's own shape: what the rules ask of a type and what
   E333 prints of one, without the compiler's levels, scopes, paths and
   abbreviation memos, which a view would otherwise hold for the whole run. A
   node is shared where the compiler shares it, so a cyclic type stays cyclic.
   A polymorphic variant, an object or a package keeps its printed form, and a
   variant the name of the type it abbreviates. *)
type predef = Unit | Bool | String | List | Option | Not_predef

type shape = { mutable desc : shape_desc }

and shape_desc =
  | Arrow of Asttypes.arg_label * shape * shape
  | Tuple of (string option * shape) list
  | Constr of Merlin.Refs.name * predef * shape list
  | Poly of shape * shape list
  | Var of string option
  | Row of (Merlin.Refs.name * shape list) option * string
  | Printed of string

let predef_of_path path =
  let is p = Typed_path.same path p in
  if is Typed_predef.path_unit then Unit
  else if is Typed_predef.path_bool then Bool
  else if is Typed_predef.path_string then String
  else if is Typed_predef.path_list then List
  else if is Typed_predef.path_option then Option
  else Not_predef

let printed_type ty =
  let buffer = Buffer.create 64 in
  let formatter = Format.formatter_of_buffer buffer in
  Merlin.Cl_lock.with_state (fun () ->
      Ocaml_typing.Printtyp.type_expr formatter ty);
  Format.pp_print_flush formatter ();
  Buffer.contents buffer

let shape_of_type ty =
  let seen = Hashtbl.create 16 in
  let rec node ty =
    let id = Typed_types.get_id ty in
    match Hashtbl.find_opt seen id with
    | Some shape -> shape
    | None ->
        let shape = { desc = Var None } in
        Hashtbl.add seen id shape;
        shape.desc <- desc ty;
        shape
  and desc ty =
    match Typed_types.get_desc ty with
    | Typed_types.Tarrow (label, dom, ret, _) ->
        Arrow (label, node dom, node ret)
    | Typed_types.Ttuple fields ->
        Tuple (List.map (fun (label, ty) -> (label, node ty)) fields)
    | Typed_types.Tconstr (path, args, _) ->
        Constr (name_of_path path, predef_of_path path, List.map node args)
    | Typed_types.Tpoly (body, vars) -> Poly (node body, List.map node vars)
    | Typed_types.Tvar name | Typed_types.Tunivar name -> Var name
    | Typed_types.Tvariant row ->
        let name =
          Option.map
            (fun (path, args) -> (name_of_path path, List.map node args))
            (Typed_types.row_name row)
        in
        Row (name, printed_type ty)
    | Typed_types.Tobject _ | Typed_types.Tfield _ | Typed_types.Tnil
    | Typed_types.Tlink _ | Typed_types.Tsubst _ | Typed_types.Tpackage _ ->
        Printed (printed_type ty)
  in
  node ty

type file_item = {
  name : string;
  kind : file_item_kind;
  place : place;
  deprecated : bool;
  deriving : string list;
  type_ : shape option;
  arg_labels : Asttypes.arg_label list;
      (** The argument labels of the declaration's type, outermost first, and
          [[]] when it takes none. A parsetree item has them from the type
          written in the source; a typed item keeps [[]] here and reads them off
          its [type_], so both tiers answer for a labelled argument. *)
  children : file_item list;
  mutable_field : bool;  (** [true] for a [mutable] record field. *)
}

(* The typed tree, held from its first use until {!release}; a use after that
   loads it again. What a rule derives from it is kept apart, so a released
   view answers every question already asked of it without the tree. A load
   the artefact refused raises the same again rather than load twice. Whether
   a load found a tree outlives the release, so asking it again loads nothing.
*)
type tree = {
  load : unit -> (Merlin.typedtree * Merlin.docs) option;
  mutable held : ((Merlin.typedtree * Merlin.docs) option, exn) result option;
  mutable found : bool option;
}

type t = {
  filename : string;
  lock : Eio.Mutex.t;
  parsed : (Doc_comments.t * file_item list) Lazy.t;
      (** What one parse of the source yields: the file's doc comments and its
          outline. Both are in the parsetree, so reading them needs neither an
          artefact nor a typechecker, and the rules that read one answer for the
          file on disk. The tree itself is dropped once these are out of it. *)
  tree : tree;
  facts : Fact.answer Lazy.t;
  signature : Fpath.t -> Fact.answer;
  values : Function_metrics.value list Lazy.t;
  reference_outline : collected_refs Lazy.t;
  typed_items : file_item list Lazy.t;
  resolved : collected_refs option Lazy.t;
  module_names : string list Lazy.t;
  applications : application_site array Lazy.t;
  asserts : span array Lazy.t;
  bindings : binding_site array Lazy.t;
      (** Cache of every typed application site whose head is a path identifier.
          One typedtree walk per file regardless of how many rules call
          {!iter_applications}. *)
  message_matches : message_match array Lazy.t;
      (** Cache of every message-type [match] with a silent-accept wildcard arm.
      *)
}

let with_lock t f =
  Eio.Mutex.lock t.lock;
  Fun.protect ~finally:(fun () -> Eio.Mutex.unlock t.lock) f

let force t lazy_value = with_lock t (fun () -> Lazy.force lazy_value)

let load_tree ~filename typedtree () =
  match typedtree () with
  | Ok (Some _ as loaded) -> loaded
  | Ok None -> None
  | Error msg ->
      Log.warn (fun m ->
          m
            "Failed to load typedtree for %s: %s; typedtree-backed rules are \
             skipped for this file. Run dune build @check before merlint so \
             the .cmt/.cmti artefact exists and is up to date."
            filename msg);
      fail "%s" msg
  (* Loading a typedtree runs the OCaml frontend, which reports a good deal
     through exceptions -- [Persistent_env] raises [Not_found] for a [.cmi] it
     expected to find, and does it from inside a lazy, so it surfaces here
     rather than at the call that started the load. One file the frontend
     cannot read is a file this run did not examine, which is a thing merlint
     reports; it is not a reason to abandon the other ten thousand. *)
  | exception (Eio.Cancel.Cancelled _ as exn) -> raise exn
  | exception exn ->
      Log.warn (fun m ->
          m
            "Failed to load typedtree for %s: %s; typedtree-backed rules are \
             skipped for this file."
            filename (Printexc.to_string exn));
      None

let loaded tree =
  match tree.held with
  | Some (Ok loaded) -> loaded
  | Some (Error exn) -> raise exn
  | None -> (
      match tree.load () with
      | loaded ->
          tree.held <- Some (Ok loaded);
          tree.found <- Some (Option.is_some loaded);
          loaded
      | exception (Analysis_error _ as exn) ->
          tree.held <- Some (Error exn);
          raise exn)

let tree_of tree = Option.map fst (loaded tree)

let lazy_walk ~filename tree =
  lazy
    (match tree_of tree with
    | Some tree -> Some (collect_walk ~filename tree)
    | None -> None)

let lazy_reference_outline walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.refs
    | None -> empty_refs)

let lazy_resolved walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> Some walk.refs
    | None -> None)

let lazy_applications walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.applications
    | None -> [||])

let lazy_asserts walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.asserts
    | None -> [||])

let lazy_bindings walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.bindings
    | None -> [||])

let lazy_message_matches walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.message_matches
    | None -> [||])

let typed_has_deprecated attrs =
  List.exists
    (fun (attr : Parsetree.attribute) ->
      attr.attr_name.txt = "deprecated"
      || attr.attr_name.txt = "ocaml.deprecated")
    attrs

let rec deriving_names_expr expr =
  match expr.Parsetree.pexp_desc with
  | Pexp_ident { txt = Longident.Lident name; _ } -> [ name ]
  | Pexp_tuple fields ->
      List.concat_map (fun (_, expr) -> deriving_names_expr expr) fields
  | _ -> []

let deriving_names attrs =
  List.concat_map
    (fun (attr : Parsetree.attribute) ->
      match (attr.attr_name.txt, attr.attr_payload) with
      | "deriving", PStr [ { pstr_desc = Pstr_eval (expr, _); _ } ] ->
          deriving_names_expr expr
      | _ -> [])
    attrs

(* A type expression is a graph, not a tree: [-rectypes] lets a node be its own
   descendant, and an object or variant row closes the same way. Each walk below
   carries the nodes it currently has open and stops when it reaches one again;
   that is an occurs check over [Btype.TypeSet], keyed on [Types.get_id], so a
   finite type is walked whole and only a cycle is cut. *)
module Type_walk = struct
  type t = Typed_btype.TypeSet.t

  let root = Typed_btype.TypeSet.empty

  let enter visiting ty ~cycle f =
    if Typed_btype.TypeSet.mem ty visiting then cycle
    else f (Typed_btype.TypeSet.add ty visiting)
end

let typed_item ~name ~kind ?type_ ?(children = []) ?(deriving = [])
    ?(deprecated = false) ?(mutable_field = false) loc =
  {
    name;
    kind;
    place = place_of_loc loc;
    deprecated;
    deriving;
    type_ = Option.map shape_of_type type_;
    arg_labels = [];
    children;
    mutable_field;
  }

let rec typed_pattern_items ?loc (pat : Typedtree.pattern) =
  let loc = Option.value loc ~default:pat.pat_loc in
  match pat.pat_desc with
  | Tpat_var (_ident, name, _) ->
      [ typed_item ~name:name.txt ~kind:Value ~type_:pat.pat_type loc ]
  | Tpat_alias (p, _ident, name, _, _) ->
      typed_item ~name:name.txt ~kind:Value ~type_:pat.pat_type loc
      :: typed_pattern_items ~loc p
  | Tpat_tuple fields ->
      List.concat_map (fun (_, p) -> typed_pattern_items ~loc p) fields
  | Tpat_construct (_, _, args, _) ->
      List.concat_map (typed_pattern_items ~loc) args
  | Tpat_variant (_, arg, _) -> (
      match arg with None -> [] | Some p -> typed_pattern_items ~loc p)
  | Tpat_record (fields, _) ->
      List.concat_map (fun (_, _, p) -> typed_pattern_items ~loc p) fields
  | Tpat_array (_, pats) -> List.concat_map (typed_pattern_items ~loc) pats
  | Tpat_or (lhs, rhs, _) ->
      typed_pattern_items ~loc lhs @ typed_pattern_items ~loc rhs
  | Tpat_lazy p -> typed_pattern_items ~loc p
  | Tpat_any | Tpat_constant _ -> []

let typed_field_item (ld : Typedtree.label_declaration) =
  typed_item ~name:ld.ld_name.txt ~kind:Field ~type_:ld.ld_type.ctyp_type
    ~deprecated:(typed_has_deprecated ld.ld_attributes)
    ~mutable_field:
      (match ld.ld_mutable with Mutable -> true | Immutable -> false)
    ld.ld_loc

(* A constructor declared with an inline record owns those fields: they belong
   to it, not to the enclosing type, and no other declaration can reach them.
   Leaving them off made a constructor's own field read as a reference to a
   same-named field of some other record. *)
let typed_constructor_children (cd : Typedtree.constructor_declaration) =
  match cd.cd_args with
  | Cstr_record labels -> List.map typed_field_item labels
  | Cstr_tuple _ -> []

let typed_type_children (decl : Typedtree.type_declaration) =
  match decl.typ_kind with
  | Ttype_record labels -> List.map typed_field_item labels
  | Ttype_variant constructors ->
      List.map
        (fun (cd : Typedtree.constructor_declaration) ->
          typed_item ~name:cd.cd_name.txt ~kind:Constructor
            ~deprecated:(typed_has_deprecated cd.cd_attributes)
            ~children:(typed_constructor_children cd)
            cd.cd_loc)
        constructors
  | Ttype_abstract | Ttype_open -> []

let typed_type_item (decl : Typedtree.type_declaration) =
  typed_item ~name:decl.typ_name.txt ~kind:Type
    ?type_:
      (Option.map
         (fun (ct : Typedtree.core_type) -> ct.ctyp_type)
         decl.typ_manifest)
    ~deriving:(deriving_names decl.typ_attributes)
    ~children:(typed_type_children decl)
    ~deprecated:(typed_has_deprecated decl.typ_attributes)
    decl.typ_loc

let typed_extension_item (ext : Typedtree.extension_constructor) =
  typed_item ~name:ext.ext_name.txt ~kind:Extension
    ~deprecated:(typed_has_deprecated ext.ext_attributes)
    ext.ext_loc

let typed_exception_item (exn : Typedtree.type_exception) =
  let ext = exn.tyexn_constructor in
  typed_item ~name:ext.ext_name.txt ~kind:Exception
    ~deprecated:(typed_has_deprecated ext.ext_attributes)
    ext.ext_loc

let typed_class_type_field_item (field : Typedtree.class_type_field) =
  match field.ctf_desc with
  | Tctf_val (name, _mutable, _virtual, typ) ->
      Some
        (typed_item ~name ~kind:Instance_variable ~type_:typ.ctyp_type
           ~deprecated:(typed_has_deprecated field.ctf_attributes)
           field.ctf_loc)
  | Tctf_method (name, _private, _virtual, typ) ->
      Some
        (typed_item ~name ~kind:Method ~type_:typ.ctyp_type
           ~deprecated:(typed_has_deprecated field.ctf_attributes)
           field.ctf_loc)
  | Tctf_inherit _ | Tctf_constraint _ | Tctf_attribute _ -> None

let typed_class_signature_items (signature : Typedtree.class_signature) =
  List.filter_map typed_class_type_field_item signature.csig_fields

let rec typed_class_type_children (typ : Typedtree.class_type) =
  match typ.cltyp_desc with
  | Tcty_signature s -> typed_class_signature_items s
  | Tcty_arrow (_, _, typ) | Tcty_open (_, typ) -> typed_class_type_children typ
  | Tcty_constr _ -> []

let rec typed_structure_items (structure : Typedtree.structure) =
  List.concat_map typed_structure_item structure.str_items

and typed_module_expr_items (mexpr : Typedtree.module_expr) =
  (* Descend through functor abstractions and signature constraints so the
     house-style [module Make (B : S) = struct ... end] machine body is
     visible to outline-based rules. The functor parameter contributes no
     value items; the structure inside the body (possibly behind a [: S]
     constraint) does. [Tmod_ident]/[Tmod_apply] have no inline structure. *)
  match mexpr.mod_desc with
  | Tmod_structure s -> typed_structure_items s
  | Tmod_functor (_param, body) -> typed_module_expr_items body
  | Tmod_constraint (mexpr, _, _, _) -> typed_module_expr_items mexpr
  | _ -> []

and typed_module_binding_item (mb : Typedtree.module_binding) =
  Option.map
    (fun name ->
      let children = typed_module_expr_items mb.mb_expr in
      typed_item ~name ~kind:Module ~children
        ~deprecated:(typed_has_deprecated mb.mb_attributes)
        mb.mb_loc)
    mb.mb_name.txt

and typed_structure_item (item : Typedtree.structure_item) =
  match item.str_desc with
  | Tstr_value (_, bindings) ->
      List.concat_map
        (fun (vb : Typedtree.value_binding) ->
          typed_pattern_items ~loc:vb.vb_loc vb.vb_pat)
        bindings
  | Tstr_primitive vd ->
      [
        typed_item ~name:vd.val_name.txt ~kind:Value
          ~type_:vd.val_desc.ctyp_type
          ~deprecated:(typed_has_deprecated vd.val_attributes)
          vd.val_loc;
      ]
  | Tstr_type (_, decls) -> List.map typed_type_item decls
  | Tstr_module mb ->
      Option.fold (typed_module_binding_item mb) ~none:[] ~some:(fun item ->
          [ item ])
  | Tstr_recmodule mods -> List.filter_map typed_module_binding_item mods
  | Tstr_modtype mtd ->
      [
        typed_item ~name:mtd.mtd_name.txt ~kind:Module_type
          ~children:
            (match mtd.mtd_type with
            | Some { mty_desc = Tmty_signature s; _ } -> typed_signature_items s
            | _ -> [])
          ~deprecated:(typed_has_deprecated mtd.mtd_attributes)
          mtd.mtd_loc;
      ]
  | Tstr_exception exn -> [ typed_exception_item exn ]
  | Tstr_typext te -> List.map typed_extension_item te.tyext_constructors
  | Tstr_class classes ->
      List.map
        (fun ((cd, _) : Typedtree.class_declaration * string list) ->
          typed_item ~name:cd.ci_id_name.txt ~kind:Class
            ~deprecated:(typed_has_deprecated cd.ci_attributes)
            cd.ci_loc)
        classes
  | Tstr_class_type classes ->
      List.map
        (fun ((_, name, cd) :
               Typed_ident.t
               * string Ocaml_parsing.Asttypes.loc
               * Typedtree.class_type_declaration) ->
          typed_item ~name:name.txt ~kind:Class_type
            ~children:(typed_class_type_children cd.ci_expr)
            ~deprecated:(typed_has_deprecated cd.ci_attributes)
            cd.ci_loc)
        classes
  | Tstr_eval _ | Tstr_open _ | Tstr_include _ | Tstr_attribute _ -> []

and typed_signature_items (signature : Typedtree.signature) =
  List.concat_map typed_signature_item signature.sig_items

and typed_recmodule_item (md : Typedtree.module_declaration) =
  Option.map
    (fun name ->
      typed_item ~name ~kind:Module
        ~children:
          (match md.md_type.mty_desc with
          | Tmty_signature s -> typed_signature_items s
          | _ -> [])
        ~deprecated:(typed_has_deprecated md.md_attributes)
        md.md_loc)
    md.md_name.txt

and typed_signature_item (item : Typedtree.signature_item) =
  match item.sig_desc with
  | Tsig_value vd ->
      [
        typed_item ~name:vd.val_name.txt ~kind:Value
          ~type_:vd.val_desc.ctyp_type
          ~deprecated:(typed_has_deprecated vd.val_attributes)
          vd.val_loc;
      ]
  | Tsig_type (_, decls) | Tsig_typesubst decls ->
      List.map typed_type_item decls
  | Tsig_module md ->
      Option.fold md.md_name.txt ~none:[] ~some:(fun name ->
          [
            typed_item ~name ~kind:Module
              ~children:
                (match md.md_type.mty_desc with
                | Tmty_signature s -> typed_signature_items s
                | _ -> [])
              ~deprecated:(typed_has_deprecated md.md_attributes)
              md.md_loc;
          ])
  | Tsig_recmodule mods -> List.filter_map typed_recmodule_item mods
  | Tsig_modtype mtd ->
      [
        typed_item ~name:mtd.mtd_name.txt ~kind:Module_type
          ~children:
            (match mtd.mtd_type with
            | Some { mty_desc = Tmty_signature s; _ } -> typed_signature_items s
            | _ -> [])
          ~deprecated:(typed_has_deprecated mtd.mtd_attributes)
          mtd.mtd_loc;
      ]
  | Tsig_exception exn -> [ typed_exception_item exn ]
  | Tsig_typext te -> List.map typed_extension_item te.tyext_constructors
  | Tsig_class classes ->
      List.map
        (fun (cd : Typedtree.class_description) ->
          typed_item ~name:cd.ci_id_name.txt ~kind:Class
            ~children:(typed_class_type_children cd.ci_expr)
            ~deprecated:(typed_has_deprecated cd.ci_attributes)
            cd.ci_loc)
        classes
  | Tsig_class_type classes ->
      List.map
        (fun (cd : Typedtree.class_type_declaration) ->
          typed_item ~name:cd.ci_id_name.txt ~kind:Class_type
            ~children:(typed_class_type_children cd.ci_expr)
            ~deprecated:(typed_has_deprecated cd.ci_attributes)
            cd.ci_loc)
        classes
  | Tsig_open _ | Tsig_include _ | Tsig_attribute _ | Tsig_modsubst _
  | Tsig_modtypesubst _ ->
      []

(* The items of one file name the same few types over and over: each name is
   held once, and so is each type with no variable and no cycle in it, which
   can stand for any other equal to it. A variable is never shared: a type is
   printed by telling its variables apart. *)
let share_shapes items =
  let site = site "" in
  let closed = Hashtbl.create 64 in
  let share (t : shape) =
    match Hashtbl.find_opt closed t.desc with
    | Some shared -> (shared, true)
    | None ->
        Hashtbl.replace closed t.desc t;
        (t, true)
  in
  let rec shape visiting (t : shape) =
    if List.memq t visiting then (t, false)
    else
      let visiting = t :: visiting in
      let all = List.for_all Fun.id in
      match t.desc with
      | Constr (name, predef, args) ->
          let args = List.map (shape visiting) args in
          t.desc <- Constr (intern site name, predef, List.map fst args);
          if all (List.map snd args) then share t else (t, false)
      | Arrow (label, dom, ret) ->
          let dom, d = shape visiting dom and ret, r = shape visiting ret in
          t.desc <- Arrow (label, dom, ret);
          if d && r then share t else (t, false)
      | Tuple fields ->
          let fields = List.map (fun (l, f) -> (l, shape visiting f)) fields in
          t.desc <- Tuple (List.map (fun (l, (f, _)) -> (l, f)) fields);
          if all (List.map (fun (_, (_, c)) -> c) fields) then share t
          else (t, false)
      | Poly (body, vars) ->
          t.desc <- Poly (fst (shape visiting body), vars);
          (t, false)
      | Row (Some (name, args), printed) ->
          let args = List.map (shape visiting) args in
          t.desc <- Row (Some (intern site name, List.map fst args), printed);
          if all (List.map snd args) then share t else (t, false)
      | Row (None, _) | Printed _ -> share t
      | Var _ -> (t, false)
  in
  let rec item i =
    {
      i with
      type_ = Option.map (fun t -> fst (shape [] t)) i.type_;
      children = List.map item i.children;
    }
  in
  List.map item items

let lazy_typed_items tree =
  lazy
    (share_shapes
       (match tree_of tree with
       | Some (`Implementation structure) -> typed_structure_items structure
       | Some (`Interface signature) -> typed_signature_items signature
       | None -> []))

(* {2 The outline the parse gives} *)

let source_kind : Outline.kind -> file_item_kind = function
  | Outline.Value -> Value
  | Outline.Type -> Type
  | Outline.Module -> Module
  | Outline.Module_type -> Module_type
  | Outline.Class -> Class
  | Outline.Class_type -> Class_type
  | Outline.Constructor -> Constructor
  | Outline.Exception -> Exception
  | Outline.Extension -> Extension
  | Outline.Field -> Field
  | Outline.Method -> Method
  | Outline.Instance_variable -> Instance_variable

(* A parsed declaration carries no type: an interface writes one for every
   value, but an implementation infers most of them, and only the typedtree
   knows what it inferred. What the source does write -- the labels of an arrow
   -- comes through. *)
let rec source_item (item : Outline.item) =
  {
    name = item.name;
    kind = source_kind item.kind;
    place = place_of_loc item.loc;
    deprecated = item.deprecated;
    deriving = item.deriving;
    type_ = None;
    arg_labels = item.arg_labels;
    children = List.map source_item item.children;
    mutable_field = item.mutable_field;
  }

let lazy_values tree =
  lazy
    (match tree_of tree with
    | Some (`Implementation structure) ->
        Function_metrics.of_structure structure
    | Some (`Interface _) | None -> [])

let is_module_name name =
  String.length name > 0
  && Char.uppercase_ascii name.[0] = name.[0]
  && Char.lowercase_ascii name.[0] <> name.[0]

let add_module_name acc name = if is_module_name name then name :: acc else acc

let module_names_of_name (name : Merlin.Refs.name) acc =
  List.fold_left add_module_name (add_module_name acc name.base) name.prefix

let module_names_of_ref acc r = module_names_of_name (reference_name r) acc

let lazy_module_names reference_outline =
  lazy
    (let refs : collected_refs = Lazy.force reference_outline in
     let names = [] in
     let names = Array.fold_left module_names_of_ref names refs.modules in
     let names = Array.fold_left module_names_of_ref names refs.types in
     let names = Array.fold_left module_names_of_ref names refs.exceptions in
     let names = Array.fold_left module_names_of_ref names refs.variants in
     let names = Array.fold_left module_names_of_ref names refs.identifiers in
     let names = Array.fold_left module_names_of_ref names refs.patterns in
     let names = Array.fold_left module_names_of_ref names refs.values in
     List.sort_uniq String.compare names)

let no_facts () = Fact.Unusable Absent
let no_signature _ = Fact.Unusable Absent

let v ?profiling ?service ~filename ~content ~typedtree ?(facts = no_facts)
    ?(signature = no_signature) () =
  let parse () =
    let ast =
      match Lazy.force content with
      | content -> Ast.v ?service ~filename ~content ()
      | exception Analysis_error msg ->
          Log.warn (fun m ->
              m "Failed to read %s for its declarations: %s" filename msg);
          Ast.v ?service ~filename ~content:"" ()
    in
    (Doc_comments.v ~filename ast, List.map source_item (Outline.v ast))
  in
  let parsed =
    lazy
      (match profiling with
      | Some prof -> Profiling.parse prof ~file:filename parse
      | None -> parse ())
  in
  let tree =
    { load = load_tree ~filename typedtree; held = None; found = None }
  in
  let values = lazy_values tree in
  let walk = lazy_walk ~filename tree in
  let reference_outline = lazy_reference_outline walk in
  let typed_items = lazy_typed_items tree in
  let resolved = lazy_resolved walk in
  let module_names = lazy_module_names reference_outline in
  let applications = lazy_applications walk in
  let asserts = lazy_asserts walk in
  let bindings = lazy_bindings walk in
  let message_matches = lazy_message_matches walk in
  {
    filename;
    lock = Eio.Mutex.create ();
    parsed;
    tree;
    facts = lazy (facts ());
    signature;
    values;
    reference_outline;
    typed_items;
    resolved;
    module_names;
    applications;
    asserts;
    bindings;
    message_matches;
  }

let filename t = t.filename
let pp ppf t = Fmt.string ppf t.filename
let typedtree t = with_lock t (fun () -> tree_of t.tree)
let values t = force t t.values

let facts t =
  match force t t.facts with
  | Fact.Facts unit -> Some unit
  | Unusable _ -> None
  | Signature _ -> fail "reading the facts of %s: a signature" t.filename
  | Failed reason -> fail "reading the facts of %s: %s" t.filename reason

let signature t artefact =
  match t.signature artefact with
  | Fact.Signature s -> Some s
  | Unusable _ -> None
  | Facts _ -> fail "reading the signature of %a: facts" Fpath.pp artefact
  | Failed reason ->
      fail "reading the signature of %a: %s" Fpath.pp artefact reason

let unusable_facts t =
  with_lock t (fun () ->
      if Lazy.is_val t.facts then
        match Lazy.force t.facts with
        | Fact.Unusable reason -> Some reason
        | Facts _ | Signature _ | Failed _ -> None
      else None)

let is_resolved t =
  with_lock t (fun () ->
      match t.tree.found with
      | Some found -> found
      | None -> Option.is_some (tree_of t.tree))

let release t =
  with_lock t (fun () ->
      match t.tree.held with
      | Some (Ok (Some _)) -> t.tree.held <- None
      | Some (Ok None | Error _) | None -> ())

let holds_tree t =
  with_lock t (fun () ->
      match t.tree.held with
      | Some (Ok (Some _)) -> true
      | Some (Ok None | Error _) | None -> false)

(* {2 Name} *)

module Name = struct
  type t = Merlin.Refs.name

  let to_string = Merlin.Refs.string_of_name
  let base (n : t) = n.base
  let prefix (n : t) = n.prefix

  let equals_path (n : t) path =
    let rec walk pre rem =
      match (pre, rem) with
      | [], [ b ] -> b = n.base
      | p :: ps, r :: rs when p = r -> walk ps rs
      | _ -> false
    in
    walk n.prefix path

  let pp ppf t = Fmt.string ppf (to_string t)
end

(* {2 Type_view} *)

module Type_view = struct
  type t = shape

  (* Every walk carries the nodes it has open and stops on reaching one again,
     as {!Type_walk} does over the compiler's graph. *)
  let enter visiting (t : t) ~cycle f =
    if List.memq t visiting then cycle else f (t :: visiting)

  let arrow (t : t) =
    match t.desc with
    | Arrow (label, dom, ret) -> Some (label, dom, ret)
    | _ -> None

  let is_function (t : t) = Option.is_some (arrow t)
  let is_variable (t : t) = match t.desc with Var _ -> true | _ -> false

  let tuple (t : t) =
    match t.desc with Tuple fields -> Some (List.map snd fields) | _ -> None

  let constr (t : t) =
    match t.desc with Constr (name, _, args) -> Some (name, args) | _ -> None

  let constrs t =
    let rec walk visiting t =
      enter visiting t ~cycle:[] (fun visiting ->
          match t.desc with
          | Constr (name, _, args) ->
              name :: List.concat_map (walk visiting) args
          | Tuple fields ->
              List.concat_map (fun (_, t) -> walk visiting t) fields
          | Arrow (_, dom, ret) -> walk visiting dom @ walk visiting ret
          | Poly (body, vars) ->
              walk visiting body @ List.concat_map (walk visiting) vars
          | Row (Some (name, args), _) ->
              name :: List.concat_map (walk visiting) args
          | Row (None, _) | Var _ | Printed _ -> [])
    in
    walk [] t

  let is_constr t ~path =
    match constr t with
    | Some (name, _) -> Name.equals_path name path
    | None -> false

  let is_predef (t : t) predef =
    match t.desc with Constr (_, p, _) -> p = predef | _ -> false

  let is_unit t = is_predef t Unit || is_constr t ~path:[ "Stdlib"; "unit" ]
  let is_bool t = is_predef t Bool || is_constr t ~path:[ "Stdlib"; "bool" ]

  let is_string t =
    is_predef t String || is_constr t ~path:[ "Stdlib"; "string" ]

  let is_list (t : t) ~elem =
    match t.desc with
    | Constr (_, List, [ arg ]) -> elem arg
    | Constr (name, _, [ arg ]) ->
        Name.equals_path name [ "Stdlib"; "list" ] && elem arg
    | _ -> false

  (* A cyclic arrow is its own return type, and that is what [~cycle] answers:
     the walk stops at the node it re-entered and hands that node back. *)
  let return_type (t : t) : t option =
    let rec walk visiting t =
      enter visiting t ~cycle:(Some t) (fun visiting ->
          match t.desc with
          | Arrow (_, _, ret) -> walk visiting ret
          | _ -> Some t)
    in
    walk [] t

  let returns_option (t : t) =
    let rec walk visiting t =
      enter visiting t ~cycle:false (fun visiting ->
          match t.desc with
          | Arrow (_, _, ret) -> walk visiting ret
          | Constr (name, predef, _) ->
              predef = Option || Name.equals_path name [ "Stdlib"; "option" ]
          | _ -> false)
    in
    walk [] t

  let count_unlabelled (t : t) ~match_ =
    let rec aux visiting acc (t : t) =
      enter visiting t ~cycle:acc (fun visiting ->
          match t.desc with
          | Arrow (Asttypes.Nolabel, dom, rest) ->
              let acc = if match_ dom then acc + 1 else acc in
              aux visiting acc rest
          | Arrow (_, _, rest) -> aux visiting acc rest
          | _ -> acc)
    in
    aux [] 0 t

  (* The printer builds the tree the compiler's own printer builds for these
     shapes and prints it with the compiler's [Oprint], so the text and its
     line breaks are the compiler's. An anonymous variable is named by
     occurrence, skipping the names written in the source. *)
  module Out = Ocaml_typing.Outcometree

  let letter_of_int n =
    let letter = String.make 1 (Char.chr (Char.code 'a' + (n mod 26))) in
    if n / 26 = 0 then letter else letter ^ Int.to_string (n / 26)

  let named_vars t =
    let rec walk visiting acc t =
      enter visiting t ~cycle:acc (fun visiting ->
          match t.desc with
          | Var (Some name) when name <> "_" -> name :: acc
          | Var _ | Row _ | Printed _ -> acc
          | Arrow (_, dom, ret) -> walk visiting (walk visiting acc dom) ret
          | Tuple fields ->
              List.fold_left (fun acc (_, t) -> walk visiting acc t) acc fields
          | Constr (_, _, args) -> List.fold_left (walk visiting) acc args
          | Poly (body, vars) ->
              List.fold_left (walk visiting) (walk visiting acc body) vars)
    in
    walk [] [] t

  let out_ident (n : Name.t) =
    let ident s = Out.Oide_ident { Out.printed_name = s } in
    (* The compiler prints [Stdlib.M.t] as [M.t]. *)
    let prefix =
      match n.prefix with "Stdlib" :: prefix -> prefix | prefix -> prefix
    in
    match prefix with
    | [] -> ident n.base
    | first :: rest ->
        let path =
          List.fold_left (fun id s -> Out.Oide_dot (id, s)) (ident first) rest
        in
        Out.Oide_dot (path, n.base)

  let out_type t =
    let reserved = named_vars t in
    let names = ref [] in
    let counter = ref 0 in
    let used name =
      List.mem name reserved || List.exists (fun (_, n) -> n = name) !names
    in
    let rec fresh () =
      let name = letter_of_int !counter in
      incr counter;
      if used name then fresh () else name
    in
    let name_of (t : t) =
      match List.assq_opt t !names with
      | Some name -> name
      | None ->
          let name =
            match t.desc with
            | Var (Some name) ->
                let available name =
                  List.for_all (fun (_, n) -> n <> name) !names
                in
                if available name then name
                else
                  let rec suffixed i =
                    let n = name ^ Int.to_string i in
                    if available n then n else suffixed (i + 1)
                  in
                  suffixed 0
            | _ -> fresh ()
          in
          if name <> "_" then names := (t, name) :: !names;
          name
    in
    let rec tree visiting (t : t) =
      if List.memq t visiting then Out.Otyp_var (false, name_of t)
      else
        let visiting = t :: visiting in
        match t.desc with
        | Var _ -> Out.Otyp_var (false, name_of t)
        | Arrow (label, dom, ret) ->
            let dom =
              match label with
              | Asttypes.Optional _ -> (
                  match dom.desc with
                  | Constr (_, Option, [ arg ]) -> tree visiting arg
                  | _ -> Out.Otyp_stuff "<hidden>")
              | Asttypes.Nolabel | Asttypes.Labelled _ -> tree visiting dom
            in
            Out.Otyp_arrow (label, dom, tree visiting ret)
        | Tuple fields ->
            Out.Otyp_tuple
              (List.map (fun (label, t) -> (label, tree visiting t)) fields)
        | Constr (name, _, args) ->
            Out.Otyp_constr (out_ident name, List.map (tree visiting) args)
        | Poly (body, []) -> tree visiting body
        | Poly (body, vars) ->
            let vars = List.map name_of vars in
            Out.Otyp_poly (vars, tree visiting body)
        | Row (_, printed) | Printed printed -> Out.Otyp_stuff printed
    in
    tree [] t

  let pp ppf (t : t) =
    let buffer = Buffer.create 64 in
    let formatter = Format.formatter_of_buffer buffer in
    Merlin_utils.Format_doc.compat
      !Ocaml_typing.Oprint.out_type
      formatter (out_type t);
    Format.pp_print_flush formatter ();
    match Buffer.contents buffer with
    | "" -> (
        match constr t with Some (name, []) -> Name.pp ppf name | _ -> ())
    | s -> Fmt.string ppf s
end

(* {2 Item} *)

module Doc = struct
  type t = Doc_comments.comment

  let text (t : t) = t.text
  let loc (t : t) = t.loc
  let offset (t : t) = t.offset
end

module Item = struct
  type kind =
    | Value
    | Type
    | Module
    | Module_type
    | Class
    | Class_type
    | Constructor
    | Exception
    | Extension
    | Field
    | Method
    | Instance_variable

  (* The doc comments come from a parse of the source, which a rule that reads
     no doc comment does not pay for. *)
  type t = {
    item : file_item;
    filename : string;
    docstrings : unit -> Doc_comments.t;
  }

  let kind_of_item : file_item_kind -> kind = function
    | Value -> Value
    | Type -> Type
    | Module -> Module
    | Module_type -> Module_type
    | Class -> Class
    | Class_type -> Class_type
    | Constructor -> Constructor
    | Exception -> Exception
    | Extension -> Extension
    | Field -> Field
    | Method -> Method
    | Instance_variable -> Instance_variable

  let name (t : t) = t.item.name
  let kind (t : t) = kind_of_item t.item.kind
  let equal_kind (a : kind) (b : kind) = a = b
  let deprecated (t : t) = t.item.deprecated
  let loc (t : t) = loc_of_span ~filename:t.filename t.item.place.span

  (* The declaration's own byte range is the key: both trees come from the same
     buffer, so the parser and the typechecker record the same span for it. *)
  let doc (t : t) =
    Doc_comments.find (t.docstrings ()) ~start:t.item.place.start_offset
      ~stop:t.item.place.end_offset

  let derives (t : t) name = List.mem name t.item.deriving
  let type_sig (t : t) = t.item.type_

  (* A typed item reads its labels off its type rather than keep them twice. *)
  let arg_labels (t : t) =
    match t.item.type_ with
    | None -> t.item.arg_labels
    | Some ty ->
        let rec walk visiting (ty : shape) =
          if List.memq ty visiting then []
          else
            match ty.desc with
            | Arrow (label, _, rest) -> label :: walk (ty :: visiting) rest
            | _ -> []
        in
        walk [] ty

  let is_mutable_field (t : t) = t.item.mutable_field

  let children (t : t) =
    List.map
      (fun item -> { item; filename = t.filename; docstrings = t.docstrings })
      t.item.children
end

(* {2 Reference} *)

module Reference = struct
  type t = reference

  let name = reference_name

  let loc = function
    | Unplaced _ -> None
    | Placed { file; start_line; start_col; end_line; end_col; _ } ->
        Some (Merlin.Location.v ~file ~start_line ~start_col ~end_line ~end_col)

  let base e = Name.base (name e)
  let prefix e = Name.prefix (name e)
  let matches_path e path = Name.equals_path (name e) path
end

(* {2 Value_sig} *)

module Value_sig = struct
  type t = Merlin.Refs.value_sig

  let name (v : t) = v.name
  let loc (v : t) = v.location
  let type_path (v : t) = v.type_path
end

(* {2 Call} *)

module Call = struct
  type arg = {
    callee : Merlin.Refs.name option;
    span : span;
    filename : string;
  }

  type t = {
    callee : Merlin.Refs.name;
    args : arg list;
    loc : Merlin.Location.t;
  }

  let callee t = t.callee
  let args t = t.args
  let loc t = t.loc

  module Arg = struct
    let loc a = loc_of_span ~filename:a.filename a.span

    let is_call (a : arg) ~path =
      match a.callee with
      | None -> false
      | Some name -> Name.equals_path name path
  end
end

(* {2 Message_match} *)

module Binding = struct
  type t = { name : string; loc : Merlin.Location.t }

  let name t = t.name
  let loc t = t.loc
end

module Message_match = struct
  type t = { type_path : Merlin.Refs.name; loc : Merlin.Location.t }

  let type_path t = t.type_path
  let loc t = t.loc
end

(* {2 Top-level accessors} *)

let view_items t items =
  let docstrings () = fst (force t t.parsed) in
  List.map (fun item -> { Item.item; filename = t.filename; docstrings }) items

let items t = view_items t (snd (force t t.parsed))
let typed_items t = view_items t (force t t.typed_items)

let rec flatten_items items =
  List.concat_map (fun item -> item :: flatten_items (Item.children item)) items

let all_items t = flatten_items (items t)
let typed_all_items t = flatten_items (typed_items t)

let value_items t =
  List.filter (fun item -> Item.kind item = Item.Value) (all_items t)

let outline_refs t = force t t.reference_outline
let outline_identifiers t = Array.to_list (outline_refs t).identifiers
let outline_patterns t = Array.to_list (outline_refs t).patterns
let outline_variants t = Array.to_list (outline_refs t).variants

let outline_variant_definitions t =
  Array.to_list (force t t.reference_outline).variant_definitions

let outline_modules t = Array.to_list (outline_refs t).modules

let outline_module_definitions t =
  Array.to_list (force t t.reference_outline).module_definitions

let outline_types t = Array.to_list (outline_refs t).types

let outline_type_definitions t =
  Array.to_list (force t t.reference_outline).type_definitions

let outline_exceptions t = Array.to_list (outline_refs t).exceptions
let outline_values t = Array.to_list (outline_refs t).values

let resolved_identifiers t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.identifiers)
    (force t t.resolved)

let resolved_patterns t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.patterns)
    (force t t.resolved)

let resolved_variants t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.variants)
    (force t t.resolved)

let resolved_modules t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.modules)
    (force t t.resolved)

let resolved_types t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.types)
    (force t t.resolved)

let resolved_exceptions t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.exceptions)
    (force t t.resolved)

let resolved_values t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.values)
    (force t t.resolved)

let resolved_signatures t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.value_sigs)
    (force t t.resolved)

let referenced_module_names t = force t t.module_names

let iter_applications t f =
  force t t.applications
  |> Array.iter (fun { callee; span; args } ->
      let loc = loc_of_span ~filename:t.filename span in
      let args =
        let arg (arg : application_arg) : Call.arg =
          { callee = arg.callee; span = arg.span; filename = t.filename }
        in
        List.map arg args
      in
      let call = { Call.callee; args; loc } in
      f call)

let iter_asserts t f =
  force t t.asserts
  |> Array.iter (fun span -> f (loc_of_span ~filename:t.filename span))

let iter_bindings t f =
  force t t.bindings
  |> Array.iter (fun ({ name; span } : binding_site) ->
      f { Binding.name; loc = loc_of_span ~filename:t.filename span })

let iter_message_matches t f =
  force t t.message_matches
  |> Array.iter (fun { type_path; span } ->
      f { Message_match.type_path; loc = loc_of_span ~filename:t.filename span })

let calls_path t path =
  let found = ref false in
  iter_applications t (fun call ->
      if Name.equals_path (Call.callee call) path then found := true);
  !found

let references_path t path =
  match resolved_identifiers t with
  | None -> false
  | Some refs -> List.exists (fun r -> Reference.matches_path r path) refs

let ends_with ~suffix path =
  let rec drop n xs =
    if n <= 0 then xs else match xs with [] -> [] | _ :: xs -> drop (n - 1) xs
  in
  let len = List.length path in
  let suffix_len = List.length suffix in
  len >= suffix_len && drop (len - suffix_len) path = suffix

let references_suffix t suffix =
  match resolved_identifiers t with
  | None -> false
  | Some refs ->
      List.exists
        (fun r ->
          let name = Reference.name r in
          ends_with ~suffix (Name.prefix name @ [ Name.base name ]))
        refs
