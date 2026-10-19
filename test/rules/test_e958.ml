(* What a script is kept by: a cram page's directory, an interop oracle, a
   Python package above it. *)
let tracked = [ "sdk/pyproject.toml"; "tools/requirements.txt" ]
let mem f = List.mem f tracked

let kept name rel expected =
  Alcotest.test_case name `Quick (fun () ->
      Alcotest.(check bool) rel expected (Merlint.Script.kept ~tracked:mem rel))

let kept_cases =
  [
    kept "a cram page's fixture" "pkg/test/cram/page.t/helper.sh" true;
    kept "an interop oracle's generator"
      "pkg/test/interop/oracle/scripts/generate.py" true;
    kept "a module of a Python package" "sdk/src/client/__init__.py" true;
    kept "a script beside requirements.txt" "tools/payload.py" true;
    kept "a tool" "scripts/gate.sh" false;
    kept "a file whose name ends in .t" "scripts/page.t" false;
    kept "a directory named like an oracle's parent" "pkg/test/scripts/gen.py"
      false;
  ]

let suite =
  let code, cases = Test_helpers.fixture_suite Merlint.E958.rule in
  (code, cases @ kept_cases)
