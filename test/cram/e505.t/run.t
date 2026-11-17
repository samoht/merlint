Build fixture project:
  $ dune build @check

Test bad example - should find missing interface file:
  $ merlint --build -r E505 bad.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E505] Missing MLI File (1 issue)
    Library modules should have corresponding .mli files for proper encapsulation
    and API documentation. Create interface files to hide implementation details
    and provide a clean API.
    - bad.ml:1:0: Library module bad.ml is missing interface file bad.mli
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────╮
  │ Category          │ Issues                 │
  ├───────────────────┼────────────────────────┤
  │ Project Structure │ 1 (1 missing mli file) │
  ╰───────────────────┴────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E505` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - should find no issues:
  $ merlint --build -r E505 good.ml good.mli
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 2 files
  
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

Test interface definition file - should not require .mli:
  $ merlint --build -r E505 test_intf.ml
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

Dune's explicit module sets own the sources in a mixed directory: the
runner and benchmark need no interface, but the fixture's Missing does.
A distinct library-owned Bench still needs its interface.

  $ merlint --build -r E505 mixed/
  Dune root: $TESTCASE_ROOT
  Running merlint analysis...
  
  Analyzing 10 files
  
  Not in this build (type rules not run):
    mixed/disabled.ml  disabled stanza
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (3 total issues)
    [E505] Missing MLI File (3 issues)
    Library modules should have corresponding .mli files for proper encapsulation
    and API documentation. Create interface files to hide implementation details
    and provide a clean API.
    - mixed/missing.ml:1:0: Library module mixed/missing.ml is missing interface file mixed/missing.mli
    - mixed/ordinary/contract.ml:1:0: Library module mixed/ordinary/contract.ml is missing interface file mixed/ordinary/contract.mli
    - mixed/runtime/bench.ml:1:0: Library module mixed/runtime/bench.ml is missing interface file mixed/runtime/bench.mli
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────╮
  │ Category          │ Issues                 │
  ├───────────────────┼────────────────────────┤
  │ Project Structure │ 3 (3 missing mli file) │
  ╰───────────────────┴────────────────────────╯
  
  
  Summary: ✗ 3 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E505` for the rule's description, hint, and good/bad examples.
  [1]

An unbuilt file-scoped scan uses the same exact source ownership.

  $ mkdir unbuilt
  $ cp mixed/dune-project mixed/mixed.opam unbuilt/
  $ printf '(library (name missing) (modules missing))\n' > unbuilt/dune
  $ cp mixed/missing.ml unbuilt/
  $ merlint -r E505 unbuilt/missing.ml
  Dune root: $TESTCASE_ROOT
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E505] Missing MLI File (1 issue)
    Library modules should have corresponding .mli files for proper encapsulation
    and API documentation. Create interface files to hide implementation details
    and provide a clean API.
    - unbuilt/missing.ml:1:0: Library module unbuilt/missing.ml is missing interface file unbuilt/missing.mli
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────╮
  │ Category          │ Issues                 │
  ├───────────────────┼────────────────────────┤
  │ Project Structure │ 1 (1 missing mli file) │
  ╰───────────────────┴────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E505` for the rule's description, hint, and good/bad examples.
  [1]
  $ test ! -e unbuilt/_build
