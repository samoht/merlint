let test_case () = ()

let suite = ("user", [ Alcotest.test_case "case" `Quick test_case ])

let genesis_recovery_suite =
  ("wrong input", [ Alcotest.test_case "case" `Quick (fun (_ : string) -> ()) ])
