type payload = { package : string; named : string }

module P = Project_index.Package
module S = Dep_deps.String_set

let code = "E965"

(* The packages the workspace builds from its own source, vendored ones
   included: a monorepo's root names none of them, whatever their place. *)
let workspace index =
  Project_index.source_package_list ~include_vendored:true index
  |> List.filter (fun p -> not (P.is_anonymous p))
  |> List.map P.name |> S.of_list

let check_package ~workspace package =
  let self = P.name package in
  List.concat
    [
      P.depends package;
      P.build_depends package;
      P.test_depends package;
      P.doc_depends package;
      P.dev_setup_depends package;
    ]
  |> List.sort_uniq String.compare
  |> List.filter (fun n -> (not (String.equal n self)) && S.mem n workspace)
  |> List.map (fun named -> { package = self; named })

let check (ctx : Context.project) =
  let workspace = workspace (Context.index ctx) in
  Dep_deps.run_per_package ctx ~rule:code ~check_package:(fun pkg ->
      if P.is_dependency_only pkg then check_package ~workspace pkg else [])

let pp ppf p =
  Fmt.pf ppf "%s.opam names %s, a package of this workspace. Remove it."
    p.package p.named

let rule =
  Rule.v ~code ~title:"Workspace package in a dependency-only package"
    ~category:Rule.Project_structure
    ~hint:
      "A dependency-only package ([(allow_empty)], installing nothing, such as \
       a monorepo's root) lists what its workspace needs from outside, and is \
       installed as [opam install --deps-only <pkg>.opam]. A package of the \
       workspace named in any of its scopes is then taken from a repository, \
       at whatever version the repository holds and bound by no lock, instead \
       of being built from the workspace's source, and that copy need not \
       compile against the rest. Remove the entry: the workspace builds the \
       package, and a rule running its binary needs no declaration in a \
       dependency-only package (E941)."
    ~examples:[] ~pp (Project check)
