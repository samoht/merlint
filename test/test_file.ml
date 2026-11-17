let test_process_lines_with_location () =
  let content = "line1\nline2\nline3" in
  let results =
    Merlint.File.process_lines_with_location "test.ml" content
      (fun line_num line _loc -> if line_num = 1 then Some line else None)
  in
  Alcotest.(check int) "found one line" 1 (List.length results);
  match results with
  | [ line ] -> Alcotest.(check string) "correct line" "line2" line
  | _ -> Alcotest.fail "Expected exactly one result"

let test_empty_file () =
  let results =
    Merlint.File.process_lines_with_location "test.ml" "" (fun _ line _ ->
        if line = "" then None else Some "found")
  in
  Alcotest.(check int) "no results" 0 (List.length results)

let test_is_test () =
  let check name expected filename =
    Alcotest.(check bool) name expected (Merlint.File.is_test filename)
  in
  check "test runner" true "foo/test.ml";
  check "test module" true "foo/test_user.ml";
  check "test dir" true "foo/test/user.ml";
  check "tests dir" true "foo/tests/regression.ml";
  check "source" false "foo/lib/user.ml"

(* Dune executable/test stanza names select entry modules; other owned
   modules remain helpers. The index retains one record per grouped name. *)
let test_entrypoint_role () =
  let file name = Fpath.(v "/project/test" / name) in
  let stanza name kind : Project_index.source_stanza =
    {
      package = "fixture";
      name;
      declaration = 0;
      dir = Fpath.v "/project/test";
      files =
        List.map file
          [
            "test_program.ml";
            "test_program.mli";
            "test_other.ml";
            "test_helper.ml";
          ];
      libraries = [];
      public_names = [];
      kind;
      enabled = true;
      gated = false;
      links_all = false;
      has_foreign_stubs = false;
      link_extensions = [];
      obj_dir = file ".test_program.eobjs";
      exe_wrapped = true;
      qualified = false;
      runner = false;
    }
  in
  let stanzas =
    [ stanza "test_program" Executable; stanza "test_other" Test ]
  in
  let check label expected path =
    Alcotest.(check bool)
      label expected
      (Merlint.File.is_entrypoint stanzas path)
  in
  check "named executable implementation" true (file "test_program.ml");
  check "named executable interface" true (file "test_program.mli");
  check "grouped test entry" true (file "test_other.ml");
  (* Exempting every module of an executable would hide this helper. *)
  check "helper keeps its interface obligation" false (file "test_helper.ml");
  check "same basename in another directory" false
    (Fpath.v "/project/other/test_program.ml");
  Alcotest.(check bool)
    "a library is not an executable entry" false
    (Merlint.File.is_entrypoint
       [ stanza "test_program" Library ]
       (file "test_program.ml"))

let tests =
  [
    ("process_lines_with_location", `Quick, test_process_lines_with_location);
    ("empty_file", `Quick, test_empty_file);
    ("is_test", `Quick, test_is_test);
    ("entrypoint_role", `Quick, test_entrypoint_role);
  ]

let suite = ("file", tests)
