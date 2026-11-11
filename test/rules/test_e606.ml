module M = Merlint

(* Dune's re_export contract exposes the named library to consumers, including
   public aliases; an ordinary libraries entry does not. Cyclic invalid project
   input must remain a finite structural query rather than recurse forever. *)
let findings ~exported ~cycle ~foreign =
  Eio_main.run @@ fun env ->
  let fs = Eio.Stdenv.fs env in
  let temporary = Filename.temp_file "merlint-e606-" "" in
  Unix.unlink temporary;
  Unix.mkdir temporary 0o755;
  let root = Fpath.v temporary in
  let path file = Eio.Path.(fs / Fpath.to_string file) in
  let write file contents =
    Eio.Path.mkdirs ~exists_ok:true ~perm:0o755 (path (Fpath.parent file));
    Eio.Path.save ~create:(`Exclusive 0o644) (path file) contents
  in
  Fun.protect ~finally:(fun () -> Eio.Path.rmtree (path root)) @@ fun () ->
  write Fpath.(root / "dune-project") "(lang dune 3.21)\n(package (name app))\n";
  write
    Fpath.(root / "app.opam")
    "opam-version: \"2.0\"\ndepends: [\"other\"]\n";
  write
    Fpath.(root / "lib" / "dune")
    "(library (name parser_lib) (public_name app.parser) (modules parser))\n";
  write Fpath.(root / "lib" / "parser.ml") "let parse value = value\n";
  if foreign then (
    write
      Fpath.(root / "other" / "dune-project")
      "(lang dune 3.21)\n(package (name other))\n";
    write Fpath.(root / "other" / "other.opam") "opam-version: \"2.0\"\n";
    write
      Fpath.(root / "other" / "dune")
      "(library (name parser_lib) (public_name other.parser) (modules parser))\n";
    write Fpath.(root / "other" / "parser.ml") "let parse value = value\n");
  let provider = if foreign then "other.parser" else "app.parser" in
  let edge = if exported then "(re_export " ^ provider ^ ")" else provider in
  let edges = if cycle then edge ^ " (re_export app.two)" else edge in
  write
    Fpath.(root / "one" / "dune")
    (Fmt.str
       "(library (name one) (public_name app.one) (modules) (libraries %s))\n"
       edges);
  write
    Fpath.(root / "two" / "dune")
    "(library (name two) (public_name app.two) (modules)\n\
     (libraries (re_export app.one)))\n";
  let test_file = Fpath.(root / "test" / "test_parser.ml") in
  write
    Fpath.(root / "test" / "dune")
    "(test (name test_parser) (libraries app.two))\n";
  write test_file "let () = ()\n";
  let index = Project_index.build ~installed:Skip ~fs ~monorepo:root () in
  let context =
    M.Context.project ~config:M.Config.default
      ~project_root:(Project_index.Path.v (Fpath.to_string root))
      ~analyze_set:[ Project_index.Path.v (Fpath.to_string test_file) ]
      ~index:(lazy index)
      ()
  in
  M.Rule.Run.project M.E606.rule context |> List.map M.Rule.Run.message

let test_reexport_cycle () =
  Alcotest.(check (list string))
    "public aliases through cyclic carrier expose the tested library" []
    (findings ~exported:true ~cycle:true ~foreign:false)

let test_ordinary_dependency () =
  Alcotest.(check (list string))
    "ordinary dependency does not expose the tested library"
    [
      "Test file 'test_parser.ml' tests library 'parser_lib' which is not \
       explicitly declared in the test's dune file";
    ]
    (findings ~exported:false ~cycle:false ~foreign:false)

let test_foreign_name_collision () =
  Alcotest.(check (list string))
    "foreign library with the same local name does not credit this package"
    [
      "Test file 'test_parser.ml' tests library 'parser_lib' which is not \
       explicitly declared in the test's dune file";
    ]
    (findings ~exported:true ~cycle:false ~foreign:true)

let suite =
  let name, cases = Test_helpers.fixture_suite M.E606.rule in
  ( name,
    cases
    @ [
        Alcotest.test_case "re-export aliases and cycle" `Quick
          test_reexport_cycle;
        Alcotest.test_case "ordinary dependency remains uncovered" `Quick
          test_ordinary_dependency;
        Alcotest.test_case "foreign local-name collision" `Quick
          test_foreign_name_collision;
      ] )
