An unqualified module-artifact lookup is ambiguous when separate declarations
both own Shared. Direct executable builds can use separate object directories;
this check alias specifically requests the module artifact.

  $ dune build --root bad @check > ownership.txt 2>&1
  [1]

E620 answers the ownership question directly from the source declarations,
including projects Dune cannot compile because of that conflict:

  $ merlint -r E620 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 4 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (1 total issues)
    [E620] Conflicting Test Stanza Ownership (1 issue)
    Separate test declarations that share modules make unqualified module artifact
    lookups ambiguous, and duplicate executable targets conflict. Use disjoint
    module sets for independent process tests; targets within one grouped tests
    declaration may share modules.
    - bad/test/dune:1:0: Test declarations 'test' and 'test_extra' claim the same modules: shared
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬─────────────────────────────────────────╮
  │ Category     │ Issues                                  │
  ├──────────────┼─────────────────────────────────────────┤
  │ Test Quality │ 1 (1 conflicting test stanza ownership) │
  ╰──────────────┴─────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E620` for the rule's description, hint, and good/bad examples.
  [1]

Build and execute the valid native fixtures. The independent processes retain
exact command-line arguments, accepted exits, and adjacent golden output; the
single grouped declaration intentionally shares its helper. The existing
copy_files fixture still compiles the same source in distinct directories.

  $ dune build --root good @check > good-build.txt 2>&1
  $ dune runtest --root good > native-tests.txt 2>&1
  $ merlint --build -r E620 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 8 files
  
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
