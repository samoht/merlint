Files inside a (vendored_dirs ...) declaration must never be analysed.
The root dune file marks [ext/] as vendored; the bait file [ext/ext_lib.ml]
would otherwise trip E105 (catch-all handler), E300 (variant naming), E505
(missing mli), and others, and the bait [ext/dune] names a redundant
(modules ...) field that the dune-file rule E523 reports. A clean run proves
merlint honours the dune boundary for file rules and project rules alike.

The rule count is normalised so adding a rule elsewhere does not break this test.

  $ merlint --build . | sed -E 's/applied [0-9]+ rules/applied N rules/'
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied N rules)
  ✓ All checks passed!



Passing --include-vendored opts the vendored subtree back in: the bait file now
enters the analysis set (the default run above analysed none).

  $ merlint --build --include-vendored . 2>/dev/null | grep Analyzing
  Analyzing 1 files

The dune-file rules come back with the flag too: E523 reports the vendored
[ext/dune].

  $ merlint --build --include-vendored . 2>/dev/null | grep -F 'ext/dune:'
    - ext/dune:1:0: ext/dune has a single stanza with a redundant (modules ...) field; drop it and let dune auto-discover the .ml files
