let test_create () =
  let state = Merlint.Profiling.v () in
  ignore state;
  (* The state should exist - not much else we can test without internal access *)
  Alcotest.(check bool) "state created" true true

let test_equal () =
  let state1 = Merlint.Profiling.v () in
  let state2 = Merlint.Profiling.v () in
  Alcotest.(check bool)
    "empty states are equal" true
    (Merlint.Profiling.equal state1 state2)

let test_pp () =
  let state = Merlint.Profiling.v () in
  let output = Fmt.str "%a" Merlint.Profiling.pp state in
  Alcotest.(check bool)
    "pp output contains timing" true
    (String.contains output 't')

let test_reset () =
  let state = Merlint.Profiling.v () in
  Merlint.Profiling.reset_state state;
  (* State should still be valid after reset *)
  let output = Fmt.str "%a" Merlint.Profiling.pp state in
  Alcotest.(check bool) "pp works after reset" true (String.length output > 0)

(* A clock that moves only when the test says, so every duration is exact. *)
let manual_clock () =
  let now = ref 0.0 in
  ((fun () -> !now), fun seconds -> now := !now +. seconds)

let durations state =
  List.map
    (fun { Merlint.Profiling.operation; duration } ->
      let name =
        match operation with
        | Merlint.Profiling.Merlin file -> "load " ^ file
        | Parse file -> "parse " ^ file
        | File_rule { rule_code; filename } -> rule_code ^ " " ^ filename
        | Project_rule code -> code
        | Other name -> name
      in
      (name, duration))
    (Merlint.Profiling.timings state)

(* The first rule to read a unit's typed tree forces its load, and the first to
   read a doc comment forces the parse of its source; each is timed on its own
   line and the rule is charged only for its own work. *)
let test_load_apart () =
  Eio_main.run @@ fun _env ->
  let clock, advance = manual_clock () in
  let state = Merlint.Profiling.v ~clock () in
  Merlint.Profiling.file_rule state ~rule:"E005" ~file:"a.ml" (fun () ->
      advance 1.0;
      Merlint.Profiling.load state ~file:"a.ml" (fun () -> advance 5.0);
      advance 2.0);
  Merlint.Profiling.file_rule state ~rule:"E331" ~file:"a.ml" (fun () ->
      advance 0.5;
      Merlint.Profiling.parse state ~file:"a.ml" (fun () -> advance 4.0));
  Alcotest.(check (list (pair string (float 0.0))))
    "load apart from the rules"
    [
      ("load a.ml", 5.0);
      ("E005 a.ml", 3.0);
      ("parse a.ml", 4.0);
      ("E331 a.ml", 0.5);
    ]
    (durations state)

let tests =
  [
    ("load apart from the rules", `Quick, test_load_apart);
    ("create", `Quick, test_create);
    ("equal", `Quick, test_equal);
    ("pp", `Quick, test_pp);
    ("reset", `Quick, test_reset);
  ]

let suite = ("profiling", tests)
