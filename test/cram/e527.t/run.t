Bad example: a rule writes a module from the paths of two programs it does
not run, %{exe:...} and %{bin:...}, so each compile of the module, @check's
among them, builds and links both first:

Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E527 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 2 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (2 total issues)
    [E527] Generated module waits for a program it does not run (2 issues)
    %{bin:NAME} and %{exe:PATH} make the program a dependency of the rule that
    names them, so a module written from its path cannot compile before the
    program is built and linked, natively: dune build @check of the directory,
    which runs nothing, builds it. Write the path the build lays out instead
    ("../../bin/main.exe") and depend on the program in the rules that run it (a
    test's or a cram's (deps ...)).
    - bad/test/dune:1:0: bad/test/dune writes paths.ml from a rule that names %{bin:tool} without running it, so every compile of the module waits for that program's build and link
    - bad/test/dune:1:0: bad/test/dune writes paths.ml from a rule that names %{exe:../bin/tool.exe} without running it, so every compile of the module waits for that program's build and link
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────────────────────╮
  │ Category          │ Issues                                                 │
  ├───────────────────┼────────────────────────────────────────────────────────┤
  │ Project Structure │ 2 (2 generated module waits for a program it does not  │
  │                   │ run)                                                   │
  ╰───────────────────┴────────────────────────────────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E527` for the rule's description, hint, and good/bad examples.
  [1]

Good example: the module holds the path the build lays out, the test that
runs the program depends on it, and a rule that runs a program to write a
module is that rule's own work:

Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E527 good/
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
