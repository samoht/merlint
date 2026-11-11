let lines () =
  let check name expected content =
    Alcotest.(check int) name expected (Merlint.E015.lines content)
  in
  check "empty" 0 "";
  check "one line, no newline" 1 "a";
  check "one line" 1 "a\n";
  check "last line without its newline" 2 "a\nb";
  check "blank lines count" 3 "a\n\n\n"

let suite =
  let name, cases = Test_helpers.fixture_suite Merlint.E015.rule in
  (name, cases @ [ Alcotest.test_case "lines counts as wc -l" `Quick lines ])
