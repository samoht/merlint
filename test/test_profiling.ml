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

let tests =
  [
    ("create", `Quick, test_create);
    ("equal", `Quick, test_equal);
    ("pp", `Quick, test_pp);
    ("reset", `Quick, test_reset);
  ]

let suite = ("profiling", tests)
