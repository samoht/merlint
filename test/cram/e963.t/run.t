A test page that prints a value's type pins an interface, and E963 requires
it below a test/typing/ tree whose dune attaches the subtree's runtest to
@check. A page outside such a tree fires, as does one under a test/typing/
that attaches nothing; a README printing the same type is no test page.

  $ merlint -r E963 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (2 total issues)
    [E963] Typing page outside @check (2 issues)
    A test page that prints a value's type ('# M.f;;' answered by '- : ...') pins
    an interface: a change to it must fail the build's check, not only its tests,
    which run later. Dune runs an mdx page under @runtest alone, so a package
    keeps such pages below its test/typing/, whose dune attaches the whole subtree
    to @check with (rule (alias check) (deps (alias_rec runtest)) (action
    (progn))).
    - bad/a/test/sig/sig.md:4:0: bad/a/test/sig/sig.md prints a type (# List.length;;) outside a test/typing/ tree: no @check runs it, so a change to that type passes a build's check. Move the page below the package's test/typing/.
    - bad/b/test/typing/sig.md:4:0: bad/b/test/typing/sig.md prints a type (# List.length;;) under a test/typing/ tree whose bad/b/test/typing/dune attaches no (alias_rec runtest) to @check, so a change to that type passes a build's check.
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬──────────────────────────────────╮
  │ Category     │ Issues                           │
  ├──────────────┼──────────────────────────────────┤
  │ Test Quality │ 2 (2 typing page outside @check) │
  ╰──────────────┴──────────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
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
