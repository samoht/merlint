open Merlint

let rec rm_rf path =
  match Unix.lstat path with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
      Sys.readdir path |> Array.iter (fun n -> rm_rf (Filename.concat path n));
      Unix.rmdir path
  | _ -> Sys.remove path

let with_temp_dir f =
  let dir = Filename.temp_file "merlint-e605" "" in
  Sys.remove dir;
  Unix.mkdir dir 0o755;
  Fun.protect ~finally:(fun () -> rm_rf dir) (fun () -> f dir)

let mkdir_p path =
  let rec loop path =
    if Sys.file_exists path then ()
    else begin
      loop (Filename.dirname path);
      Unix.mkdir path 0o755
    end
  in
  loop path

let write path contents =
  mkdir_p (Filename.dirname path);
  let oc = open_out path in
  Fun.protect
    ~finally:(fun () -> close_out oc)
    (fun () -> output_string oc contents)

let run_e605 root =
  match Filter.parse "E605" with
  | Error msg -> Alcotest.failf "Failed to create filter: %s" msg
  | Ok filter ->
      let result =
        Eio_main.run @@ fun env ->
        let fs = Eio.Stdenv.fs env in
        let index () =
          Project_index.build ~installed:Project_index.Skip ~fs
            ~monorepo:(Fpath.v root) ()
        in
        Engine.run ~fs
          ~load_file:(fun f -> In_channel.with_open_text f In_channel.input_all)
          ~filter ~index root
      in
      result.Engine.issues |> List.map Rule.Run.message
      |> List.sort String.compare

(* A [(select target from (cond -> branch.ml) ...)] branch compiles under
   [target]'s name and never its own: [pick.unix.ml] is one possible body of
   [Pick], and [pick.unix] is no module name at all -- a dot cannot appear in
   one. So the untested unit here is [pick], named once however many branches
   the select carries, and the test it wants is [test/test_pick.ml].

   Reading the name off the branch's own basename instead asks for
   [test_pick.unix.ml] and [test_pick.plain.ml], two files no build could
   compile as tests of anything, and reports one gap twice. That is what this
   test refuses. *)
let test_select_branch_named_by_its_target () =
  with_temp_dir (fun root ->
      write
        (Filename.concat root "dune-project")
        "(lang dune 3.21)\n(generate_opam_files true)\n(package (name sel))\n";
      write (Filename.concat root "sel.opam") "opam-version: \"2.0\"\n";
      write
        (Filename.concat root "lib/dune")
        "(library\n\
        \ (name sel)\n\
        \ (public_name sel)\n\
        \ (libraries\n\
        \  (select pick.ml from (unix -> pick.unix.ml) (-> pick.plain.ml))))\n";
      write (Filename.concat root "lib/sel.ml") "let x = 1\n";
      write (Filename.concat root "lib/pick.unix.ml") "let which = 1\n";
      write (Filename.concat root "lib/pick.plain.ml") "let which = 0\n";
      write
        (Filename.concat root "test/dune")
        "(test (name test_sel) (libraries sel))\n";
      write (Filename.concat root "test/test_sel.ml") "let () = ()\n";
      Alcotest.(check (list string))
        "the select's branches are one untested module, named by the target"
        [
          Fmt.str
            "Module 'pick' has no tests yet — write thoughtful, adversarial \
             tests against it. Expected file: %s/test/test_pick.ml"
            root;
        ]
        (run_e605 root))

(* E605's coverage contract is a compiled test module, as exposed by
   Project_index.test_module_names, rather than source_presence: the latter's
   Indexed and Unindexed constructors establish only that a source exists.
   A test in checks/ also verifies ownership independently of the conventional
   test/test_widget.ml path. *)
let with_coverage_fixture ~test_dir ~test_dune f =
  with_temp_dir (fun root ->
      write
        (Filename.concat root "dune-project")
        "(lang dune 3.21)\n(package (name coverage))\n";
      write (Filename.concat root "coverage.opam") "opam-version: \"2.0\"\n";
      write
        (Filename.concat root "lib/dune")
        "(library (name coverage) (public_name coverage))\n";
      write (Filename.concat root "lib/widget.ml") "let answer = 42\n";
      write
        (Filename.concat root (test_dir ^ "/test_widget.ml"))
        "let () = assert (Coverage.Widget.answer = 42)\n";
      Option.iter (write (Filename.concat root (test_dir ^ "/dune"))) test_dune;
      f root)

let test_duneless_source_is_not_coverage () =
  with_coverage_fixture ~test_dir:"test" ~test_dune:None (fun root ->
      Alcotest.(check (list string))
        "an existing test source without a stanza leaves widget untested"
        [
          Fmt.str
            "Module 'widget' has no tests yet — write thoughtful, adversarial \
             tests against it. Expected file: %s/test/test_widget.ml"
            root;
        ]
        (run_e605 root))

let test_test_owned_source_is_coverage () =
  with_coverage_fixture ~test_dir:"checks"
    ~test_dune:(Some "(test (name test_widget) (libraries coverage))\n")
    (fun root ->
      Alcotest.(check (list string))
        "a test-owned module leaves zero E605 findings" [] (run_e605 root))

let test_tests_owned_source_is_coverage () =
  with_coverage_fixture ~test_dir:"checks"
    ~test_dune:(Some "(tests (names test_widget) (libraries coverage))\n")
    (fun root ->
      Alcotest.(check (list string))
        "a tests-owned module leaves zero E605 findings" [] (run_e605 root))

(* tw's DOM layout: the library [tw.dom] lives in lib/dom, and its test is no
   [(test ...)] stanza but a [(modes js)] executable in test/dom that a
   [runtest] rule of its own dune file runs under node. That runner is the
   library's test, so [test/dom/test_tw_dom.ml] covers [tw_dom]; with no rule
   running it, nothing does. *)
let with_dom_fixture ~rule f =
  with_temp_dir (fun root ->
      write
        (Filename.concat root "dune-project")
        "(lang dune 3.21)\n(package (name tw))\n";
      write (Filename.concat root "tw.opam") "opam-version: \"2.0\"\n";
      write
        (Filename.concat root "lib/dom/dune")
        "(library (name tw_dom) (public_name tw.dom))\n";
      write (Filename.concat root "lib/dom/tw_dom.ml") "let answer = 42\n";
      write
        (Filename.concat root "test/dom/dune")
        ("(executable (name test) (modes js) (libraries tw_dom))\n" ^ rule);
      write
        (Filename.concat root "test/dom/test.ml")
        "let () = Test_tw_dom.run ()\n";
      write
        (Filename.concat root "test/dom/test_tw_dom.ml")
        "let run () = assert (Tw_dom.answer = 42)\n";
      f root)

let test_js_runner_is_coverage () =
  with_dom_fixture
    ~rule:
      {|
(rule
 (alias runtest)
 (action
  (run node -e "require('./%{dep:test.bc.js}')")))
|}
    (fun root ->
      Alcotest.(check (list string))
        "a js runner node runs covers tw_dom" [] (run_e605 root))

let test_unrun_js_runner_is_not_coverage () =
  with_dom_fixture ~rule:"" (fun root ->
      Alcotest.(check (list string))
        "a js executable nothing runs leaves tw_dom untested"
        [
          Fmt.str
            "Module 'tw_dom' has no tests yet — write thoughtful, adversarial \
             tests against it. Expected file: %s/test/dom/test_tw_dom.ml"
            root;
        ]
        (run_e605 root))

let suite =
  let name, cases = Test_helpers.fixture_suite Merlint.E605.rule in
  ( name,
    cases
    @ [
        Alcotest.test_case "a select branch is named by its target" `Quick
          test_select_branch_named_by_its_target;
        Alcotest.test_case "a dune-less test source is not coverage" `Quick
          test_duneless_source_is_not_coverage;
        Alcotest.test_case "a test-owned source is coverage" `Quick
          test_test_owned_source_is_coverage;
        Alcotest.test_case "a tests-owned source is coverage" `Quick
          test_tests_owned_source_is_coverage;
        Alcotest.test_case "a js runner node runs is coverage" `Quick
          test_js_runner_is_coverage;
        Alcotest.test_case "an unrun js runner is not coverage" `Quick
          test_unrun_js_runner_is_not_coverage;
      ] )
