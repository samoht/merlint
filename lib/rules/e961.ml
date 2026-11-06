type kind =
  | Missing  (** The package lists the provider in no scope. *)
  | Cycle
      (** The provider depends back on the package, so no scope of the package's
          opam file can hold it. *)

type payload = {
  package : string;
  missing_dep : string;
  library : string;
  kind : kind;
}

module P = Project_index.Package
module S = Dep_deps.String_set

let code = "E961"

(* What [opam install --with-test] installs for a package's tests to build: its
   runtime, [{build}] and [{with-test}] dependencies. A [{with-doc}] or
   [{with-dev-setup}] entry is not installed by it. *)
let declared package =
  List.concat
    [ P.depends package; P.build_depends package; P.test_depends package ]
  |> S.of_list

let is_exempt used_pkg =
  S.mem used_pkg Dep_deps.build_tools || Dep_deps.is_conf_pkg used_pkg

let check_use ~note ~package ~declared ~own library =
  if Dep_deps.is_builtin library || S.mem library own then None
  else
    match Project_index.library_used_by package library with
    | None ->
        Dep_deps.note_unresolved ~note ~package ~what:`Library library;
        None
    | Some lib ->
        let used = Project_index.Library.package lib in
        let used_pkg = P.name used in
        let finding kind =
          Some
            { package = P.name package; missing_dep = used_pkg; library; kind }
        in
        if String.equal used_pkg (P.name package) || is_exempt used_pkg then
          None
        else if Dep_deps.reaches used ~target:(P.name package) then
          finding Cycle
        else if S.mem used_pkg declared then None
        else finding Missing

(* One finding per missing package, naming the first library that needs it: a
   test linking five libraries of one package lacks one declaration. *)
let check_package ~note package =
  let declared = declared package in
  let own = Dep_deps.own_libs package in
  P.test_library_uses package
  |> List.sort_uniq String.compare
  |> List.filter_map (check_use ~note ~package ~declared ~own)
  |> List.fold_left
       (fun acc p ->
         if List.exists (fun q -> q.missing_dep = p.missing_dep) acc then acc
         else p :: acc)
       []
  |> List.rev

let check (ctx : Context.project) =
  let note = Dep_deps.resolution_note ctx ~rule:code in
  Dep_deps.run_per_package
    ~check_package:(fun pkg ->
      if P.is_dependency_only pkg then [] else check_package ~note pkg)
    (Context.index ctx)

let pp ppf p =
  match p.kind with
  | Missing ->
      Fmt.pf ppf
        "%s's tests use library %s (from package %s), but %s.opam lists %s in \
         no scope [opam install --with-test] installs. Add it under \
         [{with-test}]."
        p.package p.library p.missing_dep p.package p.missing_dep
  | Cycle ->
      Fmt.pf ppf
        "%s's tests use library %s (from package %s), but %s depends on %s, so \
         declaring it makes a cycle opam cannot install. Give the stanza \
         [(package %s)], whose install has both."
        p.package p.library p.missing_dep p.missing_dep p.package p.missing_dep

let rule =
  Rule.v ~code ~title:"Missing test dependency" ~category:Rule.Project_structure
    ~hint:
      "A library named in the [(libraries ...)] of a [(test ...)] / [(tests \
       ...)] stanza, of a private executable attached to [runtest], or of an \
       [(mdx ...)] stanza (which dune links against [mdx.test] and [mdx.top]) \
       resolves to an opam package that must appear in the package's \
       [depends:], as a runtime, [{build}] or [{with-test}] entry. Otherwise \
       [opam install --with-test] from a fresh switch cannot build the tests. \
       In a hand-written [<pkg>.opam], add [\"P\" {with-test}]; in a \
       [dune-project] [(package (depends ...))] stanza, add [(P :with-test)]. \
       Builtin libraries (unix, str, threads, ...), build-tool packages dune \
       resolves separately (ocaml, dune, js_of_ocaml), [conf-*] system \
       wrappers and the package's own libraries are exempt. When P depends, \
       through its runtime or [{build}] entries, on the package under test, no \
       entry can hold it: opam cannot install the cycle. The test belongs to \
       P: give its stanza [(package P)]."
    ~examples:[] ~pp (Project check)
