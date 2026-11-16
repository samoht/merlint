let test_longident_helpers () =
  let lid = Merlint.Fact.Longident.Dot (Name "Fmt", "str") in
  Alcotest.(check (list string))
    "parts" [ "Fmt"; "str" ]
    (Merlint.Query.Longident.parts lid);
  Alcotest.(check bool)
    "ends with" true
    (Merlint.Query.Longident.ends_with lid [ "Fmt"; "str" ])

let suite = ("query", [ ("longident_helpers", `Quick, test_longident_helpers) ])
