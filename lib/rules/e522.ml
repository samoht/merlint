type payload = { package : string; file : Fpath.t }

let modules_explicitly_claimed ctx dune_path =
  try
    match
      Context.file_content ctx dune_path |> Dune.of_string (Dune.Codec.file ())
    with
    | Ok file -> Dune.File.explicitly_claimed_modules file
    | Error _ -> []
  with File_view.Analysis_error _ -> []

let package_prefix pkg =
  let p =
    if String.starts_with ~prefix:"ocaml-" pkg then
      String.sub pkg 6 (String.length pkg - 6)
    else pkg
  in
  String.map (fun c -> if c = '-' then '_' else c) p ^ "_"

let prefixed_module ~prefix name =
  Filename.check_suffix name ".ml"
  && String.length name > String.length prefix + 3
  && String.starts_with ~prefix name

let issue_for_module pkg claimed prefix name =
  if prefixed_module ~prefix name then
    let mod_name = String.lowercase_ascii (Filename.chop_suffix name ".ml") in
    if List.mem mod_name claimed then None
    else
      let path = Fpath.(v pkg / "lib" / name) in
      let loc = Loc.in_file path in
      Some (Issue.v ~loc { package = pkg; file = path })
  else None

let package_issues ctx root pkg =
  let lib_dir = Fpath.(root / pkg / "lib") in
  if
    pkg = "_build" || pkg = "_opam" || pkg = ".git"
    || not (Fs.is_directory lib_dir)
  then []
  else
    let claimed =
      modules_explicitly_claimed ctx
        (Context.resolve ctx Fpath.(lib_dir / "dune"))
    in
    let prefix = package_prefix pkg in
    Fs.readdir_or_empty lib_dir
    |> List.filter_map (issue_for_module pkg claimed prefix)

let check (ctx : Context.project) =
  let root = Project_index.Path.fpath (Context.project_root ctx) in
  Fs.readdir_or_empty root |> List.concat_map (package_issues ctx root)

let pp ppf { package = _; file } =
  Fmt.pf ppf
    "%a uses package-prefixed module name; drop the prefix and let dune's \
     wrapping expose it as a submodule, or move it into a sublib directory"
    Fpath.pp file

let rule =
  Rule.v ~code:"E522"
    ~title:"Package-prefixed module in main lib/ instead of wrapped submodule"
    ~category:Rule.Project_structure
    ~hint:
      "Rename <pkg>/lib/<pkg>_foo.ml to <pkg>/lib/foo.ml (and update the .mli \
       similarly). Dune's default wrapped mode will expose it as <Pkg>.Foo. \
       For something that really needs its own public name, create a sublib \
       directory (<pkg>/lib_foo/ with its own dune) instead."
    ~examples:[] ~pp (Project check)
