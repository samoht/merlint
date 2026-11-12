An mdx stanza checks documentation. One below a test/ directory fires; a
README's stanza at the package root and a test/ directory holding a test
stanza alone do not.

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
    [E963] Mdx stanza in a test tree (1 issue)
    An mdx stanza checks the examples of a README or an interface. A page below
    test/ that mdx compiles, a typing page, a runtime contract or a corpus of
    mutants, is a test written as prose, and each stanza links a bytecode
    generator of its own. What it checks of a pure core becomes unit cases in the
    package's test suite, what it checks of a command line becomes cram pages, and
    the stanza goes.
    - bad/a/test/sig/dune:1:0: bad/a/test/sig/dune declares an mdx stanza in a test tree. mdx checks documentation, a README's or an interface's examples. Turn what its pages check into unit cases over the pure core, or cram pages for a command line's surface, and delete the stanza and its pages.
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬─────────────────────────────────╮
  │ Category     │ Issues                          │
  ├──────────────┼─────────────────────────────────┤
  │ Test Quality │ 1 (1 mdx stanza in a test tree) │
  ╰──────────────┴─────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E963` for the rule's description, hint, and good/bad examples.
  [1]

  $ merlint -r E963 good/
  Dune root: $TESTCASE_ROOT/good/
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
