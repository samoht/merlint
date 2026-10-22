A fuzz runner reads no file but its input: a rule that runs it depends on
executables and its corpus only. E728 names each other file such a rule
declares, which the runner would read at run time.

  $ merlint -r E728 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 2 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (2 total issues)
    [E728] Fuzz Runner Reads A File (2 issues)
    A fuzz runner reads no file but the input it is given: AFL and crow run it
    from the workspace root, out of a build that holds the executable alone, and
    its seeds are written by a copy of it in an empty directory. A rule that runs
    it may depend on executables and on its corpus or input directory only. Build
    a fixture's bytes into the runner with an eio-fs-crunch rule and read them
    with Eio_fs.Crunch.find.
    - bad/fuzz/dune:1:0: bad/fuzz/dune: the @fuzz rule depends on ../test/seed.bin, which its fuzz runner reads at run time. AFL and crow run the runner from the workspace root, out of a build that holds it alone, so it fails there. Build the bytes into the runner (eio-fs-crunch) and drop the dependency.
    - bad/fuzz/dune:1:0: bad/fuzz/dune: the @runtest rule depends on (source_tree ../test/traces), which its fuzz runner reads at run time. AFL and crow run the runner from the workspace root, out of a build that holds it alone, so it fails there. Build the bytes into the runner (eio-fs-crunch) and drop the dependency.
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────────────────╮
  │ Category     │ Issues                         │
  ├──────────────┼────────────────────────────────┤
  │ Test Quality │ 2 (2 fuzz runner reads a file) │
  ╰──────────────┴────────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E728` for the rule's description, hint, and good/bad examples.
  [1]

  $ merlint -r E728 good/
  Dune root: $TESTCASE_ROOT/good/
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
