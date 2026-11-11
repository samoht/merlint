type payload = { directory : string; file : string; executable : string }

let parse_dune ctx file =
  match Dune.of_string (Dune.Codec.file ()) (Context.file_content ctx file) with
  | Ok dune -> Some dune
  | Error _ -> None
  | exception (File_view.Analysis_error _ | Sys_error _) -> None

let normalize path =
  match Fpath.of_string path with
  | Ok p -> Some Fpath.(p |> normalize |> rem_empty_seg |> to_string)
  | Error _ -> None

(* The private executables of [dune] a rule of [dune] runs to make [target]:
   an executable no stanza installs is one dune builds from the tree, test
   code among it. *)
let printers dune target =
  let private_targets =
    Dune.File.executables dune
    |> List.filter (fun exe -> Dune.File.Executable.public_names exe = [])
    |> List.concat_map (fun exe ->
        List.concat_map
          (fun name ->
            List.map (( ^ ) name) (Dune.File.Executable.link_extensions exe))
          (Dune.File.Executable.names exe))
  in
  Dune.File.rules dune
  |> List.filter (fun rule -> List.mem target (Dune.File.Rule.targets rule))
  |> List.concat_map Dune.File.Rule.action_deps
  |> List.filter_map (function
    | Dune.File.Rule.File path -> (
        match normalize path with
        | Some exe when List.mem exe private_targets -> Some exe
        | _ -> None)
    | _ -> None)
  |> List.sort_uniq String.compare

let check_dir ctx dir =
  let dune_file = Project_index.Path.(dir / "dune") in
  match parse_dune ctx dune_file with
  | None -> []
  | Some dune ->
      let loc =
        Merlin.Location.v
          ~file:(Project_index.Path.to_string dune_file)
          ~start_line:1 ~start_col:0 ~end_line:1 ~end_col:0
      in
      Dune.File.dynamic_includes dune
      |> List.concat_map (fun file ->
          match Fpath.of_string file with
          | Error _ -> []
          | Ok f -> (
              match
                Context.resolve ctx Fpath.(Project_index.Path.fpath dir // f)
              with
              | exception Invalid_argument _ -> []
              | included -> (
                  let producer = Project_index.Path.parent included in
                  match
                    parse_dune ctx Project_index.Path.(producer / "dune")
                  with
                  | None -> []
                  | Some producer_dune ->
                      printers producer_dune
                        (Project_index.Path.basename included)
                      |> List.map (fun exe ->
                          Issue.v ~loc
                            {
                              directory = Project_index.Path.display_dir dir;
                              file;
                              executable =
                                Project_index.Path.display
                                  Project_index.Path.(producer / exe);
                            }))))

let check (ctx : Context.project) =
  Project_index.dune_dirs (Context.index ctx)
  |> List.filter_map (fun d ->
      match Context.resolve ctx d with
      | d -> Some d
      | exception Invalid_argument _ -> None)
  |> List.concat_map (check_dir ctx)

let pp ppf { directory; file; executable } =
  Fmt.pf ppf
    "%sdune reads its rules from (dynamic_include %s), which %s prints: dune \
     builds and runs %s whenever it loads %s, so dune build -p PKG @install \
     needs every library it links"
    directory file executable executable directory

let rule =
  Rule.v ~code:"E528" ~title:"Rules Loaded by Running a Private Executable"
    ~category:Rule.Project_structure
    ~hint:
      "dune builds the FILE of a (dynamic_include FILE) as it loads the \
       directory's rules, and an opam install, dune build -p PKG @install, \
       loads every directory of the package with none of the libraries only \
       its tests link. A FILE printed by an executable no stanza installs \
       makes the install build and run that executable. Commit the printed \
       rules as dune.inc beside an (include dune.inc), print them into a build \
       target, and compare the two with (rule (aliases runtest check) (package \
       PKG) (action (diff DIR/dune.inc FILE))), which dune promote updates, as \
       nox-dune.cases documents."
    ~examples:[] ~pp (Project check)
