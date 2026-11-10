An mdx stanza takes no alias of its own, so a page is compiled only by its
directory's runtest, and a check that compiles pages by that runtest runs a
test there too unless the directory holds its pages alone. E964 names an mdx
stanza beside another runtest producer, and a test or executable stanza whose
condition is statically false, which nothing compiles. A page directory beside
the test is clean.

  $ merlint -r E964 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 2 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (2 total issues)
    [E964] Test target no check compiles (2 issues)
    An mdx stanza takes no alias of its own: a page is compiled only by its
    directory's runtest, so a check that compiles pages builds the runtest of each
    directory that holds its pages alone, and runs no test there. A page beside a
    test, a runtest rule, inline tests, a dynamic include or a cram page goes to a
    directory of its own. A test or executable stanza whose enabled_if or build_if
    is statically false is compiled by nothing.
    - bad/a/test/dune:1:0: bad/a/test/dune declares an mdx stanza beside another runtest producer (a test, a runtest rule or alias, inline tests, a dynamic include or a cram page), so its directory's runtest, the one alias that compiles its pages, runs a test too. Move the mdx stanza and its pages to a directory of their own.
    - bad/b/bench/dune:1:0: bad/b/bench/dune declares gen with a condition that is statically false, so no build compiles it. Delete it, or make it build.
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬─────────────────────────────────────╮
  │ Category     │ Issues                              │
  ├──────────────┼─────────────────────────────────────┤
  │ Test Quality │ 2 (2 test target no check compiles) │
  ╰──────────────┴─────────────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E964` for the rule's description, hint, and good/bad examples.
  [1]

  $ merlint -r E964 good/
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
