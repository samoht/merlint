type payload = { page : Fpath.t; alias : string }

(* The aliases a build, a check or a merge queue asks of the whole tree. *)
let aliases = [ "all"; "check"; "default"; "doc"; "fmt"; "lint"; "runtest" ]

let alias_of name =
  if Filename.check_suffix name ".t" then
    let alias = Filename.chop_suffix name ".t" in
    if List.mem alias aliases then Some alias else None
  else None

let rec pages dir rel =
  List.concat_map
    (fun name ->
      let full = Fpath.(dir / name) and rel = Fpath.(rel / name) in
      match alias_of name with
      | Some alias -> [ { page = rel; alias } ]
      | None when Fs.is_directory full && not (Filename.check_suffix name ".t")
        ->
          pages full rel
      | None -> [])
    (Fs.readdir_or_empty dir)

let check (ctx : Context.project) =
  let root = Project_index.Path.fpath (Context.project_root ctx) in
  List.concat_map
    (fun pkg ->
      let cram = Fpath.(root / pkg / "test" / "cram") in
      if pkg = "_build" || pkg = "_opam" || not (Fs.file_exists cram) then []
      else
        List.map
          (fun p -> Issue.v ~loc:(Loc.in_file p.page) p)
          (pages cram Fpath.(v pkg / "test" / "cram")))
    (Fs.readdir_or_empty root)

let pp ppf { page; alias } =
  Fmt.pf ppf "%a joins the alias @%s" Fpath.pp page alias

let rule =
  Rule.v ~code:"E529" ~title:"Cram page named after a whole-tree alias"
    ~category:Rule.Project_structure
    ~hint:
      "Dune attaches a cram page to the alias of its own name, so a page named \
       check.t runs on every dune build @check, the compile-only alias, and \
       one named lint.t, fmt.t, doc.t or runtest.t on every build of that \
       alias. Name the page after what it tests, as pkg-check.t for the check \
       subcommand of pkg."
    ~examples:[] ~pp (Project check)
