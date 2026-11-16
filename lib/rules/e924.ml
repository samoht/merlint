type problem =
  | No_file of string
  | No_anchor of string * string
  | No_path of string
  | Past_end of string * int * int
  | Undefined of string * string

type payload = { file : string; line : int; problem : problem }

let exists p = Sys.file_exists (Fpath.to_string p)

let inside ~root p =
  Fpath.is_prefix (Fpath.to_dir_path root) p || Fpath.equal root p

let content ctx p =
  try Some (Context.file_content ctx (Project_index.Path.v (Fpath.to_string p)))
  with Sys_error _ | File_view.Analysis_error _ -> None

let is_ocaml p = Fpath.has_ext ".ml" p || Fpath.has_ext ".mli" p

(* The fragment [#L12] or [#L12-L20] a code host gives a line range. *)
let line_fragment frag =
  let line s =
    if String.length s > 1 && s.[0] = 'L' then
      int_of_string_opt (String.sub s 1 (String.length s - 1))
    else None
  in
  match String.split_on_char '-' frag with
  | [ a ] -> Option.map (fun a -> (a, a)) (line a)
  | [ a; b ] -> (
      match (line a, line b) with Some a, Some b -> Some (a, b) | _ -> None)
  | _ -> None

let check_lines ctx ~shown target (a, b) =
  match content ctx target with
  | None -> None
  | Some text ->
      let n = Doc_refs.line_count text in
      if max a b > n then Some (Past_end (shown, max a b, n)) else None

let check_fragment ctx ~anchors ~self ~self_text ~shown target frag =
  if frag = "" then None
  else if Fpath.has_ext ".md" target then
    let text () =
      if Fpath.equal target self then Some self_text else content ctx target
    in
    match Doc_refs.Anchors.find anchors target text with
    | None -> None
    | Some defined ->
        if List.mem (Doc_refs.fragment frag) defined then None
        else Some (No_anchor (shown, frag))
  else
    match line_fragment frag with
    | Some range -> check_lines ctx ~shown target range
    | None -> None

let check_link ctx ~anchors ~root ~doc ~text dest =
  match Doc_refs.split_dest dest with
  | None -> None
  | Some ("", frag) ->
      check_fragment ctx ~anchors ~self:doc ~self_text:text ~shown:"" doc frag
  | Some (path, frag) -> (
      match Fpath.of_string path with
      | Error _ -> Some (No_file path)
      | Ok rel ->
          let target = Fpath.(normalize (parent doc // rel)) in
          let target = Fpath.rem_empty_seg target in
          if not (inside ~root target) then None
          else if not (exists target) then Some (No_file path)
          else
            check_fragment ctx ~anchors ~self:doc ~self_text:text ~shown:path
              target frag)

(* The bases a written path is read against: the page's directory and each
   one above it up to the root. A path that starts with [./] or [../] is
   read against the page's directory alone. *)
let bases ~root doc path =
  let dir = Fpath.parent doc in
  if String.starts_with ~prefix:"." path then [ dir ]
  else
    let rec up acc d =
      if
        inside ~root d
        && not (Fpath.equal (Fpath.to_dir_path d) (Fpath.to_dir_path root))
      then up (d :: acc) (Fpath.parent (Fpath.rem_empty_seg d))
      else List.rev (Fpath.to_dir_path root :: acc)
    in
    up [] dir

let first_segment path =
  match String.split_on_char '/' path with s :: _ -> s | [] -> path

(* What a build makes rather than the tree holds: an executable, a bytecode
   or native object, a library archive. *)
let built =
  [
    ".exe";
    ".bc";
    ".js";
    ".cmi";
    ".cmo";
    ".cmx";
    ".cmt";
    ".cmti";
    ".cma";
    ".cmxa";
    ".o";
    ".a";
    ".so";
  ]

let is_built path = List.exists (fun e -> Filename.check_suffix path e) built

(* Whether [p] is a target the [dune] file of its directory names outside a
   comment, a source a rule generates. *)
let generated ctx p =
  let dir = Fpath.parent p in
  let name = Fpath.basename p in
  match content ctx Fpath.(dir / "dune") with
  | None -> false
  | Some text ->
      let code line =
        match String.index_opt line ';' with
        | Some k -> String.sub line 0 k
        | None -> line
      in
      let text =
        String.concat "\n" (List.map code (String.split_on_char '\n' text))
      in
      Doc_refs.defines ~ocaml:false ~name text

let letters s =
  String.exists (function 'a' .. 'z' | 'A' .. 'Z' -> true | _ -> false) s

(* Whether a path is the tree's: the directory it names a file in is there
   below one of [bases]. A layout given as an example names a directory the
   tree does not have, and a single segment ([traces/]) names a kind of
   directory, not one of the tree's. *)
let rooted ~bases holder =
  (not (Fpath.is_current_dir holder))
  && List.exists
       (fun b ->
         Sys.file_exists (Fpath.to_string Fpath.(normalize (b // holder))))
       bases

let skipped path =
  let first = first_segment path in
  first = ""
  || first.[0] = '_'
  || first = ".git"
  || (not (letters first))
  || is_built path

(* The file or directory [rel] names below the first of [bases] that holds
   it, or a source the [dune] file there generates. *)
let target ctx ~root ~bases rel =
  List.find_map
    (fun b ->
      let p = Fpath.(normalize (b // rel)) in
      if inside ~root p && (exists p || generated ctx p) then Some p else None)
    bases

let check_cite ctx ~path p = function
  | Doc_refs.Lines (a, b) -> check_lines ctx ~shown:path p (a, b)
  | Doc_refs.Name name -> (
      match content ctx p with
      | None -> None
      | Some text ->
          if Doc_refs.defines ~ocaml:(is_ocaml p) ~name text then None
          else Some (Undefined (path, name)))

let check_path ctx ~root ~doc path cite =
  match Fpath.of_string path with
  | Error _ -> None
  | Ok rel -> (
      let bases = bases ~root doc path in
      let holder = Fpath.parent (Fpath.rem_empty_seg rel) in
      if skipped path || not (rooted ~bases holder) then None
      else
        match (target ctx ~root ~bases rel, cite) with
        | None, _ -> Some (No_path path)
        | Some _, None -> None
        | Some p, Some cite ->
            let s = Fpath.to_string p in
            if Sys.file_exists s && not (Sys.is_directory s) then
              check_cite ctx ~path p cite
            else None)

(* The location is relative to the working directory, as the engine reads
   every finding's file when it looks up the [merlint.toml] that governs it;
   the message names the page relative to the project root. *)
let issue ~doc ~display line problem =
  let file = Fpath.to_string (Loc.current_dir_relative doc) in
  let loc =
    Merlin.Location.v ~file ~start_line:line ~start_col:0 ~end_line:line
      ~end_col:0
  in
  Issue.v ~loc { file = display; line; problem }

let check_doc ctx ~anchors ~root path =
  let doc = Project_index.Path.fpath path in
  match Doc_refs.kind_of_file (Fpath.to_string doc) with
  | None -> []
  | Some kind -> (
      match
        try Some (Context.file_content ctx path)
        with Sys_error _ | File_view.Analysis_error _ -> None
      with
      | None -> []
      | Some text ->
          let display = Context.project_relative_path ctx path in
          List.filter_map
            (fun r ->
              match r with
              | Doc_refs.Link { line; dest } ->
                  Option.map (issue ~doc ~display line)
                    (check_link ctx ~anchors ~root ~doc ~text dest)
              | Doc_refs.Path { line; path; cite } ->
                  Option.map (issue ~doc ~display line)
                    (check_path ctx ~root ~doc path cite))
            (Doc_refs.refs kind text))

(* The pages of a run: the Markdown and odoc files it judges by name, less a
   cram test's fixtures, a vendored copy, and what sits under a directory dune
   skips ([.] or [_] first) or [node_modules]. *)
let pages ctx =
  let index = Context.index ctx in
  let hidden seg =
    seg <> "" && (seg.[0] = '.' || seg.[0] = '_' || seg = "node_modules")
  in
  Context.named ctx
  |> List.filter (fun p ->
      let f = Project_index.Path.fpath p in
      let rel = Context.project_relative_path ctx p in
      Option.is_some (Doc_refs.kind_of_file rel)
      && (not (List.exists hidden (String.split_on_char '/' rel)))
      && (not (Project_index.in_cram_test index f))
      && not (Project_index.is_vendored_path index f))

let check ctx =
  let root = Project_index.Path.fpath (Context.project_root ctx) in
  let anchors = Doc_refs.Anchors.v () in
  List.concat_map (check_doc ctx ~anchors ~root) (pages ctx)

let pp_problem ppf = function
  | No_file p -> Fmt.pf ppf "links to %s, which is not there" p
  | No_anchor ("", f) ->
      Fmt.pf ppf "links to #%s, which no heading here defines" f
  | No_anchor (p, f) ->
      Fmt.pf ppf "links to %s#%s, which no heading of %s defines" p f p
  | No_path p -> Fmt.pf ppf "names %s, which is not there" p
  | Past_end (p, n, last) ->
      Fmt.pf ppf "cites line %d of %s, which ends at line %d" n p last
  | Undefined (p, name) ->
      Fmt.pf ppf "cites %s:%s, which %s does not define" p name p

let pp ppf { file; line; problem } =
  Fmt.pf ppf "%s:%d: %a" file line pp_problem problem

let rule =
  Rule.v ~code:"E924" ~title:"Dead reference in documentation"
    ~hint:
      "A Markdown or odoc page names only what is there: each relative link \
       resolves to a file, each #fragment to a heading or anchor of its \
       target, each path written as code (`lib/foo.ml`) to a file or \
       directory, and each citation (`lib/foo.ml:120`, `lib/foo.ml:decode`) to \
       a line inside the file or a name it defines. Point the reference at \
       what the tree holds now, or delete the sentence when its subject is \
       gone."
    ~category:Rule.Documentation ~examples:[] ~pp (Project check)
