An mdx stanza takes no alias of its own, so a page is compiled only by its
directory's runtest, and a check that compiles pages by that runtest runs a
test there too unless the directory holds its pages alone. E964 names an mdx
stanza beside another runtest producer. A page directory beside the test is
clean.

  $ merlint -r E964 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (1 total issues)
    [E964] Mdx page beside a test (1 issue)
    An mdx stanza takes no alias of its own: a page is compiled only by its
    directory's runtest, so a check that compiles pages builds the runtest of each
    directory that holds its pages alone, and runs no test there. A page beside a
    test, a runtest rule, inline tests, a dynamic include or a cram page goes to a
    directory of its own.
    - bad/a/test/dune:1:0: bad/a/test/dune declares an mdx stanza beside another runtest producer (a test, a runtest rule or alias, inline tests, a dynamic include or a cram page), so its directory's runtest, the one alias that compiles its pages, runs a test too. Move the mdx stanza and its pages to a directory of their own.
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬──────────────────────────────╮
  │ Category     │ Issues                       │
  ├──────────────┼──────────────────────────────┤
  │ Test Quality │ 1 (1 mdx page beside a test) │
  ╰──────────────┴──────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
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
