type payload = { dune : string }

let parse_dune ctx file =
  match Dune.of_string (Dune.Codec.file ()) (Context.file_content ctx file) with
  | Ok dune -> Some dune
  | Error _ -> None
  | exception (File_view.Analysis_error _ | Sys_error _) -> None

(* Whether [dir] holds a cram page, a [NAME.t] file or directory. *)
let cram_pages dir =
  match Sys.readdir (Project_index.Path.to_string dir) with
  | names -> Array.exists (fun n -> Filename.check_suffix n ".t") names
  | exception Sys_error _ -> false

let check_dir ctx dir =
  let file = Project_index.Path.(dir / "dune") in
  match parse_dune ctx file with
  | Some dune
    when Dune.File.mdx_stanzas dune <> []
         && not (Dune.File.runs_pages_alone ~cram_pages:(cram_pages dir) dune)
    ->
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
    "%s declares an mdx stanza beside another runtest producer (a test, a \
     runtest rule or alias, inline tests, a dynamic include or a cram page), \
     so its directory's runtest, the one alias that compiles its pages, runs a \
     test too. Move the mdx stanza and its pages to a directory of their own."
    dune

let rule =
  Rule.v ~code:"E964" ~title:"Mdx page beside a test" ~category:Testing
    ~hint:
      "An mdx stanza takes no alias of its own: a page is compiled only by its \
       directory's runtest, so a check that compiles pages builds the runtest \
       of each directory that holds its pages alone, and runs no test there. A \
       page beside a test, a runtest rule, inline tests, a dynamic include or \
       a cram page goes to a directory of its own."
    ~examples:[] ~pp (Project check)
