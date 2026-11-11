type payload = { dir : string }

let check (ctx : Context.project) =
  let dirs = Interop.oracle_dirs_for ctx in
  List.filter_map
    (fun (d : Interop.oracle_dir) ->
      let scripts =
        Project_index.Path.fpath Project_index.Path.(d.path / "scripts")
      in
      let has_rs dir =
        Fs.readdir_or_empty dir
        |> List.exists (fun f -> Filename.check_suffix f ".rs")
      in
      let has_rust =
        has_rs scripts
        ||
        let src = Fpath.(scripts / "src") in
        Fs.is_directory src && has_rs src
      in
      let cargo = Fpath.(scripts / "Cargo.toml") in
      if has_rust && not (Fs.file_exists cargo) then
        Some (Issue.v ~loc:(Loc.in_file cargo) { dir = Interop.display d })
      else None)
    dirs

let pp ppf { dir } = Fmt.pf ppf "Rust oracle %s/scripts/ missing Cargo.toml" dir

let rule =
  Rule.v ~code:"E807" ~title:"Missing Cargo.toml" ~category:Interop_testing
    ~hint:
      "Rust oracles must pin the upstream crate in Cargo.toml with a tagged \
       version or git rev. This ensures reproducible trace generation without \
       depending on local checkouts."
    ~examples:[] ~pp (Project check)
