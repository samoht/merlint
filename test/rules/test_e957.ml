(* The expressions are the forms of SPDX 2.3, Annex D: a simple expression,
   the [+] operator, [WITH] an exception, and compound expressions under [AND],
   [OR] and parentheses. *)

let ids = Alcotest.(list string)

let case name expr expected =
  Alcotest.test_case name `Quick (fun () ->
      Alcotest.check ids expr expected (Merlint.E957.identifiers expr))

let identifier_cases =
  [
    case "a simple expression" "ISC" [ "isc" ];
    case "the + operator" "GPL-2.0+" [ "gpl-2.0" ];
    case "an exception" "LGPL-2.1-only WITH OCaml-LGPL-linking-exception"
      [ "lgpl-2.1-only" ];
    case "a conjunction" "Apache-2.0 AND ISC" [ "apache-2.0"; "isc" ];
    case "parentheses" "(MIT OR Apache-2.0) AND ISC"
      [ "mit"; "apache-2.0"; "isc" ];
  ]

let suite =
  let code, cases = Test_helpers.fixture_suite Merlint.E957.rule in
  (code, cases @ identifier_cases)
