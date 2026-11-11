type payload = { dir : string }

let check (ctx : Context.project) =
  let dirs = Interop.oracle_dirs_for ctx in
  List.filter_map
    (fun (d : Interop.oracle_dir) ->
      let scripts =
        Project_index.Path.fpath Project_index.Path.(d.path / "scripts")
      in
      let has_python =
        Fs.readdir_or_empty scripts
        |> List.exists (fun f -> Filename.check_suffix f ".py")
      in
      let requirements = Fpath.(scripts / "requirements.txt") in
      if has_python && not (Fs.file_exists requirements) then
        let loc = Loc.in_file requirements in
        Some (Issue.v ~loc { dir = Interop.display d })
      else None)
    dirs

let pp ppf { dir } =
  Fmt.pf ppf "Python oracle %s/scripts/ missing requirements.txt" dir

let rule =
  Rule.v ~code:"E805" ~title:"Missing requirements.txt"
    ~category:Interop_testing
    ~hint:
      "Python oracles must pin dependencies in requirements.txt with exact \
       versions (e.g. crcmod==1.7). This ensures reproducible trace generation \
       without depending on local installs."
    ~examples:[] ~pp (Project check)
