(* A library [app] linking [app.dep], whose one unit [app.ml] the project's
   imports reader answers for. No artefact exists on disk, so only a rule that
   reads through that reader can judge the stanza. *)
let with_project f =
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
      Eio_main.run @@ fun env ->
      let index =
        Project_index.build ~installed:Skip ~fs:(Eio.Stdenv.fs env)
          ~monorepo:(Fpath.v dir) ()
      in
      f dir index)

(* The imports E956 judges a stanza by are the ones the project's reader gives,
   the reader the engine shares with the typedtree reads, so a run unmarshals
   each [.cmt] file once rather than once per reader. *)
let test_reads_through_project () =
  with_project @@ fun dir index ->
  let asked = ref [] in
  let imports file =
    asked := Filename.basename (Merlint.Context.string_of_path file) :: !asked;
    Ok []
  in
  let ctx =
    Merlint.Context.project ~config:Merlint.Config.default
      ~project_root:(Merlint.Context.path dir)
      ~analyze_set:[ Merlint.Context.path (Filename.concat dir "lib/app.ml") ]
      ~index:(lazy index)
      ~imports ()
  in
  let findings = Merlint.Rule.Run.project Merlint.E956.rule ctx in
  Alcotest.(check (list string)) "units asked of the reader" [ "app.ml" ] !asked;
  Alcotest.(check int) "dead entries" 1 (List.length findings)

let suite =
  let name, cases = Test_helpers.fixture_suite Merlint.E956.rule in
  ( name,
    cases
    @ [
        Alcotest.test_case "reads imports through the project" `Quick
          test_reads_through_project;
      ] )
