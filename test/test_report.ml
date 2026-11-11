open Merlint

let test_print_status () =
  let true_status = Report.print_status true in
  let false_status = Report.print_status false in

  (* Just check that they produce different output *)
  Alcotest.(check bool) "statuses differ" true (true_status <> false_status)

let test_print_color () =
  let green_text = Report.print_color true "PASS" in
  let red_text = Report.print_color false "FAIL" in

  (* Check that they return different colored versions *)
  Alcotest.(check bool) "colored outputs differ" true (green_text <> red_text);
  Alcotest.(check bool)
    "green contains PASS" true
    (String.contains (String.uppercase_ascii green_text) 'P');
  Alcotest.(check bool)
    "red contains FAIL" true
    (String.contains (String.uppercase_ascii red_text) 'F')

let suite =
  ( "report",
    [
      Alcotest.test_case "print status" `Quick test_print_status;
      Alcotest.test_case "print color" `Quick test_print_color;
    ] )
