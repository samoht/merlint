let findings fixture =
  Eio_main.run @@ fun env ->
  let root =
    Fpath.(
      v (Sys.getcwd ())
      // v (Test_helpers.fixture_dir Merlint.E620.rule)
      / fixture)
  in
  let index =
    Project_index.build ~installed:Skip ~fs:(Eio.Stdenv.fs env) ~monorepo:root
      ()
  in
  let ctx =
    Merlint.Context.project ~config:Merlint.Config.default
      ~project_root:(Project_index.Path.v (Fpath.to_string root))
      ~analyze_set:[]
      ~index:(lazy index)
      ()
  in
  Merlint.Rule.Run.project Merlint.E620.rule ctx
  |> List.map Merlint.Rule.Run.message
  |> List.sort String.compare

let test_disjoint_and_grouped () =
  Alcotest.(check (list string))
    "independent process tests and one grouped declaration have no conflicts" []
    (findings "good")

let test_overlapping () =
  Alcotest.(check (list string))
    "two declarations cannot each claim Shared"
    [
      "Test declarations 'test' and 'test_extra' claim the same modules: shared";
    ]
    (findings "bad")

let test_default_ownership () =
  Alcotest.(check (list string))
    "default modules are shared by two declarations"
    [ "Test declarations 'one' and 'two' claim the same modules: one, two" ]
    (findings "default")

let test_duplicate_groups () =
  Alcotest.(check (list string))
    "identical syntax does not merge declarations"
    [
      "Test declarations 'left + right' and 'left + right' declare the same \
       targets: left, right";
    ]
    (findings "duplicate_group")

let test_duplicate_targets () =
  Alcotest.(check (list string))
    "disjoint modules cannot own the same executable"
    [ "Test declarations 'one' and 'one' declare the same targets: one" ]
    (findings "duplicate_target")

let test_disabled () =
  Alcotest.(check (list string))
    "a disabled declaration does not claim active modules" []
    (findings "disabled")

let test_package_filtering () =
  Alcotest.(check (list string))
    "package filtering preserves original identities"
    [ "Test declarations 'one' and 'two' claim the same modules: helper" ]
    (findings "multipackage")

let test_duplicate_include () =
  Alcotest.(check (list string))
    "each include occurrence is a separate declaration"
    [
      "Test declarations 'left + right' and 'left + right' declare the same \
       targets: left, right";
    ]
    (findings "duplicate_include")

let test_duplicate_within_group () =
  Alcotest.(check (list string))
    "grouping does not permit duplicate targets"
    [ "Test declaration 'one + one' repeats targets: one" ]
    (findings "duplicate_within_group")

let suite =
  let name, tests = Test_helpers.fixture_suite Merlint.E620.rule in
  ( name,
    tests
    @ [
        Alcotest.test_case "declarations before package filtering" `Quick
          test_package_filtering;
        Alcotest.test_case "duplicate include occurrences" `Quick
          test_duplicate_include;
        Alcotest.test_case "disjoint and grouped declarations" `Quick
          test_disjoint_and_grouped;
        Alcotest.test_case "overlapping declarations" `Quick test_overlapping;
        Alcotest.test_case "default module ownership" `Quick
          test_default_ownership;
        Alcotest.test_case "identical duplicate groups" `Quick
          test_duplicate_groups;
        Alcotest.test_case "duplicate executable target" `Quick
          test_duplicate_targets;
        Alcotest.test_case "statically disabled declaration" `Quick
          test_disabled;
        Alcotest.test_case "duplicate target within one group" `Quick
          test_duplicate_within_group;
      ] )
