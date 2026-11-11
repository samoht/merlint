type payload = { package : string; path : Fpath.t }

let check (ctx : Context.project) =
  let root = Project_index.Path.fpath (Context.project_root ctx) in
  let issues = ref [] in
  let packages = Fs.readdir_or_empty root in
  List.iter
    (fun pkg ->
      let test_dir = Fpath.(root / pkg / "test") in
      let is_cram name full =
        Filename.check_suffix name ".t"
        && ((not (Fs.is_directory full && Fs.file_exists full))
           || Fs.file_exists Fpath.(full / "run.t"))
      in
      if pkg <> "_build" && pkg <> "_opam" && Fs.file_exists test_dir then
        let entries = Fs.readdir_or_empty test_dir in
        List.iter
          (fun name ->
            let full = Fpath.(test_dir / name) in
            let ok = try is_cram name full with Sys_error _ -> false in
            if ok then
              let path = Fpath.(v "test" / name) in
              let loc = Loc.in_file Fpath.(v pkg // path) in
              issues := Issue.v ~loc { package = pkg; path } :: !issues)
          entries)
    packages;
  !issues

let pp ppf { package; path } =
  Fmt.pf ppf "%s/%a should live under %s/test/cram/" package Fpath.pp path
    package

let rule =
  Rule.v ~code:"E521" ~title:"Cram test outside test/cram/"
    ~category:Rule.Project_structure
    ~hint:
      "Move cram tests (.t files or .t/ directories) under the package's \
       test/cram/ umbrella. Shared driver exes go in test/cram/helpers/; shell \
       setup goes in test/cram/helpers.sh (sourced via (setup_scripts \
       helpers.sh))."
    ~examples:[] ~pp (Project check)
