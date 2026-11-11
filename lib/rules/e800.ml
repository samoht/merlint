type payload = { dir : string }

let check (ctx : Context.project) =
  let dirs = Interop.oracle_dirs_for ctx in
  List.filter_map
    (fun (d : Interop.oracle_dir) ->
      if d.has_scripts then
        let generate_sh =
          Project_index.Path.(d.path / "scripts" / "generate.sh")
        in
        if not (Fs.file_exists (Project_index.Path.fpath generate_sh)) then
          let loc =
            Loc.in_file
              (Fpath.v (Interop.display_child d "scripts/generate.sh"))
          in
          Some (Issue.v ~loc { dir = Interop.display d })
        else None
      else None)
    dirs

let pp ppf { dir } =
  Fmt.pf ppf "Interop test %s/scripts/ is missing generate.sh" dir

let rule =
  Rule.v ~code:"E800" ~title:"Missing generate.sh" ~category:Interop_testing
    ~hint:
      "Every interop test must have scripts/generate.sh as the single entry \
       point for trace regeneration via `dune build @traces`."
    ~examples:[] ~pp (Project check)
