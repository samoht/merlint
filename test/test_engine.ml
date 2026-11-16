open Merlint

let test_run_empty_filter () =
  (* Test running with all rules disabled using "none" keyword *)
  match Filter.parse "none" with
  | Error msg -> Alcotest.failf "Failed to create filter: %s" msg
  | Ok filter ->
      Eio_main.run @@ fun env ->
      let fs = Eio.Stdenv.fs env in
      let index () = Project_index.build ~fs ~monorepo:(Fpath.v ".") () in
      let result =
        Engine.run ~fs
          ~load_file:(fun f -> In_channel.with_open_text f In_channel.input_all)
          ~filter ~index "."
      in
      Alcotest.(check int)
        "no results with all rules disabled" 0
        (List.length result.Engine.issues)

let rec rm_rf path =
  match Unix.lstat path with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
      Sys.readdir path |> Array.iter (fun n -> rm_rf (Filename.concat path n));
      Unix.rmdir path
  | _ -> Sys.remove path

let with_temp_dir f =
  let dir = Filename.temp_file "merlint-engine" "" in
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

let read_file f = In_channel.with_open_text f In_channel.input_all

(* One run over [root]. [spec] defaults to every rule disabled, which is what
   the file-accounting cases want: no rule reading an artefact means nothing
   lands in [unchecked_files] for the unrelated reason that this fixture was
   never built. [load_file] is what the rules read a source through. *)
(* The reader of [root]'s compiler, as the command line starts it for a run
   that enables a rule over a unit's facts. *)
let with_reader env ~filter root k =
  let reads_facts rule =
    Filter.is_enabled_by_code filter (Rule.code rule) && Rule.reads_facts rule
  in
  if not (List.exists reads_facts Data.all_rules) then k None
  else
    Eio.Switch.run @@ fun sw ->
    match
      Reader.of_build ~sw ~fs:(Eio.Stdenv.fs env)
        (Eio.Stdenv.process_mgr env)
        ~root:(Fpath.v root)
        ~cache:(Reader.cache_dir Sys.getenv_opt)
    with
    | Error e -> Alcotest.failf "the reader: %a" Reader.pp_error e
    | Ok reader ->
        Fun.protect ~finally:(fun () -> Reader.stop reader) @@ fun () ->
        k (Some reader)

let run_on ?(spec = "none") ?(load_file = read_file) ?analyze_set ?watch root =
  match Filter.parse spec with
  | Error msg -> Alcotest.failf "Failed to create filter: %s" msg
  | Ok filter ->
      Eio_main.run @@ fun env ->
      let fs = Eio.Stdenv.fs env in
      let index () =
        Project_index.build ~installed:Project_index.Skip ~fs
          ~monorepo:(Fpath.v root) ()
      in
      with_reader env ~filter root @@ fun reader ->
      Engine.run ~fs ~load_file ~filter ?analyze_set ?watch ?reader ~index root

(* A two-package source root whose [fuzz/] holds a private executable: the shape
   every fuzz and bench directory in a multi-package repository has. Dune
   compiles all three modules, so all three are the engine's to analyse. *)
let fuzz_shape_project root =
  write
    (Filename.concat root "dune-project")
    "(lang dune 3.21)\n\
     (generate_opam_files true)\n\
     (package (name alpha))\n\
     (package (name alpha-eio))\n";
  write (Filename.concat root "alpha.opam") "opam-version: \"2.0\"\n";
  write (Filename.concat root "alpha-eio.opam") "opam-version: \"2.0\"\n";
  write
    (Filename.concat root "lib/dune")
    "(library (name alpha) (public_name alpha))\n";
  write (Filename.concat root "lib/alpha.ml") "let x = 1\n";
  write
    (Filename.concat root "fuzz/dune")
    "(executable\n\
    \ (name fuzz)\n\
    \ (libraries alpha))\n\n\
     (rule\n\
    \ (alias runtest)\n\
    \ (package alpha)\n\
    \ (deps fuzz.exe)\n\
    \ (action\n\
    \  (run %{exe:fuzz.exe})))\n";
  write (Filename.concat root "fuzz/fuzz.ml") "let () = ()\n";
  write (Filename.concat root "fuzz/fuzz_alpha.ml") "let y = 2\n";
  write (Filename.concat root "fuzz/fuzz_alpha.mli") "val y : int\n"

(* A file the engine never analyses is a file the run says nothing about, and a
   verdict that reports "all checks passed" over sources it never opened is
   wrong however few they are. The engine must iterate every source dune
   compiles -- here the private executable's three modules alongside the
   library's one. *)
let test_analyses_package_less_private_executable () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      let result = run_on root in
      Alcotest.(check int)
        "library module and all three private-executable modules" 4
        result.Engine.files_analyzed)

(* Every [.ml] / [.mli] under the scanned path is either analysed or named as
   unclaimed. A file in neither half is one the run says nothing about while
   reporting its verdict as the verdict of the directory, which is the failure
   the accounting exists to make impossible: whatever the cause -- a stanza shape
   discovery cannot attribute, a [(modules ...)] spec excluding a sibling, a
   directory holding no dune file at all -- the numbers stop adding up and say
   so. Here two files are claimed by nothing: [snippets/] has no dune file, and
   [lib/shared.ml] is outside the library's [(modules ...)] spec. *)
let test_accounts_for_every_source_file () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      write (Filename.concat root "snippets/example.ml") "let z = 3\n";
      write (Filename.concat root "lib/shared.ml") "let s = 4\n";
      write
        (Filename.concat root "lib/dune")
        "(library (name alpha) (public_name alpha) (modules alpha))\n";
      let result = run_on root in
      let on_disk = 6 in
      Alcotest.(check int)
        "analysed plus unclaimed accounts for every source file" on_disk
        (result.Engine.files_analyzed
        + List.length result.Engine.unclaimed_files);
      Alcotest.(check (list string))
        "and the unclaimed half names them"
        [ "lib/shared.ml"; "snippets/example.ml" ]
        (result.Engine.unclaimed_files
        |> List.filter_map (fun f ->
            Fpath.rem_prefix (Fpath.v root) (Fpath.v f))
        |> List.map Fpath.to_string |> List.sort String.compare))

(* A check that raises returns the empty list, which is exactly what a check that
   ran and found nothing returns, so the two are told apart by the failure set or
   not at all. The same fixture is run twice with the same rules, and what raises
   the second time is a source the process may not open -- a condition merlint
   does not create and cannot pre-empt, so this stays a test of the accounting
   rather than of whichever traversal happens to overflow today. *)
let test_records_a_check_that_raised () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      let source = Filename.concat root "lib/alpha.ml" in
      (* One file, so [rules_applied] -- a union of codes over the whole run --
         answers for that file rather than for whatever its siblings still
         managed. *)
      let run () = run_on ~spec:"all" ~analyze_set:[ Fpath.v source ] root in
      let clean = run () in
      Alcotest.(check int)
        "a run that read every source it was given has nothing to report" 0
        (List.length clean.Engine.failed);
      Unix.chmod source 0o000;
      let result =
        Fun.protect ~finally:(fun () -> Unix.chmod source 0o644) run
      in
      Alcotest.(check bool)
        "a run that could not open one reports it" true
        (result.Engine.failed <> []);
      Alcotest.(check bool)
        "every failure names the exception and the file it was reading" true
        (List.for_all
           (fun (f : Engine.failure) -> f.error <> "" && f.file <> None)
           result.Engine.failed);
      Alcotest.(check bool)
        "and a check that raised is not counted as applied" true
        (result.Engine.rules_applied < clean.Engine.rules_applied))

(* A file named on the command line that no dune stanza claims. The run has one
   file to look at and no stanza to place it in, so no rule that needs one ran
   on it and the verdict answers for nothing. Naming the file is what the caller
   asked about, which is the whole difference from a directory's orphans. *)
let test_names_an_unclaimed_file_given_explicitly () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      write (Filename.concat root "lib/shared.ml") "let s = 4\n";
      write
        (Filename.concat root "lib/dune")
        "(library (name alpha) (public_name alpha) (modules alpha))\n";
      let relative result =
        result.Engine.unclaimed_files
        |> List.filter_map (fun f ->
            Fpath.rem_prefix (Fpath.v root) (Fpath.v f))
        |> List.map Fpath.to_string |> List.sort String.compare
      in
      let orphan = Fpath.v (Filename.concat root "lib/shared.ml") in
      Alcotest.(check (list string))
        "the file the caller named, and only it" [ "lib/shared.ml" ]
        (relative (run_on ~analyze_set:[ orphan ] root));
      let claimed = Fpath.v (Filename.concat root "lib/alpha.ml") in
      Alcotest.(check (list string))
        "a named file a stanza does claim leaves the set empty" []
        (relative (run_on ~analyze_set:[ claimed ] root)))

(* A cram test's [.t] directory holds its fixtures, which dune does not
   compile, so naming one -- as the pre-commit lint names every source a commit
   adds -- is naming a file outside the build: neither a source no stanza
   claims nor a source to analyse. *)
let test_a_named_fixture_is_not_unclaimed () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      write
        (Filename.concat root "test/dune")
        "(cram (applies_to :whole_subtree))\n";
      write (Filename.concat root "test/run.t/fixture.ml") "let w = 4\n";
      let fixtures =
        [ Fpath.v (Filename.concat root "test/run.t/fixture.ml") ]
      in
      let result = run_on ~analyze_set:fixtures root in
      Alcotest.(check (list string))
        "no fixture is reported" [] result.Engine.unclaimed_files;
      Alcotest.(check int)
        "and none is analysed as a source" 0 result.Engine.files_analyzed)

(* Project_index.source_files follows Dune data_only_dirs. Explicit targets
   have the same ownership: catches treating a negative typing case as source. *)
let test_a_named_data_file_is_not_unclaimed () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      let path = Fpath.(v root / "test" / "cases" / "nested" / "fixture.ml") in
      write
        Fpath.(to_string (v root / "test" / "dune"))
        "(data_only_dirs cases)\n";
      write (Fpath.to_string path) "let value = 4\n";
      let result = run_on ~analyze_set:[ path ] root in
      Alcotest.(check (list string))
        "declared data is outside source ownership" []
        result.Engine.unclaimed_files;
      Alcotest.(check int)
        "the fixture is not analysed as source" 0 result.Engine.files_analyzed)

(* A rule's input is not a data directory declaration. Catches a blanket skip
   of every source mentioned by a rule. *)
let test_a_rule_input_remains_unclaimed () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      let path = Fpath.(v root / "test" / "cases" / "fixture.ml") in
      write
        Fpath.(to_string (v root / "test" / "dune"))
        "(rule (alias runtest) (deps cases/fixture.ml) (action (echo checked)))\n";
      write (Fpath.to_string path) "let value = 4\n";
      let result = run_on ~analyze_set:[ path ] root in
      Alcotest.(check (list string))
        "a rule input without data ownership stays unclaimed"
        [ Fpath.to_string path ]
        result.Engine.unclaimed_files)

(* Dune copy_files imports a source even when its authored directory holds
   data. Catches giving the directory skip precedence over compiled ownership. *)
let test_an_imported_data_source_is_analysed () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      let path = Fpath.(v root / "lib" / "inputs" / "copied.ml") in
      write
        Fpath.(to_string (v root / "lib" / "dune"))
        "(data_only_dirs inputs)\n\
         (copy_files inputs/copied.ml)\n\
         (library (name alpha) (public_name alpha))\n";
      write (Fpath.to_string path) "let value = 4\n";
      let result = run_on ~analyze_set:[ path ] root in
      Alcotest.(check (list string))
        "the imported source is claimed" [] result.Engine.unclaimed_files;
      Alcotest.(check int)
        "the authored source is analysed" 1 result.Engine.files_analyzed)

let test_file_progress_names_completed_sources () =
  with_temp_dir (fun root ->
      write (Filename.concat root "dune-project") "(lang dune 3.21)\n";
      write (Filename.concat root "lib/dune") "(library (name sample))\n";
      let files =
        List.map (Filename.concat root) [ "lib/one.ml"; "lib/two.ml" ]
      in
      List.iter (fun file -> write file "let value = 1\n") files;
      let output = Buffer.create 256 in
      let ppf = Format.formatter_of_buffer output in
      let previous = Logs.reporter () in
      let reporter = Logs_fmt.reporter ~app:ppf ~dst:ppf () in
      let result =
        Fun.protect
          ~finally:(fun () -> Logs.set_reporter previous)
          (fun () ->
            Logs.set_reporter reporter;
            run_on ~spec:"E205" ~analyze_set:(List.map Fpath.v files) root)
      in
      Format.pp_print_flush ppf ();
      Alcotest.(check int) "both files were read" 2 result.Engine.files_analyzed;
      List.iter
        (fun file ->
          Alcotest.(check bool)
            ("completed source is named: " ^ file)
            true
            (Astring.String.is_infix ~affix:("Analyzed " ^ file)
               (Buffer.contents output)))
        files)

(* A disabled nested driver shares its basename with the compiled parent.
   Visiting it first must not make the parent's valid artefact unusable in
   the same run, including when another package has its own test.ml. *)
let multi_root_project root =
  write (Filename.concat root "dune-workspace") "(lang dune 3.21)\n";
  write (Filename.concat root "dune-project") "(lang dune 3.21)\n";
  List.iter
    (fun package ->
      write
        (Filename.concat root (package ^ "/dune-project"))
        (Fmt.str "(lang dune 3.21)\n(name %s)\n" package);
      write
        (Filename.concat root (package ^ "/test/dune"))
        "(test (name test))\n";
      write (Filename.concat root (package ^ "/test/test.ml")) "let () = ()\n")
    [ "alpha"; "beta" ];
  write
    (Filename.concat root "beta/test/disabled/dune")
    "(test (name test) (enabled_if false))\n";
  write (Filename.concat root "beta/test/disabled/test.ml") "let () = ()\n";
  Eio_main.run @@ fun env ->
  List.iter
    (fun package ->
      let artefact =
        "_build/default/" ^ package
        ^ "/test/.test.eobjs/byte/dune__exe__Test.cmo"
      in
      mkdir_p (Filename.dirname (Filename.concat root artefact));
      Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 120. @@ fun () ->
      Eio.Process.run
        (Eio.Stdenv.process_mgr env)
        ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
        [
          "ocamlc";
          "-bin-annot";
          "-c";
          "-o";
          artefact;
          package ^ "/test/test.ml";
        ])
    [ "alpha"; "beta" ]

let test_multi_root_same_named_drivers () =
  with_temp_dir (fun root ->
      multi_root_project root;
      let files =
        [
          "beta/test/disabled/test.ml";
          "alpha/test/test.ml";
          "beta/test/test.ml";
        ]
        |> List.map (fun file -> Fpath.v (Filename.concat root file))
      in
      let result = run_on ~spec:"E100" ~analyze_set:files root in
      Alcotest.(check int)
        "all three sources visited" 3 result.Engine.files_analyzed;
      Alcotest.(check (list string))
        "both compiled drivers checked" [] result.Engine.unresolved_files;
      Alcotest.(check int)
        "no check failed" 0
        (List.length result.Engine.failed))

(* The compiled catalogue owns each source through its line directives. The
   bad module and its clean sibling share one artefact, so analysing the whole
   catalogue for either file cannot satisfy the source-specific verdict. *)
let catalogue_project root =
  write (Filename.concat root "dune-project") "(lang dune 3.21)\n";
  write
    (Filename.concat root "lib/dune")
    "(data_only_dirs inputs)\n(library (name catalogue))\n";
  let bad = "let run f = try f () with _ -> 0\n" in
  let good = "let run f = f ()\n" in
  let bad_source = "lib/inputs/first.ml" in
  let good_source = "lib/inputs/second.ml" in
  write (Filename.concat root bad_source) bad;
  write (Filename.concat root good_source) good;
  write
    (Filename.concat root "lib/catalogue.ml")
    (Fmt.str
       "module First = struct\n\
        # 1 %S\n\
        %send\n\
        module Second = struct\n\
        # 1 %S\n\
        %send\n"
       "inputs/first.ml" bad "inputs/second.ml" good);
  let target = "_build/default/lib/.catalogue.objs/byte/catalogue.cmo" in
  mkdir_p (Filename.dirname (Filename.concat root target));
  Eio_main.run (fun env ->
      Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 120. (fun () ->
          Eio.Process.run
            (Eio.Stdenv.process_mgr env)
            ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
            [ "dune"; "build"; "--root"; root; "lib/catalogue.cma" ]));
  (Filename.concat root bad_source, Filename.concat root good_source)

let test_catalogue_sources_are_checked_at_their_own_path () =
  with_temp_dir (fun root ->
      let bad, good = catalogue_project root in
      let run file = run_on ~spec:"E105" ~analyze_set:[ Fpath.v file ] root in
      let bad_result = run bad in
      Alcotest.(check (list string))
        "compiled source is claimed" [] bad_result.Engine.unclaimed_files;
      Alcotest.(check (list string))
        "compiled source has a typedtree" [] bad_result.Engine.unresolved_files;
      Alcotest.(check int)
        "its catch-all is reported" 1
        (List.length bad_result.Engine.issues);
      Alcotest.(check (list string))
        "the finding names its authored source" [ bad ]
        (List.filter_map
           (fun issue ->
             Option.map
               (fun (loc : Merlin.Location.t) -> loc.file)
               (Rule.Run.location issue))
           bad_result.Engine.issues);
      let good_result = run good in
      Alcotest.(check (list string))
        "sibling is claimed" [] good_result.Engine.unclaimed_files;
      Alcotest.(check int)
        "sibling does not inherit the bad module" 0
        (List.length good_result.Engine.issues))

(* Merlin.typedtree's complete-typing contract and Engine.result's coverage
   contract apply equally before and after the compiler refuses the source.
   Building only a sibling supplies Dune's real configuration and include
   directory without ever attempting to compile the source under test. *)
let recovery_project ?(interface = false) root contents =
  let root_path = Fpath.v root in
  let source =
    Fpath.(
      root_path / "lib" / if interface then "recovery.mli" else "recovery.ml")
  in
  write Fpath.(to_string (root_path / "dune-project")) "(lang dune 3.21)\n";
  write
    Fpath.(to_string (root_path / "lib" / "dune"))
    (if interface then
       "(library (name recovery) (wrapped false) \
        (modules_without_implementation recovery))\n"
     else "(library (name recovery) (wrapped false))\n");
  write (Fpath.to_string source) contents;
  write Fpath.(to_string (root_path / "lib" / "baseline.ml")) "let value = 1\n";
  Eio_main.run (fun env ->
      Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 5. (fun () ->
          Eio.Process.run
            (Eio.Stdenv.process_mgr env)
            ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
            [
              "dune";
              "build";
              "--root";
              root;
              "lib/.recovery.objs/byte/baseline.cmo";
            ]));
  source

let recovery_source =
  "let before f = try f () with _ -> 0\n\
   let oops : int = \"not an int\"\n\
   let after n = n + 1\n"

let recovery_signature =
  "module Before : module type of String\nval oops : missing\nval after : int\n"

let compile_refused_source root source =
  let interface = Fpath.has_ext ".mli" source in
  let artifact =
    Fpath.(
      v root / "_build" / "default" / "lib" / ".recovery.objs" / "byte"
      / if interface then "recovery.cmti" else "recovery.cmt")
  in
  mkdir_p Fpath.(to_string (parent artifact));
  Eio_main.run (fun env ->
      Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 5. (fun () ->
          Eio.Switch.run (fun sw ->
              let process =
                Eio.Process.spawn ~sw
                  (Eio.Stdenv.process_mgr env)
                  ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
                  [
                    "ocamlc";
                    "-bin-annot";
                    "-c";
                    "-o";
                    Fpath.(
                      to_string
                        (set_ext
                           (if interface then ".cmi" else ".cmo")
                           artifact));
                    Fpath.to_string source;
                  ]
              in
              match Eio.Process.await process with
              | `Exited 2 -> ()
              | status ->
                  Alcotest.failf "compiler did not refuse the fixture: %a"
                    Eio.Process.pp_status status)))

let recovery_verdict result =
  Merlint_doc.Exit_status.of_run
    ~findings:(List.length result.Engine.issues)
    ~unchecked:
      (List.length result.Engine.unresolved_files
      + List.length result.Engine.uncompilable_files
      + List.length result.Engine.unclaimed_files)
    ~skipped:0
    ~failed:(List.length result.Engine.failed)

let check_invalid_recovery ?(interface = false) ~compiled () =
  with_temp_dir (fun root ->
      let contents =
        if interface then recovery_signature else recovery_source
      in
      let source = recovery_project ~interface root contents in
      let file = Fpath.to_string source in
      if compiled then compile_refused_source root source;
      let unusable =
        Alcotest.testable Merlin.Cmt.Unusable.pp Merlin.Cmt.Unusable.equal
      in
      Alcotest.(check (result unit unusable))
        "fixture has the specified compiler evidence"
        (Error
           (* Compile_common.interface emits a signature annotation only
              after successful typing; a refused interface has none. *)
           (if compiled && not interface then Merlin.Cmt.Unusable.Partial
            else Merlin.Cmt.Unusable.Absent))
        (Merlin.Cmt.status ~root_dir:root file);
      let backend = Merlin.Library.v ~root_dir:root () in
      Fun.protect
        ~finally:(fun () -> Merlin.Library.close backend)
        (fun () ->
          let buffer = Merlin.Source.v ~file ~content:(lazy contents) in
          let errors =
            match Merlin.Library.typecheck backend ~source:buffer with
            | Ok (_, errors) -> errors
            | Error message -> Alcotest.fail message
          in
          Alcotest.(check (list (pair (triple int int int) string)))
            "the type error is preserved with its exact source location"
            (if interface then
               [ ((2, 11, 18), "Unbound type constructor missing") ]
             else
               [
                 ( (2, 17, 29),
                   "This constant has type string but an expression was \
                    expected of type int" );
               ])
            (List.map
               (fun (error : Merlin.Type_error.t) ->
                 ( ( error.loc.start.line,
                     error.loc.start.col,
                     error.loc.end_.col ),
                   error.message ))
               errors);
          match Merlin.Library.typedtree backend ~source:buffer with
          | Ok None -> ()
          | Ok (Some _) -> Alcotest.fail "refused source has a typedtree"
          | Error message -> Alcotest.fail message);
      let result =
        run_on
          ~spec:(if interface then "E220" else "E105")
          ~analyze_set:[ source ] root
      in
      Alcotest.(check (list string))
        "the refused source is named as uncompilable" [ file ]
        result.Engine.uncompilable_files;
      Alcotest.(check (list string))
        "refused typing is not recovery" [] result.Engine.recovered_files;
      Alcotest.(check (list string))
        "the typedtree finding in refused source is not linted" []
        (List.map Rule.Run.code result.Engine.issues);
      Alcotest.(check int)
        "a typedtree rule cannot run on refused source" 0
        result.Engine.rules_applied;
      Alcotest.(check int)
        "the verdict is incomplete even without lint findings"
        Merlint_doc.Exit_status.incomplete (recovery_verdict result))

let test_valid_recovery_without_annotation ?(interface = false) () =
  with_temp_dir (fun root ->
      let contents =
        if interface then
          "module Before : module type of String\n\
           val oops : int\n\
           val after : int\n"
        else
          "let before f = try f () with _ -> 0\n\
           let oops : int = 1\n\
           let after n = n + 1\n"
      in
      let source = recovery_project ~interface root contents in
      let file = Fpath.to_string source in
      (if interface then
         let backend = Merlin.Library.v ~root_dir:root () in
         Fun.protect
           ~finally:(fun () -> Merlin.Library.close backend)
           (fun () ->
             let buffer = Merlin.Source.v ~file ~content:(lazy contents) in
             match Merlin.Library.typedtree backend ~source:buffer with
             | Ok (Some (`Interface _, Merlin.Unavailable)) -> ()
             | _ ->
                 Alcotest.fail
                   "valid interface recovery has no complete signature"));
      let result =
        run_on
          ~spec:(if interface then "E220" else "E105")
          ~analyze_set:[ source ] root
      in
      Alcotest.(check (list string))
        "valid source is examined through recovery" [ file ]
        result.Engine.recovered_files;
      Alcotest.(check int)
        "the typedtree rule ran on the valid recovery" 1
        result.Engine.rules_applied;
      Alcotest.(check (list string))
        "valid recovery produces its typedtree finding"
        [ (if interface then "E220" else "E105") ]
        (List.map Rule.Run.code result.Engine.issues);
      Alcotest.(check int)
        "valid recovery has findings with complete coverage"
        Merlint_doc.Exit_status.findings (recovery_verdict result))

let recovery_suite =
  ( "recovery",
    [
      Alcotest.test_case "invalid source without annotation" `Quick
        (check_invalid_recovery ~compiled:false);
      Alcotest.test_case "invalid source with compiler partial annotation"
        `Quick
        (check_invalid_recovery ~compiled:true);
      Alcotest.test_case "valid source without annotation" `Quick
        test_valid_recovery_without_annotation;
      Alcotest.test_case "invalid interface without annotation" `Quick
        (check_invalid_recovery ~interface:true ~compiled:false);
      Alcotest.test_case "invalid interface after compiler refusal" `Quick
        (check_invalid_recovery ~interface:true ~compiled:true);
      Alcotest.test_case "valid interface without annotation" `Quick
        (test_valid_recovery_without_annotation ~interface:true);
    ] )

(* A unit the compiler saved partial, because the source does not compile, is
   no typed tree of the source: the source is uncompilable, and no rule over
   facts runs on it. *)
let test_refused_source_is_uncompilable () =
  with_temp_dir (fun root ->
      let source = recovery_project root recovery_source in
      let file = Fpath.to_string source in
      compile_refused_source root source;
      let result = run_on ~spec:"E105" ~analyze_set:[ source ] root in
      Alcotest.(check (list string))
        "the refused source is named as uncompilable" [ file ]
        result.Engine.uncompilable_files;
      Alcotest.(check (list string))
        "no finding in refused source" []
        (List.map Rule.Run.code result.Engine.issues);
      Alcotest.(check int) "the rule did not run" 0 result.Engine.rules_applied;
      Alcotest.(check int)
        "the verdict is incomplete" Merlint_doc.Exit_status.incomplete
        (recovery_verdict result))

(* A rule over a unit's facts reads them from the typed tree the build wrote,
   and from nothing else: a source no typed tree describes is not typed from
   source in its place. Without one the source is unresolved, the rule does not
   run on it and the verdict is incomplete; the build that writes its typed
   tree, or names it uncompilable, is the command line's (rebuild.t). *)
let check_unread ~interface ~valid ~compiled () =
  with_temp_dir (fun root ->
      let contents =
        match (interface, valid) with
        | false, false -> recovery_source
        | true, false -> recovery_signature
        | false, true ->
            "let before f = try f () with _ -> 0\n\
             let oops : int = 1\n\
             let after n = n + 1\n"
        | true, true ->
            "module Before : module type of String\n\
             val oops : int\n\
             val after : int\n"
      in
      let source = recovery_project ~interface root contents in
      let file = Fpath.to_string source in
      if compiled then compile_refused_source root source;
      let result =
        run_on
          ~spec:(if interface then "E220" else "E105")
          ~analyze_set:[ source ] root
      in
      Alcotest.(check (list string))
        "the source is unresolved" [ file ] result.Engine.unresolved_files;
      Alcotest.(check (list string))
        "nothing was typed from source" [] result.Engine.recovered_files;
      Alcotest.(check (list string))
        "no finding without a typed tree" []
        (List.map Rule.Run.code result.Engine.issues);
      Alcotest.(check int) "the rule did not run" 0 result.Engine.rules_applied;
      Alcotest.(check int)
        "the verdict is incomplete" Merlint_doc.Exit_status.incomplete
        (recovery_verdict result))

(* The facts a rule reads describe the bytes merlint reads for a source, which
   an overlay gives in place of the file's own: a typed tree of the file on
   disk does not describe them, and its finding is not reported against them.
*)
let test_facts_of_the_bytes_read () =
  with_temp_dir (fun root ->
      let source = recovery_project root "let run f = try f () with _ -> 0\n" in
      let file = Fpath.to_string source in
      Eio_main.run (fun env ->
          Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 120. (fun () ->
              Eio.Process.run
                (Eio.Stdenv.process_mgr env)
                ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
                [ "dune"; "build"; "--root"; root; "lib/recovery.cma" ]));
      let load_file f =
        if String.equal f file then "let run f = f ()\n" else read_file f
      in
      let result =
        run_on ~spec:"E105" ~load_file ~analyze_set:[ source ] root
      in
      Alcotest.(check (list string))
        "the bytes read are unresolved" [ file ] result.Engine.unresolved_files;
      Alcotest.(check int)
        "the file's finding is not reported against them" 0
        (List.length result.Engine.issues))

let unread_suite =
  ( "unread",
    [
      Alcotest.test_case "facts describe the bytes read" `Quick
        test_facts_of_the_bytes_read;
      Alcotest.test_case "source the compiler refused" `Quick
        test_refused_source_is_uncompilable;
      Alcotest.test_case "invalid source without a typed tree" `Quick
        (check_unread ~interface:false ~valid:false ~compiled:false);
      Alcotest.test_case "valid source without a typed tree" `Quick
        (check_unread ~interface:false ~valid:true ~compiled:false);
      Alcotest.test_case "invalid interface without a typed tree" `Quick
        (check_unread ~interface:true ~valid:false ~compiled:false);
      Alcotest.test_case "interface the compiler refused" `Quick
        (check_unread ~interface:true ~valid:false ~compiled:true);
      Alcotest.test_case "valid interface without a typed tree" `Quick
        (check_unread ~interface:true ~valid:true ~compiled:false);
    ] )

(* A run names, of its rules, those that read a watched source: E005 reads
   each file it checks, E724 reads only the fuzz directory's dune file. A
   reading of that source with other bytes can differ for E005 alone. *)
let test_names_the_rules_reading_a_file () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      let alpha = Filename.concat root "lib/alpha.ml" in
      let reading watch =
        (run_on ~spec:"E005+E724" ~watch:(List.map Fpath.v watch) root)
          .Engine.reading
      in
      Alcotest.(check (list string)) "alpha.ml" [ "E005" ] (reading [ alpha ]);
      Alcotest.(check (list string)) "nothing watched" [] (reading []))

(* A domain manager that counts the domains asked of it and runs each one on
   [inner]. *)
module Counting_mgr = struct
  type t = {
    inner : Eio.Domain_manager.ty Eio.Resource.t;
    asked : int Atomic.t;
  }

  let run t fn =
    Atomic.incr t.asked;
    let (Eio.Resource.T (inner, ops)) = t.inner in
    let module M = (val Eio.Resource.get ops Eio.Domain_manager.Pi.Mgr) in
    M.run inner fn

  let run_raw t fn =
    Atomic.incr t.asked;
    Eio.Domain_manager.run_raw t.inner fn
end

(* The domains a run over [analyze_set] asks for, every rule enabled. *)
let domains_asked root analyze_set =
  match Filter.parse "all" with
  | Error msg -> Alcotest.failf "Failed to create filter: %s" msg
  | Ok filter ->
      Eio_main.run @@ fun env ->
      let fs = Eio.Stdenv.fs env in
      let asked = Atomic.make 0 in
      let domain_mgr =
        Eio.Resource.T
          ( {
              Counting_mgr.inner =
                (Eio.Stdenv.domain_mgr env
                  :> Eio.Domain_manager.ty Eio.Resource.t);
              asked;
            },
            Eio.Domain_manager.Pi.mgr (module Counting_mgr) )
      in
      let index () =
        Project_index.build ~installed:Project_index.Skip ~fs
          ~monorepo:(Fpath.v root) ()
      in
      ignore
        (Engine.run ~domain_mgr ~fs ~load_file:read_file ~filter
           ~analyze_set:(List.map Fpath.v analyze_set)
           ~index root);
      Atomic.get asked

(* A pool's domains take part in every stop-the-world minor collection of the
   run, the sequential index build's included: on a host at load 75 a one-file
   lint spent 4.6 to 45 s with the machine-wide pool and 3.1 to 8.2 s without
   one, for the same findings. A run asks for no more domains than it has files
   to spread over them, beside the one that parses for them, and a run over a
   single file asks for none. A pool sized by the machine instead of by the
   work fails both. *)
let test_a_pool_is_as_wide_as_the_files () =
  with_temp_dir (fun root ->
      fuzz_shape_project root;
      let alpha = Filename.concat root "lib/alpha.ml" in
      let fuzz = Filename.concat root "fuzz/fuzz.ml" in
      Alcotest.(check int)
        "one file, no domain" 0
        (domains_asked root [ alpha ]);
      Alcotest.(check bool)
        "two files, at most two domains and the parse domain" true
        (domains_asked root [ alpha; fuzz ] <= 3))

let suite =
  ( "engine",
    [
      Alcotest.test_case "a pool is as wide as the files" `Quick
        test_a_pool_is_as_wide_as_the_files;
      Alcotest.test_case "names the rules reading a file" `Quick
        test_names_the_rules_reading_a_file;
      Alcotest.test_case "multi-root same-named drivers" `Quick
        test_multi_root_same_named_drivers;
      Alcotest.test_case "run with empty filter" `Quick test_run_empty_filter;
      Alcotest.test_case "analyses a package-less private executable" `Quick
        test_analyses_package_less_private_executable;
      Alcotest.test_case "accounts for every source file" `Quick
        test_accounts_for_every_source_file;
      Alcotest.test_case "records a check that raised" `Quick
        test_records_a_check_that_raised;
      Alcotest.test_case "names an unclaimed file given explicitly" `Quick
        test_names_an_unclaimed_file_given_explicitly;
      Alcotest.test_case "a named data file is not unclaimed" `Quick
        test_a_named_data_file_is_not_unclaimed;
      Alcotest.test_case "a rule input remains unclaimed" `Quick
        test_a_rule_input_remains_unclaimed;
      Alcotest.test_case "an imported data source is analysed" `Quick
        test_an_imported_data_source_is_analysed;
      Alcotest.test_case "a named fixture is not unclaimed" `Quick
        test_a_named_fixture_is_not_unclaimed;
    ] )

let progress_suite =
  ( "progress",
    [
      Alcotest.test_case "names each completed source during analysis" `Quick
        test_file_progress_names_completed_sources;
    ] )

let test_catalogue_directory_discovers_authored_sources () =
  with_temp_dir (fun root ->
      let _bad, _good = catalogue_project root in
      let result = run_on ~spec:"E105" root in
      Alcotest.(check int)
        "owner and both authored modules visited" 3 result.Engine.files_analyzed;
      Alcotest.(check (list string))
        "all compiled inputs claimed" [] result.Engine.unclaimed_files;
      Alcotest.(check (list string))
        "all compiled inputs typed" [] result.Engine.unresolved_files)

let test_catalogue_missing_artifact_stays_unclaimed () =
  with_temp_dir (fun root ->
      let bad, _good = catalogue_project root in
      Sys.remove
        (Filename.concat root
           "_build/default/lib/.catalogue.objs/byte/catalogue.cmt");
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v bad ] root in
      Alcotest.(check (list string))
        "absent provenance is explicitly unclaimed" [ bad ]
        result.Engine.unclaimed_files)

let test_catalogue_stale_owner_stays_unclaimed () =
  with_temp_dir (fun root ->
      let bad, _good = catalogue_project root in
      write (Filename.concat root "lib/catalogue.ml") "let replaced = 1\n";
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v bad ] root in
      Alcotest.(check (list string))
        "stale provenance is explicitly unclaimed" [ bad ]
        result.Engine.unclaimed_files)

let test_catalogue_checks_current_authored_bytes () =
  with_temp_dir (fun root ->
      let bad, _good = catalogue_project root in
      write bad "let run f = f ()\n";
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v bad ] root in
      Alcotest.(check (list string))
        "current source checked" [] result.Engine.unresolved_files;
      Alcotest.(check int)
        "old embedded catch-all is not the current source" 0
        (List.length result.Engine.issues))

let test_generated_catalogue_directory_discovers_inputs () =
  with_temp_dir (fun root ->
      let bad, good = catalogue_project root in
      let lib = Fpath.(v root / "lib") in
      let catalogue = Fpath.(lib / "catalogue.ml") |> Fpath.to_string in
      let input = Fpath.(lib / "catalogue.input") |> Fpath.to_string in
      let text = read_file catalogue in
      write input text;
      Sys.remove catalogue;
      write
        Fpath.(to_string (lib / "dune"))
        "(data_only_dirs inputs)\n\
         (rule (target catalogue.ml) (action (copy catalogue.input \
         catalogue.ml)))\n\
         (library (name catalogue))\n";
      let read = ref [] in
      let load_file file =
        read := file :: !read;
        read_file file
      in
      let result = run_on ~spec:"E105" ~load_file root in
      Alcotest.(check (list string))
        "both authored inputs are checked at their original paths"
        (List.sort String.compare [ bad; good ])
        (List.sort_uniq String.compare !read);
      Alcotest.(check int)
        "a copied data template is not phantom OCaml coverage" 2
        result.Engine.files_analyzed;
      Alcotest.(check (list string))
        "every compiled input is claimed" [] result.Engine.unclaimed_files;
      Alcotest.(check (list string))
        "every compiled input is typed" [] result.Engine.unresolved_files)

let test_catalogue_removed_owner_stays_unclaimed () =
  with_temp_dir (fun root ->
      let bad, _good = catalogue_project root in
      Sys.remove (Filename.concat root "lib/catalogue.ml");
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v bad ] root in
      Alcotest.(check (list string))
        "removed authored owner cannot become generated" [ bad ]
        result.Engine.unclaimed_files)

(* The reader answers for a catalogue source with the module the catalogue
   compiled it as, located in the source's own bytes. The second module sits
   past the first in the catalogue, so a location left at its catalogue offset
   does not start at the source's first byte. *)
let test_catalogue_source_facts_start_at_its_own_bytes () =
  with_temp_dir (fun root ->
      let _bad, good = catalogue_project root in
      let filter =
        match Filter.parse "E105" with
        | Ok filter -> filter
        | Error msg -> Alcotest.fail msg
      in
      Eio_main.run @@ fun env ->
      with_reader env ~filter root @@ function
      | None -> Alcotest.fail "E105 reads facts, so a run starts a reader"
      | Some reader -> (
          match
            Reader.facts reader ~contents:(read_file good) (Fpath.v good)
          with
          | Fact.Facts { tree = Implementation (item :: _); _ } ->
              Alcotest.(check (triple int int int))
                "the first item is at second.ml's first byte" (1, 0, 0)
                (item.loc.start.line, item.loc.start.col, item.loc.start.offset)
          | Fact.Facts _ -> Alcotest.fail "second.ml's module has no item"
          | Fact.Unusable (Absent | Stale | Partial) ->
              Alcotest.fail "second.ml has no facts"
          | Fact.Signature _ -> Alcotest.fail "a unit answered as a signature"
          | Fact.Failed reason -> Alcotest.failf "the reader failed: %s" reason))

(* A catalogue holds the bytes its source had when the catalogue was written.
   Once the source is edited the catalogue describes other content, so the
   source is unresolved rather than linted through what it used to say. *)
let test_catalogue_edited_source_is_unresolved () =
  with_temp_dir (fun root ->
      let bad, _good = catalogue_project root in
      write bad "let run f = f ()\n";
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v bad ] root in
      Alcotest.(check (list string))
        "the edited source is unresolved" [ bad ] result.Engine.unresolved_files;
      Alcotest.(check int)
        "the embedded catch-all is not reported" 0
        (List.length result.Engine.issues))

let provenance_suite =
  ( "generated_provenance",
    [
      Alcotest.test_case "catalogue sources are checked at their own path"
        `Quick test_catalogue_sources_are_checked_at_their_own_path;
      Alcotest.test_case "directory discovers authored sources" `Quick
        test_catalogue_directory_discovers_authored_sources;
      Alcotest.test_case "missing artifact stays unclaimed" `Quick
        test_catalogue_missing_artifact_stays_unclaimed;
      Alcotest.test_case "stale owner stays unclaimed" `Quick
        test_catalogue_stale_owner_stays_unclaimed;
      Alcotest.test_case "checks current authored bytes" `Quick
        test_catalogue_checks_current_authored_bytes;
      Alcotest.test_case "generated catalogue directory discovers inputs" `Quick
        test_generated_catalogue_directory_discovers_inputs;
      Alcotest.test_case "removed owner stays unclaimed" `Quick
        test_catalogue_removed_owner_stays_unclaimed;
      Alcotest.test_case "catalogue source facts start at its own bytes" `Quick
        test_catalogue_source_facts_start_at_its_own_bytes;
      Alcotest.test_case "edited catalogue source is unresolved" `Quick
        test_catalogue_edited_source_is_unresolved;
    ] )

let test_nested_workspace_source_recovery () =
  with_temp_dir (fun root ->
      Alcotest.(check bool)
        "native gate retains Dune's child environment" true
        (Option.is_some (Sys.getenv_opt "INSIDE_DUNE"));
      write (Filename.concat root "dune-workspace") "(lang dune 3.21)\n";
      write (Filename.concat root "dune-project") "(lang dune 3.21)\n";
      write (Filename.concat root "nested/dune-project") "(lang dune 3.21)\n";
      write
        (Filename.concat root "nested/lib/dune")
        "(data_only_dirs relative-includes)\n\
         (library (name nested) (flags (:standard -I relative-includes)))\n";
      let source = Filename.concat root "nested/lib/nested.ml" in
      write source "let run f = f ()\n";
      Eio_main.run (fun env ->
          Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 120. (fun () ->
              Eio.Process.run
                (Eio.Stdenv.process_mgr env)
                ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
                [ "dune"; "build"; "--root"; root; "nested/lib/nested.cma" ]));
      let hidden =
        Filename.concat root "nested/lib/relative-includes/hidden.mli"
      in
      write hidden "val run : (unit -> int) -> int\n";
      Eio_main.run (fun env ->
          Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 120. (fun () ->
              Eio.Process.run
                (Eio.Stdenv.process_mgr env)
                [
                  "ocamlc";
                  "-c";
                  "-o";
                  Filename.chop_extension hidden ^ ".cmi";
                  hidden;
                ]));
      write source "let run f = try Hidden.run f with _ -> 0\n";
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v source ] root in
      Alcotest.(check int)
        "the authored file is analysed" 1 result.Engine.files_analyzed;
      Alcotest.(check (list string))
        "the nested source is claimed" [] result.Engine.unclaimed_files;
      Alcotest.(check (list string))
        "current source bytes typecheck under Dune" []
        result.Engine.unresolved_files;
      Alcotest.(check int)
        "the current catch-all is reported" 1
        (List.length result.Engine.issues);
      Alcotest.(check int) "the rule actually ran" 1 result.Engine.rules_applied;
      Alcotest.(check int) "no rule failed" 0 (List.length result.Engine.failed))

let test_nested_generated_owner_recovery () =
  with_temp_dir (fun root ->
      write (Filename.concat root "dune-workspace") "(lang dune 3.21)\n";
      write (Filename.concat root "dune-project") "(lang dune 3.21)\n";
      write (Filename.concat root "nested/dune-project") "(lang dune 3.21)\n";
      write
        (Filename.concat root "nested/lib/dune")
        "(data_only_dirs inputs)\n\
         (rule (target catalogue.ml) (action (copy catalogue.input \
         catalogue.ml)))\n\
         (library (name catalogue))\n";
      let source = Filename.concat root "nested/lib/inputs/body.ml" in
      write source "let run f = f ()\n";
      write
        (Filename.concat root "nested/lib/catalogue.input")
        "module Body = struct\n# 1 \"inputs/body.ml\"\nlet run f = f ()\nend\n";
      Eio_main.run (fun env ->
          Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 120. (fun () ->
              Eio.Process.run
                (Eio.Stdenv.process_mgr env)
                ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
                [ "dune"; "build"; "--root"; root; "nested/lib/catalogue.cma" ]));
      write
        (Filename.concat root "_build/default/dune-workspace")
        (read_file (Filename.concat root "dune-workspace"));
      write source "let run f = try f () with _ -> 0\n";
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v source ] root in
      Alcotest.(check (list string))
        "the generated owner claims its authored input" []
        result.Engine.unclaimed_files;
      Alcotest.(check (list string))
        "the generated owner's copied workspace is not selected" []
        result.Engine.unresolved_files;
      Alcotest.(check int)
        "the current authored catch-all is reported" 1
        (List.length result.Engine.issues);
      Alcotest.(check int) "the rule actually ran" 1 result.Engine.rules_applied)

let build_target root target =
  Eio_main.run (fun env ->
      Eio.Time.with_timeout_exn (Eio.Stdenv.clock env) 120. (fun () ->
          Eio.Process.run
            (Eio.Stdenv.process_mgr env)
            ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
            [ "dune"; "build"; "--root"; root; target ]))

(* A source of a nested workspace edited after the build has no typed tree of
   its bytes until a build writes one: it is unresolved, not typed from source
   under the configuration Dune would give it. *)
let test_nested_workspace_edited_source_is_unresolved () =
  with_temp_dir (fun root ->
      write (Filename.concat root "dune-workspace") "(lang dune 3.21)\n";
      write (Filename.concat root "dune-project") "(lang dune 3.21)\n";
      write (Filename.concat root "nested/dune-project") "(lang dune 3.21)\n";
      write (Filename.concat root "nested/lib/dune") "(library (name nested))\n";
      let source = Filename.concat root "nested/lib/nested.ml" in
      write source "let run f = f ()\n";
      build_target root "nested/lib/nested.cma";
      write source "let run f = try f () with _ -> 0\n";
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v source ] root in
      Alcotest.(check (list string))
        "the nested source is claimed" [] result.Engine.unclaimed_files;
      Alcotest.(check (list string))
        "the edited source is unresolved" [ source ]
        result.Engine.unresolved_files;
      Alcotest.(check int)
        "no finding without a typed tree" 0
        (List.length result.Engine.issues))

(* A catalogue a rule of a nested project generates holds its authored input:
   the input is read from the catalogue the build context holds, and its
   catch-all is reported at the input. *)
let test_nested_generated_owner_input_is_read () =
  with_temp_dir (fun root ->
      write (Filename.concat root "dune-workspace") "(lang dune 3.21)\n";
      write (Filename.concat root "dune-project") "(lang dune 3.21)\n";
      write (Filename.concat root "nested/dune-project") "(lang dune 3.21)\n";
      write
        (Filename.concat root "nested/lib/dune")
        "(data_only_dirs inputs)\n\
         (rule (target catalogue.ml) (action (copy catalogue.input \
         catalogue.ml)))\n\
         (library (name catalogue))\n";
      let body = "let run f = try f () with _ -> 0\n" in
      let source = Filename.concat root "nested/lib/inputs/body.ml" in
      write source body;
      write
        (Filename.concat root "nested/lib/catalogue.input")
        ("module Body = struct\n# 1 \"inputs/body.ml\"\n" ^ body ^ "end\n");
      build_target root "nested/lib/catalogue.cma";
      let result = run_on ~spec:"E105" ~analyze_set:[ Fpath.v source ] root in
      Alcotest.(check (list string))
        "the generated owner claims its authored input" []
        result.Engine.unclaimed_files;
      Alcotest.(check (list string))
        "the input is read from its catalogue" [] result.Engine.unresolved_files;
      Alcotest.(check (list (pair string int)))
        "the catch-all is reported at the input"
        [ (source, 1) ]
        (List.filter_map
           (fun issue ->
             Option.map
               (fun (loc : Merlin.Location.t) -> (loc.file, loc.start.line))
               (Rule.Run.location issue))
           result.Engine.issues);
      Alcotest.(check int) "the rule ran" 1 result.Engine.rules_applied)

let workspace_config_suite =
  ( "workspace_config",
    [
      Alcotest.test_case "nested workspace edited source is unresolved" `Quick
        test_nested_workspace_edited_source_is_unresolved;
      Alcotest.test_case "nested generated owner input is read" `Quick
        test_nested_generated_owner_input_is_read;
      Alcotest.test_case "nested workspace source recovery under Dune" `Quick
        test_nested_workspace_source_recovery;
      Alcotest.test_case "nested generated owner recovery under Dune" `Quick
        test_nested_generated_owner_recovery;
    ] )
