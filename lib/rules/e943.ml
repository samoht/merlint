type suggestion = Test | Dev_setup | Remove

type payload = {
  package : string;
  misclassified_dep : string;
  used_via : string option;
  suggest : suggestion;
}

module P = Project_index.Package

let code = "E943"

let packages_of_lib ~note package lib =
  match Project_index.libraries_used_by package [ lib ] with
  | [] ->
      if not (Dep_deps.is_builtin lib) then
        Dep_deps.note_unresolved ~note ~package ~what:`Library lib;
      []
  | libs ->
      libs
      |> List.map Project_index.Library.package
      |> List.map Project_index.Package.name

let resolve_pkgs ~note package libs =
  List.fold_left
    (fun acc lib ->
      packages_of_lib ~note package lib
      |> List.fold_left (fun acc pkg -> Dep_deps.String_set.add pkg acc) acc)
    Dep_deps.String_set.empty libs

let example_lib_for libs ~package ~dep =
  let note (_ : string) = () in
  libs
  |> List.find_opt (fun lib -> List.mem dep (packages_of_lib ~note package lib))
  |> Option.value ~default:dep

let has_public_artifact package =
  Project_index.package_libraries package
  |> List.exists (fun lib ->
      Project_index.Library.public_name lib |> Option.is_some)
  || P.executable_stanzas package
     |> List.exists (fun (stanza : Project_index.source_stanza) ->
         stanza.public_names <> [])

(* The packages a scope's library uses reach: each library's provider, and a
   [base-*] marker through the compiler library it stands for, as [base-unix]
   through [unix], since a marker provides no library of its own, and the
   depopt a linked sub-library is gated on, which E944 asks for, as
   [base-threads] for [logs.threaded]. *)
let scope_packages ~note package uses =
  List.filter_map E944.required_depopt uses
  |> Dep_deps.String_set.of_list
  |> Dep_deps.String_set.union (resolve_pkgs ~note package uses)
  |> Dep_deps.String_set.union (Dep_deps.base_markers uses)

let check_package ~note package =
  let pkg_name = P.name package in
  let has_public_artifact = has_public_artifact package in
  let runtime_uses = Dep_deps.closed_runtime_library_uses package in
  let test_uses = P.test_library_uses package in
  let dev_uses = P.dev_library_uses package in
  let runtime_pkgs = scope_packages ~note package runtime_uses in
  let test_pkgs =
    Dep_deps.String_set.union
      (scope_packages ~note package test_uses)
      (Dep_deps.bin_use_packages package)
  in
  let dev_pkgs = scope_packages ~note package dev_uses in
  let finding dep used_via suggest =
    Some { package = pkg_name; misclassified_dep = dep; used_via; suggest }
  in
  List.filter_map
    (fun dep ->
      if String.equal dep pkg_name then None
      else if Dep_deps.is_conf_pkg dep then None
      else if Dep_deps.String_set.mem dep Dep_deps.build_tools then None
      else if Dep_deps.String_set.mem dep runtime_pkgs then None
      else if Dep_deps.String_set.mem dep test_pkgs then
        finding dep (Some (example_lib_for test_uses ~package ~dep)) Test
      else if Dep_deps.String_set.mem dep dev_pkgs then
        finding dep (Some (example_lib_for dev_uses ~package ~dep)) Dev_setup
      else if
        has_public_artifact
        && (Dep_deps.is_base_marker dep
           || Dep_deps.provides_libraries package dep)
      then finding dep None Remove
      else None)
    (P.depends package)

let check (ctx : Context.project) =
  let note = Dep_deps.resolution_note ctx ~rule:code in
  Dep_deps.run_per_package
    ~check_package:(fun pkg ->
      if P.is_dependency_only pkg then [] else check_package ~note pkg)
    (Context.index ctx)

let suggest_str = function
  | Test -> "{with-test}"
  | Dev_setup -> "{with-dev-setup}"
  | Remove -> "remove it"

let scope_str = function
  | Test -> "test-scope stanzas (tests or runtest-attached executables)"
  | Dev_setup ->
      "dev-scope stanzas (private executables not attached to runtest)"
  | Remove -> "no stanza in this package"

let pp ppf p =
  match (p.suggest, p.used_via) with
  | Remove, _ ->
      Fmt.pf ppf
        "%s.opam declares %s in [depends:], but %s is not reached by any \
         stanza in package %s. Move it to the package that uses it, or remove \
         it."
        p.package p.misclassified_dep p.misclassified_dep p.package
  | (Test | Dev_setup), Some used_via ->
      Fmt.pf ppf
        "%s.opam declares %s in [depends:], but %s is only reached through %s \
         (e.g. library %s). Move it under a [%s] filter."
        p.package p.misclassified_dep p.misclassified_dep (scope_str p.suggest)
        used_via (suggest_str p.suggest)
  | (Test | Dev_setup), None ->
      Fmt.pf ppf
        "%s.opam declares %s in [depends:], but %s is only reached through %s. \
         Move it under a [%s] filter."
        p.package p.misclassified_dep p.misclassified_dep (scope_str p.suggest)
        (suggest_str p.suggest)

let rule =
  Rule.v ~code ~title:"Misclassified runtime dependency"
    ~category:Rule.Project_structure
    ~hint:
      "A dep used only from [(test ...)] / [(tests ...)] or a runtest-attached \
       private executable belongs in [:with-test]. A dep used only from a \
       private executable that's not attached to [runtest] (generator, \
       benchmark, dev tool) belongs in [:with-dev-setup]. Add the appropriate \
       filter: in a hand-written [<pkg>.opam], wrap the entry as [\"alcotest\" \
       {with-test}] or [\"bench\" {with-dev-setup}]; in a [dune-project] \
       [(package (depends ...))] stanza, write [(alcotest :with-test)] or \
       [(bench :with-dev-setup)]. A dep not reached by any stanza in this \
       package should be removed from this package; a sibling executable must \
       declare its own dependency. Build-tool packages dune resolves \
       separately (dune, dune-configurator, js_of_ocaml, ocaml) and [conf-*] \
       system wrappers are exempt."
    ~examples:[] ~pp (Project check)
