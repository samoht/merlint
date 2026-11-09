A test page that prints a value's type pins an interface, and E963 requires
it below a test/typing/ tree. A page outside such a tree fires; a README
printing the same type is no test page.

  $ merlint -r E963 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (1 total issues)
    [E963] Typing page outside test/typing (1 issue)
    A test page that prints a value's type ('# M.f;;' answered by '- : ...') pins
    an interface. A package keeps such pages below its test/typing/, so one alias,
    that tree's recursive runtest, builds every page that pins one of its
    interfaces, and nothing else.
    - bad/a/test/sig/sig.md:4:0: bad/a/test/sig/sig.md prints a type (# List.length;;) outside a test/typing/ tree, so no alias names it among the pages that pin an interface. Move the page below the package's test/typing/.
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬───────────────────────────────────────╮
  │ Category     │ Issues                                │
  ├──────────────┼───────────────────────────────────────┤
  │ Test Quality │ 1 (1 typing page outside test/typing) │
  ╰──────────────┴───────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E963` for the rule's description, hint, and good/bad examples.
  [1]

  $ merlint -r E963 good/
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
