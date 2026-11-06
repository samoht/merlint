Test bad example - test/cases/dune loads the rules test.exe prints with a
dynamic_include, so dune builds and runs test.exe as it loads test/cases:
  $ (cd bad && dune build @check)

  $ merlint --build -r E528 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E528] Rules Loaded by Running a Private Executable (1 issue)
    dune builds the FILE of a (dynamic_include FILE) as it loads the directory's
    rules, and an opam install, dune build -p PKG @install, loads every directory
    of the package with none of the libraries only its tests link. A FILE printed
    by an executable no stanza installs makes the install build and run that
    executable. Commit the printed rules as dune.inc beside an (include dune.inc),
    print them into a build target, and compare the two with (rule (aliases
    runtest check) (package PKG) (action (diff DIR/dune.inc FILE))), which dune
    promote updates, as nox-dune.cases documents.
    - bad/test/cases/dune:1:0: bad/test/cases/dune reads its rules from (dynamic_include ../cases.inc), which bad/test/test.exe prints: dune builds and runs bad/test/test.exe whenever it loads bad/test/cases/, so dune build -p PKG @install needs every library it links
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────────────────╮
  │ Category          │ Issues                                             │
  ├───────────────────┼────────────────────────────────────────────────────┤
  │ Project Structure │ 1 (1 rules loaded by running a private executable) │
  ╰───────────────────┴────────────────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E528` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - test/cases/dune includes the committed copy of the rules
test.exe prints, and gen/dune loads with a dynamic_include a file that a rule
makes with cat, which runs no executable of the tree:
  $ (cd good && dune build @check)

  $ merlint --build -r E528 good/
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
