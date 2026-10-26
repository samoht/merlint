module M = Merlint

(* A test whose library module no library file names sends E610 to the
   reference scan, which reads the module names of every library source. It
   needs their names alone, so it holds one typed tree at a time: the tree of
   a source it read is gone when it reads the next. *)
let test_scan_holds_one_tree () =
  Eio_main.run @@ fun env ->
  let fs = Eio.Stdenv.fs env in
  let temporary = Filename.temp_file "merlint-e610-" "" in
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
  write Fpath.(root / "app.opam") "opam-version: \"2.0\"\n";
  let modules = [ "a"; "b"; "c"; "d"; "e" ] in
  write
    Fpath.(root / "lib" / "dune")
    (Fmt.str "(library (name app) (public_name app) (modules %s))\n"
       (String.concat " " modules));
  List.iter
    (fun m -> write Fpath.(root / "lib" / (m ^ ".ml")) "let x = 1\n")
    modules;
  let test_file = Fpath.(root / "test" / "test_missing.ml") in
  write
    Fpath.(root / "test" / "dune")
    "(test (name test_missing) (libraries app))\n";
  write test_file "let () = ()\n";
  let index = Project_index.build ~installed:Skip ~fs ~monorepo:root () in
  let views = ref [] in
  let reads = ref 0 and held = ref 0 in
  let tree =
    `Implementation
      {
        Ocaml_typing.Typedtree.str_items = [];
        str_type = [];
        str_final_env = Ocaml_typing.Env.empty;
      }
  in
  (* The views other than the one loading, whose lock its load holds. *)
  let holding self =
    List.length
      (List.filter (fun v -> v != self && M.File_view.holds_tree v) !views)
  in
  let file_view filename =
    let self = ref None in
    let view =
      M.File_view.v
        ~filename:(M.Context.string_of_path filename)
        ~content:(lazy "")
        ~typedtree:(fun () ->
          incr reads;
          held := max !held (holding (Option.get !self));
          Ok (Some (tree, Merlin.Recorded)))
        ()
    in
    self := Some view;
    views := view :: !views;
    view
  in
  let ctx =
    M.Context.project ~config:M.Config.default
      ~project_root:(M.Context.path (Fpath.to_string root))
      ~analyze_set:[ M.Context.path (Fpath.to_string test_file) ]
      ~index:(lazy index)
      ~file_view ()
  in
  let findings =
    M.Context.job ctx (fun () -> M.Rule.Run.project M.E610.rule ctx)
  in
  Alcotest.(check int) "the scan reads every library source" 5 !reads;
  Alcotest.(check int) "with no other tree held as it reads one" 0 !held;
  Alcotest.(check (list string))
    "and finds the library module missing"
    [
      "Test file exists but corresponding library module 'missing.ml' not found";
    ]
    (List.map M.Rule.Run.message findings)

let suite =
  let name, cases = Test_helpers.fixture_suite M.E610.rule in
  ( name,
    cases
    @ [
        Alcotest.test_case "the reference scan holds one tree" `Quick
          test_scan_holds_one_tree;
      ] )
