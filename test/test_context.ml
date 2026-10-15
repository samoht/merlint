let dummy_index = lazy (failwith "Project_index not built in tests")

let test_create_project () =
  let config = Merlint.Config.default in
  let project_root = Merlint.Context.path (Sys.getcwd ()) in
  let analyze_set =
    [
      Merlint.Context.path_under ~root:project_root "foo.ml";
      Merlint.Context.path_under ~root:project_root "bar.ml";
    ]
  in
  let ctx =
    Merlint.Context.project ~config ~project_root ~analyze_set
      ~index:dummy_index ()
  in
  Alcotest.(check string)
    "project root" (Sys.getcwd ())
    (Merlint.Context.project_root_path ctx);
  Alcotest.(check (list string))
    "files to analyze"
    (List.map Merlint.Context.string_of_path analyze_set)
    (Merlint.Context.analyze_set ctx |> List.map Merlint.Context.string_of_path)

(* path_under accepts a relative path under a relative "." root (the project
   root the engine uses when invoked as "."), canonicalises it to an absolute
   path, and still rejects a path that escapes the root. *)
let test_path_under_relative_root () =
  let root = Merlint.Context.path "." in
  let p = Merlint.Context.path_under ~root "bottler/bin/cmd_build.ml" in
  Alcotest.(check string)
    "under-root path is canonical absolute"
    (Merlint.Context.string_of_path
       (Merlint.Context.path "bottler/bin/cmd_build.ml"))
    (Merlint.Context.string_of_path p);
  Alcotest.check_raises "escaping path rejected"
    (Fmt.kstr
       (fun msg -> Invalid_argument msg)
       "Path: %S escapes %S" "../escape.ml"
       (Merlint.Context.string_of_path root))
    (fun () -> ignore (Merlint.Context.path_under ~root "../escape.ml"))

let test_analysis_error () =
  let result =
    try raise (Merlint.Context.Analysis_error "test error")
    with Merlint.Context.Analysis_error msg -> msg
  in
  Alcotest.(check string) "error message" "test error" result

let test_cache_canonicalizes_keys () =
  Eio_main.run @@ fun _env ->
  let config = Merlint.Config.default in
  let project_root = Merlint.Context.path (Sys.getcwd ()) in
  let analyze_set =
    [ Merlint.Context.path_under ~root:project_root "foo.ml" ]
  in
  let created = ref 0 in
  let file_view filename =
    incr created;
    Merlint.File_view.v
      ~filename:(Merlint.Context.string_of_path filename)
      ~content:(lazy "")
      ~typedtree:(fun () -> Ok None)
      ()
  in
  let ctx =
    Merlint.Context.project ~config ~project_root ~analyze_set
      ~index:dummy_index ~file_view ()
  in
  let a =
    Merlint.Context.file_view ctx
      (Merlint.Context.path_under ~root:project_root "./foo.ml")
  in
  let b =
    Merlint.Context.file_view ctx
      (Merlint.Context.path_under ~root:project_root "foo.ml")
  in
  Alcotest.(check bool) "same cached view" true (a == b);
  Alcotest.(check int) "created once" 1 !created

(* Two fibres asking for one fresh path, the first yielding inside [make], read
   the path's typed tree once: the loser takes the winner's view. *)
let test_file_view_race_reads_once () =
  Eio_main.run @@ fun _env ->
  let project_root = Merlint.Context.path (Sys.getcwd ()) in
  let foo = Merlint.Context.path_under ~root:project_root "foo.ml" in
  let reads = ref 0 in
  let file_view filename =
    let view =
      Merlint.File_view.v
        ~filename:(Merlint.Context.string_of_path filename)
        ~content:(lazy "")
        ~typedtree:(fun () ->
          incr reads;
          Ok None)
        ()
    in
    Eio.Fiber.yield ();
    view
  in
  let ctx =
    Merlint.Context.project ~config:Merlint.Config.default ~project_root
      ~analyze_set:[ foo ]
      ~index:(lazy (failwith "no index"))
      ~file_view ()
  in
  let read () =
    Merlint.File_view.is_resolved (Merlint.Context.file_view ctx foo)
  in
  let _ = Eio.Fiber.pair read read in
  Alcotest.(check int) "typed tree reads" 1 !reads

(* A view holds its typed tree only while its file's rules run: the file's end
   lets it go, and so does the next file's end for a tree a rule asked of a
   file already done. *)
(* Two files, [a.ml] and [b.ml], whose views load an empty typedtree, and a
   reader forcing one view's tree. *)
let two_files () =
  let project_root = Merlint.Context.path (Sys.getcwd ()) in
  let a = Merlint.Context.path_under ~root:project_root "a.ml" in
  let b = Merlint.Context.path_under ~root:project_root "b.ml" in
  let tree =
    `Implementation
      {
        Ocaml_typing.Typedtree.str_items = [];
        str_type = [];
        str_final_env = Ocaml_typing.Env.empty;
      }
  in
  let file_view filename =
    Merlint.File_view.v
      ~filename:(Merlint.Context.string_of_path filename)
      ~content:(lazy "")
      ~typedtree:(fun () -> Ok (Some (tree, Merlin.Recorded)))
      ()
  in
  let ctx =
    Merlint.Context.project ~config:Merlint.Config.default ~project_root
      ~analyze_set:[ a; b ]
      ~index:(lazy (failwith "no index"))
      ~file_view ()
  in
  let read file =
    ignore (Merlint.File_view.typedtree (Merlint.Context.file_view ctx file))
  in
  (ctx, a, b, read)

let test_finished_files_hold_no_tree () =
  Eio_main.run @@ fun _env ->
  let ctx, a, b, read = two_files () in
  read a;
  read b;
  Alcotest.(check int) "both under way" 2 (Merlint.Context.trees_held ctx);
  Merlint.Context.finished ctx a;
  Alcotest.(check int) "a done" 1 (Merlint.Context.trees_held ctx);
  read a;
  Merlint.Context.finished ctx b;
  Alcotest.(check int) "b done, a read late" 0 (Merlint.Context.trees_held ctx)

(* A project rule's job reads the views of files it does not own; when the job
   ends their trees go, unless the file's own job is still under way. Without
   that, every view a project rule reads once the file jobs are done holds its
   tree until the run ends. *)
let test_jobs_hold_no_tree () =
  Eio_main.run @@ fun _env ->
  let ctx, a, b, read = two_files () in
  let held = Merlint.Context.trees_held in
  Merlint.Context.job ctx ~file:a (fun () -> read a);
  Merlint.Context.job ctx ~file:b (fun () ->
      read b;
      Merlint.Context.job ctx (fun () ->
          read a;
          read b;
          Alcotest.(check int) "project job under way" 2 (held ctx));
      Alcotest.(check int) "b's own job keeps b" 1 (held ctx));
  Alcotest.(check int) "file jobs done" 0 (held ctx);
  Merlint.Context.job ctx (fun () ->
      read a;
      read b);
  Alcotest.(check int) "project job done after the file jobs" 0 (held ctx)

let tests =
  [
    ("create_project", `Quick, test_create_project);
    ("path_under_relative_root", `Quick, test_path_under_relative_root);
    ("analysis_error", `Quick, test_analysis_error);
    ("file_view_cache_canonicalizes_keys", `Quick, test_cache_canonicalizes_keys);
    ("file_view_race_reads_once", `Quick, test_file_view_race_reads_once);
    ("finished_files_hold_no_tree", `Quick, test_finished_files_hold_no_tree);
    ("jobs_hold_no_tree", `Quick, test_jobs_hold_no_tree);
  ]

let suite = ("context", tests)
