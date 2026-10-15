let test_category_name () =
  let categories =
    [
      Merlint.Rule.Complexity;
      Merlint.Rule.Security_safety;
      Merlint.Rule.Style_modernization;
      Merlint.Rule.Naming_conventions;
      Merlint.Rule.Documentation;
      Merlint.Rule.Project_structure;
      Merlint.Rule.Testing;
    ]
  in
  List.iter
    (fun cat ->
      let name = Merlint.Rule.category_name cat in
      Alcotest.(check bool) "has name" true (String.length name > 0))
    categories

let test_accessors () =
  let rules = Merlint.Data.all_rules in
  match rules with
  | [] -> Alcotest.fail "No rules found"
  | rule :: _ ->
      let code = Merlint.Rule.code rule in
      let title = Merlint.Rule.title rule in
      let hint = Merlint.Rule.hint rule in
      let category = Merlint.Rule.category rule in
      Alcotest.(check bool) "code not empty" true (String.length code > 0);
      Alcotest.(check bool) "title not empty" true (String.length title > 0);
      Alcotest.(check bool) "hint not empty" true (String.length hint > 0);
      let _ = Merlint.Rule.category_name category in
      ()

let test_issue_creation () =
  (* Test creating issues - Issue is internal to Rule module *)
  let loc =
    Merlint.Location.v ~file:"test.ml" ~start_line:1 ~start_col:0 ~end_line:1
      ~end_col:10
  in
  (* We can't create issues directly, but we can test location creation *)
  Alcotest.(check bool) "location created" true (Merlint.Location.equal loc loc)

let test_run_result () =
  (* Test Run.result functions *)
  match Merlint.Data.all_rules with
  | [] -> Alcotest.fail "No rules found"
  | rule :: _ ->
      (* We can't easily create a Run.result without running a rule,
         so just test that the types exist *)
      let _ = Merlint.Rule.code rule in
      ()

(* A rule whose units each read their own file: a run about one file of a
   project of seven runs the rule over that file's unit alone, and a run about
   every file runs it over all seven. *)
let test_project_files_scoped () =
  let root = Merlint.Context.path (Sys.getcwd ()) in
  let files =
    List.init 7 (fun i ->
        Fmt.kstr (Merlint.Context.path_under ~root) "m%d.ml" i)
  in
  let rule =
    Merlint.Rule.v ~code:"E999" ~title:"t" ~category:Merlint.Rule.Testing
      ~hint:"h" ~pp:Fmt.string
      (Merlint.Rule.Project_files
         {
           enumerate = (fun _ -> files);
           files = (fun f -> [ f ]);
           check = (fun _ _ -> []);
         })
  in
  let jobs analyze_set =
    let ctx =
      Merlint.Context.project ~config:Merlint.Config.default ~project_root:root
        ~analyze_set
        ~index:(lazy (failwith "Project_index not built in tests"))
        ()
    in
    List.length (Merlint.Rule.Run.project_jobs rule ctx)
  in
  Alcotest.(check int) "one touched file" 1 (jobs [ List.nth files 3 ]);
  Alcotest.(check int) "every file" 7 (jobs files)

(* A rule whose units are stanzas, each reading the trees of its own files: a
   run about one file of a project of seven files in three stanzas runs the rule
   over the one stanza that compiles it. *)
let test_project_files_stanza_scoped () =
  let root = Merlint.Context.path (Sys.getcwd ()) in
  let file i = Fmt.kstr (Merlint.Context.path_under ~root) "m%d.ml" i in
  let stanzas = [ [ 0; 1 ]; [ 2; 3; 4 ]; [ 5; 6 ] ] in
  let rule =
    Merlint.Rule.v ~code:"E999" ~title:"t" ~category:Merlint.Rule.Testing
      ~hint:"h" ~pp:Fmt.string
      (Merlint.Rule.Project_files
         {
           enumerate = (fun _ -> stanzas);
           files = List.map file;
           check =
             (fun _ stanza ->
               List.map (fun i -> Merlint.Issue.v (string_of_int i)) stanza);
         })
  in
  let checked analyze_set =
    let ctx =
      Merlint.Context.project ~config:Merlint.Config.default ~project_root:root
        ~analyze_set
        ~index:(lazy (failwith "Project_index not built in tests"))
        ()
    in
    List.length (Merlint.Rule.Run.project rule ctx)
  in
  Alcotest.(check int) "the stanza of m3" 3 (checked [ file 3 ]);
  Alcotest.(check int) "the stanzas of m1 and m5" 4 (checked [ file 1; file 5 ]);
  Alcotest.(check int) "every stanza" 7 (checked (List.init 7 file))

let tests =
  [
    ("project_files_scoped", `Quick, test_project_files_scoped);
    ("project_files_stanza_scoped", `Quick, test_project_files_stanza_scoped);
    ("category_name", `Quick, test_category_name);
    ("accessors", `Quick, test_accessors);
    ("issue_creation", `Quick, test_issue_creation);
    ("run_result", `Quick, test_run_result);
  ]

let suite = ("rule", tests)
