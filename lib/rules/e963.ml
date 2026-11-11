type payload = { page : string; phrase : string }

(* A phrase that is a value's path alone, answered by its type: the toplevel
   prints the signature the page pins. *)
let path_phrase_re =
  Re.compile
    Re.(
      seq
        [
          bos;
          str "# ";
          rep1 (seq [ upper; rep (alt [ wordc; char '\'' ]); char '.' ]);
          alt [ lower; char '_' ];
          rep (alt [ wordc; char '\'' ]);
          str ";;";
          rep (alt [ char ' '; char '\t' ]);
          eos;
        ])

let typed_answer line = String.starts_with ~prefix:"- : " line

(* The first phrase of [content] that prints a value's type, by its line
   number. *)
let printed_type content =
  let lines = Array.of_list (String.split_on_char '\n' content) in
  let rec go i =
    if i + 1 >= Array.length lines then None
    else if Re.execp path_phrase_re lines.(i) && typed_answer lines.(i + 1) then
      Some (i + 1, lines.(i))
    else go (i + 1)
  in
  go 0

let is_test_page rel = List.mem "test" (Fpath.segs (Fpath.parent rel))

(* The closest directory at or above [dir] that is a [test/typing/]. *)
let rec typing_root dir =
  let parent = Fpath.parent dir in
  if Fpath.equal parent dir || Fpath.is_root dir then None
  else
    let dir' = Fpath.rem_empty_seg dir in
    if
      Fpath.basename dir' = "typing"
      && Fpath.basename (Fpath.rem_empty_seg parent) = "test"
    then Some dir'
    else if Fpath.is_current_dir dir' || Fpath.segs dir' = [ "." ] then None
    else typing_root parent

let content ctx path =
  try Some (Context.file_content ctx path)
  with Sys_error _ | File_view.Analysis_error _ -> None

(* [doc.path] as the project root reads it: a segment above the root is no
   test/ or typing/ of the project's. *)
let project_relative ctx path =
  Fpath.v (Context.project_relative_path ctx (Context.resolve ctx path))

let issue_for ctx (doc : Project_index.doc_file) =
  let rel = project_relative ctx doc.path in
  if not (doc.mdx && is_test_page rel) then None
  else
    match content ctx (Context.resolve ctx doc.path) with
    | None -> None
    | Some text -> (
        match printed_type text with
        | None -> None
        | Some (line, phrase) -> (
            match typing_root (Fpath.parent rel) with
            | Some _ -> None
            | None ->
                let page =
                  Fpath.to_string (Loc.current_dir_relative doc.path)
                in
                let loc =
                  Merlin.Location.v ~file:page ~start_line:line ~start_col:0
                    ~end_line:line ~end_col:(String.length phrase)
                in
                Some (Issue.v ~loc { page; phrase })))

let check (ctx : Context.project) =
  let index = Context.index ctx in
  Project_index.doc_files index
  |> List.filter (fun (d : Project_index.doc_file) ->
      not (Project_index.is_vendored_path index d.path))
  |> List.sort_uniq (fun (a : Project_index.doc_file) b ->
      Fpath.compare a.path b.path)
  |> List.filter_map (issue_for ctx)

let pp ppf { page; phrase } =
  Fmt.pf ppf
    "%s prints a type (%s) outside a test/typing/ tree, where a package keeps \
     the pages that pin an interface. Move the page below the package's \
     test/typing/."
    page phrase

let rule =
  Rule.v ~code:"E963" ~title:"Typing page outside test/typing" ~category:Testing
    ~hint:
      "A test page that prints a value's type ('# M.f;;' answered by '- : \
       ...') pins an interface. A package keeps such pages below its \
       test/typing/, so one alias, that tree's recursive runtest, builds every \
       page that pins one of its interfaces, and nothing else."
    ~examples:[] ~pp (Project check)
