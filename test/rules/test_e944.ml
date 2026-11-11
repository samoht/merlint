module M = Merlint

(* A private helper links the optional sub-library; its real consumer decides
   which opam dependency condition must make that sub-library available. *)
let findings ~runtime ~shared ~gate =
  Eio_main.run @@ fun env ->
  let fs = Eio.Stdenv.fs env in
  let root = Fpath.v (Filename.temp_dir "merlint-e944-" "") in
  let path file = Eio.Path.(fs / Fpath.to_string file) in
  let write file contents =
    Eio.Path.mkdirs ~exists_ok:true ~perm:0o755 (path (Fpath.parent file));
    Eio.Path.save ~create:(`Or_truncate 0o644) (path file) contents
  in
  Fun.protect ~finally:(fun () -> Eio.Path.rmtree (path root)) @@ fun () ->
  write Fpath.(root / "dune-project") "(lang dune 3.21)\n(package (name app))\n";
  write
    Fpath.(root / "app.opam")
    (Fmt.str "opam-version: \"2.0\"\ndepends: [ \"logs\" %s ]\n" gate);
  write
    Fpath.(root / "support" / "dune")
    "(library (name helper) (libraries logs.threaded))\n";
  write Fpath.(root / "support" / "helper.ml") "let answer = 42\n";
  if (not runtime) || shared then (
    write
      Fpath.(root / "checks" / "dune")
      "(test (name runner) (libraries helper))\n";
    write Fpath.(root / "checks" / "runner.ml") "let () = ()\n");
  if runtime then (
    write
      Fpath.(root / "lib" / "dune")
      "(library (name app) (public_name app) (libraries helper))\n";
    write Fpath.(root / "lib" / "app.ml") "let answer = 42\n");
  let index = Project_index.build ~installed:Skip ~fs ~monorepo:root () in
  let context =
    M.Context.project ~config:M.Config.default
      ~project_root:(Project_index.Path.v (Fpath.to_string root))
      ~analyze_set:[]
      ~index:(lazy index)
      ()
  in
  M.Rule.Run.project M.E944.rule context

let test_private_optional_dependency_context () =
  let count ~runtime ~shared gate =
    List.length (findings ~runtime ~shared ~gate)
  in
  Alcotest.(check int)
    "test-only helper accepts its with-test gate" 0
    (count ~runtime:false ~shared:false "\"base-threads\" {with-test}");
  Alcotest.(check int)
    "a missing test gate is still refused" 1
    (count ~runtime:false ~shared:false "");
  Alcotest.(check int)
    "runtime cannot borrow a with-test dependency" 1
    (count ~runtime:true ~shared:false "\"base-threads\" {with-test}");
  Alcotest.(check int)
    "shared runtime/test helper still needs runtime gate" 1
    (count ~runtime:true ~shared:true "\"base-threads\" {with-test}");
  Alcotest.(check int)
    "an unconditional gate covers both consumers" 0
    (count ~runtime:true ~shared:true "\"base-threads\"")

let suite =
  let name, cases = Test_helpers.fixture_suite M.E944.rule in
  ( name,
    cases
    @ [
        Alcotest.test_case "private helpers inherit dependency context" `Quick
          test_private_optional_dependency_context;
      ] )
