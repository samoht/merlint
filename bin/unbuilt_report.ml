(* A source rule still reads each of these files. Only typed rules wait for
   the build context that selects it. *)
let print ~fs ~root ~report_path = function
  | [] -> ()
  | files ->
      let render file = report_path (Fpath.to_string file) in
      let roots = List.map Fpath.parent files |> List.sort_uniq Fpath.compare in
      let index =
        Project_index.build ~fs ~installed:Project_index.Skip ~roots
          ~monorepo:root ()
      in
      let selected file =
        Project_index.materialized_source_files index file
        |> List.concat_map (Merlint.Artefact.selected_sources ~root)
        |> List.map render
        |> List.sort_uniq String.compare
      in
      let width =
        List.fold_left
          (fun width file -> max width (String.length (render file)))
          0 files
      in
      Fmt.pr "Not in this build (type rules not run):@.";
      List.iter
        (fun file ->
          let reason =
            match selected file with
            | [] -> "disabled stanza"
            | sources -> "selects " ^ String.concat ", " sources
          in
          Fmt.pr "  %-*s  %s@." width (render file) reason)
        files;
      Fmt.pr "@."
