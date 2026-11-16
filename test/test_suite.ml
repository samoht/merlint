(** Spec for {!Merlint.Suite.missing_references}: an unresolved runner answers
    no absence claims. Reading "cannot see the references" as "references
    nothing" made E615 flag every test module whenever the runner's typedtree
    was stale -- for example mid-build under a concurrent dune. *)

let empty_implementation () =
  Merlint.Fact.Facts { source = ""; imports = []; tree = Implementation [] }

let with_eio f = Eio_main.run @@ fun _env -> f ()

let unresolved_answers_no_absence () =
  with_eio @@ fun () ->
  let view =
    Merlint.File_view.v ~filename:"test.ml"
      ~content:(lazy "")
      ~facts:(fun () -> Merlint.Fact.Unusable Absent)
      ()
  in
  Alcotest.(check (list string))
    "no facts, no claims" []
    (Merlint.Suite.missing_references view [ "Test_foo"; "Test_bar" ])

let an_empty_runner_misses_everything () =
  with_eio @@ fun () ->
  let view =
    Merlint.File_view.v ~filename:"test.ml"
      ~content:(lazy "")
      ~facts:empty_implementation ()
  in
  Alcotest.(check (list string))
    "resolved and silent: all missing" [ "Test_foo"; "Test_bar" ]
    (Merlint.Suite.missing_references view [ "Test_foo"; "Test_bar" ])

let suite =
  ( "suite",
    [
      Alcotest.test_case "unresolved answers no absence" `Quick
        unresolved_answers_no_absence;
      Alcotest.test_case "an empty runner misses everything" `Quick
        an_empty_runner_misses_everything;
    ] )
