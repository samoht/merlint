Build fixture project:
  $ dune build @check

Each way of discarding a result is flagged: ignore, |> ignore, ignore @@, a
let-bound wildcard and an underscore-prefixed name:
  $ merlint --build -r E107 bad.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (5 total issues)
    [E107] Discarded result (5 issues)
    Discarding a result with ignore or a wildcard binding drops its Error: the
    failure it reports is lost and the program goes on as if the call had
    succeeded. Handle the Error, return it, or raise it. Where both outcomes are
    acceptable, as in a fuzz test that only asks a parser not to raise, say so
    with a match that names both: [match f x with Ok _ | Error _ -> ()].
    - bad.ml:4:21: A result is discarded by ignore: its Error is dropped
    - bad.ml:5:27: A result is discarded by ignore: its Error is dropped
    - bad.ml:6:29: A result is discarded by ignore: its Error is dropped
    - bad.ml:7:27: A result is discarded by let _ =: its Error is dropped
    - bad.ml:8:27: A result is discarded by let _written =: its Error is dropped
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────────╮
  │ Category     │ Issues                 │
  ├──────────────┼────────────────────────┤
  │ Code Quality │ 5 (5 discarded result) │
  ╰──────────────┴────────────────────────╯
  
  
  Summary: ✗ 5 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E107` for the rule's description, hint, and good/bad examples.
  [1]

A result that is matched, returned or raised passes, and so does an ignored
value of another type:
  $ merlint --build -r E107 good.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!
