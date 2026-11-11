type payload = { package : string; unused_dep : string }

module P = Project_index.Package
module S = Dep_deps.String_set

let code = "E962"

(* A test, fuzz or mdx stanza with no [(package ...)] in a root that declares
   several packages runs under the [runtest] of each of them, so its libraries
   are uses of each. E622, E727 and E922 ask for the field; until it is there the
   dependency is not unused. *)
let unattributed_uses package =
  let name = P.name package in
  Project_index.unattributed_stanza_groups (P.index package)
  |> List.filter (fun (g : Project_index.unattributed_stanza_group) ->
      List.mem name g.packages)
  |> List.concat_map (fun (g : Project_index.unattributed_stanza_group) ->
      List.concat_map
        (fun (s : Project_index.unattributed_stanza) ->
          match s.kind with
          | Mdx -> "mdx.test" :: "mdx.top" :: s.libraries
          | Test | Fuzz -> s.libraries)
        g.stanzas)

(* Every library any stanza of [package] links, in any scope: a [{with-test}]
   entry a runtime or dev stanza uses is misclassified, which E943 answers, not
   unused. *)
let library_uses package =
  List.concat
    [
      Dep_deps.closed_runtime_library_uses package;
      P.test_library_uses package;
      P.dev_library_uses package;
      unattributed_uses package;
    ]
  |> List.sort_uniq String.compare

let used_packages package libraries =
  List.fold_left
    (fun acc library ->
      Project_index.libraries_used_by package [ library ]
      |> List.fold_left
           (fun acc lib ->
             S.add (P.name (Project_index.Library.package lib)) acc)
           acc)
    (Dep_deps.bin_use_packages package)
    libraries

let is_unused ~package ~used ~markers dep =
  if Dep_deps.is_base_marker dep then not (S.mem dep markers)
  else (not (S.mem dep used)) && Dep_deps.provides_libraries package dep

let check_package package =
  let name = P.name package in
  let runtime = S.of_list (P.depends package) in
  let libraries = library_uses package in
  (* A depopt that gates a sub-library a stanza links is a use: E944 asks
     for it, as [base-threads] for [logs.threaded]. *)
  let gated = List.filter_map E944.required_depopt libraries |> S.of_list in
  let used = S.union gated (used_packages package libraries) in
  let markers = S.union gated (Dep_deps.base_markers libraries) in
  P.test_depends package
  |> List.sort_uniq String.compare
  |> List.filter (fun dep ->
      (not (String.equal dep name))
      && (not (S.mem dep runtime))
      && (not (Dep_deps.is_conf_pkg dep))
      && (not (S.mem dep Dep_deps.build_tools))
      && is_unused ~package ~used ~markers dep)
  |> List.map (fun dep -> { package = name; unused_dep = dep })

let check (ctx : Context.project) =
  Dep_deps.run_per_package ctx ~rule:code ~check_package:(fun pkg ->
      if P.is_dependency_only pkg then [] else check_package pkg)

let pp ppf p =
  Fmt.pf ppf
    "%s.opam declares %s under [{with-test}], but no stanza of package %s uses \
     it. Remove it."
    p.package p.unused_dep p.package

let rule =
  Rule.v ~code ~title:"Unused test dependency" ~category:Rule.Project_structure
    ~hint:
      "A [{with-test}] entry of [depends:] is installed by [opam install \
       --with-test] for the package's tests, so it must be a package one of \
       the package's stanzas uses: a library named in the [(libraries ...)] of \
       a test, an [(mdx ...)] stanza, a private or public executable or a \
       library, an executable a rule of its [runtest] runs (by [%{exe:...}], \
       by a path, or to build a file the rule reads), or a binary run as \
       [%{bin:NAME}]. A package-less [runtest] rule of a root with several \
       packages runs under each one's [runtest]. A [base-unix], [base-threads] \
       or [base-bigarray] marker is used when a stanza links [unix], [threads] \
       or [bigarray]. A package that provides no library (a tool a cram test \
       runs by name), [conf-*] system wrappers and build-tool packages (dune, \
       ocaml) are exempt, and an entry also listed as a runtime dependency is \
       E943's to judge."
    ~examples:[] ~pp (Project check)
