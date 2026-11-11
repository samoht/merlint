(* A library [app] linking [app.dep], whose object directory the project's
   imports reader answers for. No artefact exists on disk, so only a rule that
   reads through that reader can judge the stanza. *)
let with_project ?(files = []) f =
  let dir = Filename.temp_dir "e956-imports" "" in
  let write name contents =
    let path = Filename.concat dir name in
    if not (Sys.file_exists (Filename.dirname path)) then
      Unix.mkdir (Filename.dirname path) 0o755;
    Out_channel.with_open_text path (fun oc -> output_string oc contents)
  in
  Fun.protect
    ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote dir)))
    (fun () ->
      write "dune-project" "(lang dune 3.21)\n(package (name app))\n";
      write "app.opam" "opam-version: \"2.0\"\n";
      write "dep/dune" "(library (name dep) (public_name app.dep))\n";
      write "dep/dep.ml" "let answer = 42\n";
      write "lib/dune"
        "(library (name app) (public_name app) (libraries app.dep))\n";
      write "lib/app.ml" "let answer = 1\n";
      List.iter (fun (name, contents) -> write name contents) files;
      Eio_main.run @@ fun env ->
      let index =
        Project_index.build ~installed:Skip ~fs:(Eio.Stdenv.fs env)
          ~monorepo:(Fpath.v dir) ()
      in
      f dir index)

(* The imports E956 judges a stanza by are the ones the project's reader gives
   for the stanza's object directory, the reader the engine shares with the
   typedtree reads, so a run unmarshals each [.cmt] file once rather than once
   per reader. The directory is asked, not the stanza's source files: a module
   Dune copies or generates into it is no source file of the stanza. *)
let test_reads_through_project () =
  with_project @@ fun dir index ->
  let asked = ref [] in
  let object_imports ~sources obj_dir =
    let rel p =
      Project_index.Path.relative_to ~root:(Project_index.Path.v dir) p
    in
    asked := (rel obj_dir, List.map rel sources) :: !asked;
    Ok []
  in
  let ctx =
    Merlint.Context.project ~config:Merlint.Config.default
      ~project_root:(Project_index.Path.v dir)
      ~analyze_set:[ Project_index.Path.v (Filename.concat dir "lib/app.ml") ]
      ~index:(lazy index)
      ~object_imports ()
  in
  let findings = Merlint.Rule.Run.project Merlint.E956.rule ctx in
  Alcotest.(check (list (pair string (list string))))
    "object directories asked of the reader"
    [ ("lib/.app.objs", [ "lib/app.ml" ]) ]
    !asked;
  Alcotest.(check int) "dead entries" 1 (List.length findings)

let closure_findings dir index units =
  let source = Fpath.(v dir / "lib" / "app.ml") in
  let ctx =
    Merlint.Context.project ~config:Merlint.Config.default
      ~project_root:(Project_index.Path.v dir)
      ~analyze_set:[ Project_index.Path.v (Fpath.to_string source) ]
      ~index:(lazy index)
      ~object_imports:(fun ~sources:_ _ -> Ok units)
      ()
  in
  Merlint.Rule.Run.project Merlint.E956.rule ctx

let test_reexport_cycle () =
  let files =
    [
      ( "dep/dune",
        "(library (name dep) (public_name app.dep) (libraries (re_export \
         app.bridge)))\n" );
      ( "bridge/dune",
        "(library (name bridge) (public_name app.bridge) (libraries (re_export \
         app.dep)))\n" );
      ("bridge/bridge.ml", "let answer = 42\n");
    ]
  in
  with_project ~files @@ fun dir index ->
  Alcotest.(check int)
    "transitive unit remains a real use through a cycle" 0
    (List.length (closure_findings dir index [ "Bridge" ]));
  Alcotest.(check int)
    "unused re-export cycle remains dead and terminates" 1
    (List.length (closure_findings dir index []))

let test_plain_dependency_is_not_reexported () =
  let files =
    [
      ( "dep/dune",
        "(library (name dep) (public_name app.dep) (libraries app.bridge))\n" );
      ("bridge/dune", "(library (name bridge) (public_name app.bridge))\n");
      ("bridge/bridge.ml", "let answer = 42\n");
    ]
  in
  with_project ~files @@ fun dir index ->
  Alcotest.(check int)
    "ordinary dependency import does not credit its consumer" 1
    (List.length (closure_findings dir index [ "Bridge" ]))

(* Equal source sets do not make two declarations one. In particular their
   link flags remain independent, whereas grouped targets share one set. *)
let test_target_declarations stanzas expected () =
  let files =
    [
      ("test/dune", stanzas);
      ("test/one.ml", "let () = ()\n");
      ("test/two.ml", "let () = ()\n");
    ]
  in
  with_project ~files @@ fun dir index ->
  let ctx =
    Merlint.Context.project ~config:Merlint.Config.default
      ~project_root:(Project_index.Path.v dir)
      ~analyze_set:
        (List.map
           (fun name ->
             Project_index.Path.v Fpath.(v dir / "test" / name |> to_string))
           [ "one.ml"; "two.ml" ])
      ~index:(lazy index)
      ~object_imports:(fun ~sources:_ _ -> Ok [])
      ()
  in
  let messages =
    Merlint.Rule.Run.project Merlint.E956.rule ctx
    |> List.map Merlint.Rule.Run.message
    |> List.sort String.compare
  in
  let expected =
    List.map
      (fun name ->
        Fmt.str
          "app.dep is linked by stanza %s but never imported: no compilation \
           unit of app.dep appears in the stanza's .cmt imports. Remove it \
           from (libraries ...)."
          name)
      expected
  in
  Alcotest.(check (list string))
    "each declaration retains its own links and flags" expected messages

let suite =
  let name, cases = Test_helpers.fixture_suite Merlint.E956.rule in
  ( name,
    cases
    @ [
        Alcotest.test_case "distinct declarations retain link flags" `Quick
          (test_target_declarations
             "(test (name one) (modules one two) (libraries app.dep) \
              (link_flags -linkall))\n\
              (test (name two) (modules one two) (libraries app.dep))\n"
             [ "two" ]);
        Alcotest.test_case "distinct reverse flags" `Quick
          (test_target_declarations
             "(test (name one) (modules one two) (libraries app.dep))\n\
              (test (name two) (modules one two) (libraries app.dep) \
              (link_flags -linkall))\n"
             [ "one" ]);
        Alcotest.test_case "grouped targets are judged once" `Quick
          (test_target_declarations
             "(tests (names one two) (modules one two) (libraries app.dep))\n"
             [ "one" ]);
        Alcotest.test_case "grouped linkall stays shared" `Quick
          (test_target_declarations
             "(tests (names one two) (modules one two) (libraries app.dep) \
              (link_flags -linkall))\n"
             []);
        Alcotest.test_case "reads imports through the project" `Quick
          test_reads_through_project;
        Alcotest.test_case "re-export closure and cycle" `Quick
          test_reexport_cycle;
        Alcotest.test_case "ordinary edges do not re-export units" `Quick
          test_plain_dependency_is_not_reexported;
      ] )
