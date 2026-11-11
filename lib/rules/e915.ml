type finding = Missing_tags | Missing_org | Unknown_topic of string
type payload = { package : string; opam : string; findings : finding list }

(* A tag [ns:value] carries a namespace ([org:], [area:], [std:], ...); a
   topic from categories.toml never contains a colon. *)
let namespace tag =
  match String.index_opt tag ':' with
  | Some i when i > 0 -> Some (String.sub tag 0 i)
  | _ -> None

let check_tags ~topics ~has_tags tags =
  let findings = ref [] in
  (if not has_tags then findings := [ Missing_tags ]
   else
     let has_org = List.exists (fun t -> namespace t = Some "org") tags in
     if not has_org then findings := Missing_org :: !findings;
     if topics <> [] then
       List.iter
         (fun tag ->
           if namespace tag = None && not (List.mem tag topics) then
             findings := Unknown_topic tag :: !findings)
         tags);
  List.rev !findings

(* Two signals enable this rule:

   - [sources.toml] at the project root: the monopam marker that maps
     subtree directories to upstream URLs. Single-package projects don't
     have one.
   - [categories.toml] at the project root: the rule's own vocabulary
     file. Its presence means the project is opting into the
     tagged-opam convention even outside a monopam monorepo.

   Either one is enough; absent both, the rule stays silent. *)
let opted_in root =
  Fs.file_exists Fpath.(root / "sources.toml")
  || Fs.file_exists Fpath.(root / "categories.toml")

let loc_in_project path = Loc.current_dir_relative path |> Loc.in_file

let issue_for_package ~topics pkg =
  let name = Project_index.Package.name pkg in
  let opam = name ^ ".opam" in
  let tags = Project_index.Package.tags pkg in
  let has_tags = Project_index.Package.has_tags pkg in
  match check_tags ~topics ~has_tags tags with
  | [] -> None
  | findings ->
      let loc =
        match Project_index.Package.opam_path pkg with
        | Some path -> loc_in_project path
        | None -> Loc.in_file (Fpath.v opam)
      in
      Some (Issue.v ~loc { package = name; opam; findings })

let check (ctx : Context.project) =
  let root = Project_index.Path.fpath (Context.project_root ctx) in
  if not (opted_in root) then []
  else
    let topics =
      match Categories.load root with [] -> ctx.config.topics | slugs -> slugs
    in
    Context.index ctx |> Project_index.source_package_list
    |> List.filter (fun pkg -> not (Project_index.Package.is_anonymous pkg))
    |> List.filter_map (issue_for_package ~topics)

let pp ppf { package; opam; findings } =
  let describe = function
    | Missing_tags -> "missing tags: field"
    | Missing_org -> "tags: missing org:* marker"
    | Unknown_topic t -> Fmt.str "unknown topic %S" t
  in
  Fmt.pf ppf "%s/%s: %s" package opam
    (String.concat "; " (List.map describe findings))

let rule =
  Rule.v ~code:"E915" ~title:"Opam tag metadata"
    ~hint:
      "Runs only when the project root has a sources.toml (monopam monorepo \
       marker) or a categories.toml (the tag vocabulary). When it does run, \
       every *.opam must declare tags: [\"org:<your-org>\" \"<topic>\" ...] \
       where each topic is a slug from categories.toml / merlint.toml's topics \
       list. Edit the package's dune-project so dune regenerates the opam \
       file."
    ~category:Rule.Project_structure ~examples:[] ~pp (Project check)
