type payload = { dune : string }

let parse_dune ctx file =
  match Dune.of_string (Dune.Codec.file ()) (Context.file_content ctx file) with
  | Ok dune -> Some dune
  | Error _ -> None
  | exception (File_view.Analysis_error _ | Sys_error _) -> None

(* Whether [dir], read from the project root, lies below a test/ directory. *)
let in_test_tree ctx dir =
  Context.project_relative_path ctx dir
  |> String.split_on_char '/'
  |> List.mem "test"

let check_dir ctx dir =
  if not (in_test_tree ctx dir) then []
  else
    let file = Project_index.Path.(dir / "dune") in
    match parse_dune ctx file with
    | Some dune when Dune.File.mdx_stanzas dune <> [] ->
        [
          Issue.v
            ~loc:(Loc.in_file (Fpath.v (Project_index.Path.to_string file)))
            { dune = Project_index.Path.display file };
        ]
    | Some _ | None -> []

let check (ctx : Context.project) =
  let index = Context.index ctx in
  Project_index.dune_dirs index
  |> List.filter (fun d ->
      not
        (Project_index.is_vendored_path index d
        || Project_index.in_cram_test index d))
  |> List.filter_map (fun d ->
      match Context.resolve ctx d with
      | d -> Some d
      | exception Invalid_argument _ -> None)
  |> List.concat_map (check_dir ctx)

let pp ppf { dune } =
  Fmt.pf ppf
    "%s declares an mdx stanza in a test tree. mdx checks documentation, a \
     README's or an interface's examples. Turn what its pages check into unit \
     cases over the pure core, or cram pages for a command line's surface, \
     and delete the stanza and its pages."
    dune

let rule =
  Rule.v ~code:"E963" ~title:"Mdx stanza in a test tree" ~category:Testing
    ~hint:
      "An mdx stanza checks the examples of a README or an interface. A page \
       below test/ that mdx compiles, a typing page, a runtime contract or a \
       corpus of mutants, is a test written as prose, and each stanza links a \
       bytecode generator of its own. What it checks of a pure core becomes \
       unit cases in the package's test suite, what it checks of a command \
       line becomes cram pages, and the stanza goes."
    ~examples:[] ~pp (Project check)
