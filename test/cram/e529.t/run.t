Test bad example - a cram page named after the alias @check:
  $ merlint -r E529 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E529] Cram page named after a whole-tree alias (1 issue)
    Dune attaches a cram page to the alias of its own name, so a page named
    check.t runs on every dune build @check, the compile-only alias, and one named
    lint.t, fmt.t, doc.t or runtest.t on every build of that alias. Name the page
    after what it tests, as pkg-check.t for the check subcommand of pkg.
    - pkg/test/cram/check.t:1:0: pkg/test/cram/check.t joins the alias @check
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────────────╮
  │ Category          │ Issues                                         │
  ├───────────────────┼────────────────────────────────────────────────┤
  │ Project Structure │ 1 (1 cram page named after a whole-tree alias) │
  ╰───────────────────┴────────────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E529` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - a cram page named after what it tests:
  $ merlint -r E529 good/
  Dune root: $TESTCASE_ROOT/good/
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
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!
