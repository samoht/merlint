open Alcotest

let rec rm_rf path =
  match Unix.lstat path with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
      Sys.readdir path |> Array.iter (fun n -> rm_rf (Filename.concat path n));
      Unix.rmdir path
  | _ -> Sys.remove path

(* The directory is named through [Sys.getcwd] from inside it, the spelling
   with symlinks resolved, as Dune hands it to a tool: on macOS [TMPDIR] is
   reached through one ([/var] links into [/private]). *)
let with_temp_dir f =
  let dir = Filename.temp_file "merlint-artefact" "" in
  Sys.remove dir;
  Unix.mkdir dir 0o755;
  let saved = Sys.getcwd () in
  Sys.chdir dir;
  let resolved = Sys.getcwd () in
  Sys.chdir saved;
  Fun.protect ~finally:(fun () -> rm_rf dir) (fun () -> f (Fpath.v resolved))

let rec mkdir_p path =
  let s = Fpath.to_string path in
  if not (Sys.file_exists s) then begin
    mkdir_p (Fpath.parent path |> Fpath.rem_empty_seg);
    Unix.mkdir s 0o755
  end

let write ?(contents = "") path =
  mkdir_p (Fpath.parent path |> Fpath.rem_empty_seg);
  Out_channel.with_open_bin (Fpath.to_string path) (fun oc ->
      output_string oc contents)

let fpath = testable Fpath.pp Fpath.equal

let test_cmt_missing () =
  check
    (option (pair fpath fpath))
    "none" None
    (Merlint.Artefact.cmt (Fpath.v "/nonexistent/file.ml"))

(* A root that does not enclose the source gives way to the source's own. *)
let test_cmt_uses_the_enclosing_project () =
  with_temp_dir @@ fun root ->
  let other = Fpath.(root / "other") and project = Fpath.(root / "project") in
  let source = Fpath.(project / "lib" / "foo.ml") in
  let cmt = Fpath.(project // v "_build/default/lib/.foo.objs/byte/foo.cmt") in
  write Fpath.(other / "dune-project");
  write Fpath.(project / "dune-project");
  write source;
  write cmt;
  check
    (option (pair fpath fpath))
    "the enclosing project's"
    (Some (project, cmt))
    (Merlint.Artefact.cmt ~root:other source)

let test_cmt_uses_another_context () =
  with_temp_dir @@ fun root ->
  let source = Fpath.(root / "lib" / "foo.ml") in
  let cmt =
    Fpath.(root // v "_build/default.unikraft/lib/.foo.objs/byte/foo.cmt")
  in
  write Fpath.(root / "dune-project");
  write source;
  write cmt;
  check
    (option (pair fpath fpath))
    "the other context's"
    (Some (root, cmt))
    (Merlint.Artefact.cmt ~root source)

(* A wrapped library's unit carries the library's name before the module's. *)
let test_cmt_of_a_wrapped_library () =
  with_temp_dir @@ fun root ->
  let source = Fpath.(root / "lib" / "wire.ml") in
  let cmt =
    Fpath.(root // v "_build/default/lib/.spy.objs/byte/spy__Wire.cmt")
  in
  write Fpath.(root / "dune-project");
  write source;
  write cmt;
  check
    (option (pair fpath fpath))
    "the wrapped unit"
    (Some (root, cmt))
    (Merlint.Artefact.cmt ~root source)

(* An interface's typed tree is its [.cmti], never the implementation's. *)
let test_cmt_of_an_interface () =
  with_temp_dir @@ fun root ->
  let source = Fpath.(root / "lib" / "foo.mli") in
  let byte = Fpath.(root // v "_build/default/lib/.foo.objs/byte") in
  write Fpath.(root / "dune-project");
  write source;
  write Fpath.(byte / "foo.cmt");
  write Fpath.(byte / "foo.cmti");
  check
    (option (pair fpath fpath))
    "the cmti"
    (Some (root, Fpath.(byte / "foo.cmti")))
    (Merlint.Artefact.cmt ~root source)

let test_copies_use_the_build_context_source () =
  with_temp_dir @@ fun root ->
  let target = Fpath.(root / "lib" / "backend" / "shared.ml") in
  let context = Fpath.(root / "_build" / "default") in
  let copy = Fpath.(context / "lib" / "backend" / "shared.ml") in
  let cmt = Fpath.(context // v "lib/backend/.backend.objs/byte/shared.cmt") in
  write Fpath.(root / "dune-project");
  write copy;
  write cmt;
  match
    Merlint.Artefact.copies
      ~source:Fpath.(root / "lib" / "shared.ml")
      ~root target
  with
  | [ found ] ->
      check fpath "context root" context found.root;
      check fpath "materialised source" copy found.source;
      check fpath "cmt" cmt found.cmt
  | found -> failf "expected one copy, found %d" (List.length found)

(* Every branch of a [(select ...)] is materialised at the one target, and the
   copy there holds the branch the build picked, behind a directive naming
   it. *)
let test_copies_keep_the_one_their_directive_names () =
  with_temp_dir @@ fun root ->
  let target = Fpath.(root / "lib" / "pick.ml") in
  let context = Fpath.(root / "_build" / "default") in
  let cmt = Fpath.(context // v "lib/.s.objs/byte/pick.cmt") in
  write Fpath.(root / "dune-project");
  write cmt;
  write ~contents:"# 1 \"lib/pick.unix.ml\"\nlet which = 1\n"
    Fpath.(context / "lib" / "pick.ml");
  let found branch =
    Merlint.Artefact.copies ~source:Fpath.(root / "lib" / branch) ~root target
    |> List.map (fun (c : Merlint.Artefact.copy) -> c.cmt)
  in
  check (list fpath) "the branch the directive names" [ cmt ]
    (found "pick.unix.ml");
  check (list fpath) "not a branch it does not name" [] (found "pick.plain.ml")

let test_selected_sources () =
  with_temp_dir @@ fun root ->
  let target = Fpath.(root / "lib" / "pick.ml") in
  write Fpath.(root / "dune-project");
  check (list fpath) "no copy, no branch" []
    (Merlint.Artefact.selected_sources ~root target);
  write ~contents:"# 1 \"lib/pick.unix.ml\"\nlet which = 1\n"
    Fpath.(root / "_build" / "default" / "lib" / "pick.ml");
  check (list fpath) "the branch the copy names"
    [ Fpath.(root / "lib" / "pick.unix.ml") ]
    (Merlint.Artefact.selected_sources ~root target)

(* The branch no copy's directive names is the one no build context compiles;
   with no copy made yet, nothing is known of either. *)
let test_holds_other_names_the_unpicked_branch () =
  with_temp_dir @@ fun root ->
  let target = Fpath.(root / "lib" / "pick.ml") in
  write Fpath.(root / "dune-project");
  let other branch =
    Merlint.Artefact.holds_other
      ~source:Fpath.(root / "lib" / branch)
      ~root target
  in
  check bool "no copy yet: the picked branch is unknown" false
    (other "pick.plain.ml");
  write ~contents:"# 1 \"lib/pick.unix.ml\"\nlet which = 1\n"
    Fpath.(root / "_build" / "default" / "lib" / "pick.ml");
  check bool "not the branch the directive names" false (other "pick.unix.ml");
  check bool "the branch it does not name" true (other "pick.plain.ml")

let suite =
  ( "artefact",
    [
      test_case "cmt missing" `Quick test_cmt_missing;
      test_case "cmt uses the enclosing project" `Quick
        test_cmt_uses_the_enclosing_project;
      test_case "cmt uses another context" `Quick test_cmt_uses_another_context;
      test_case "cmt of a wrapped library" `Quick test_cmt_of_a_wrapped_library;
      test_case "cmt of an interface" `Quick test_cmt_of_an_interface;
      test_case "copies use the build context's source" `Quick
        test_copies_use_the_build_context_source;
      test_case "copies keep the one their directive names" `Quick
        test_copies_keep_the_one_their_directive_names;
      test_case "selected sources" `Quick test_selected_sources;
      test_case "holds other: the unpicked branch" `Quick
        test_holds_other_names_the_unpicked_branch;
    ] )
