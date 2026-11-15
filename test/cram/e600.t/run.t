Test bad example - should find test exports module name:
Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E600 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (2 total issues)
    [E600] Test Module Convention (2 issues)
    Enforces proper test organization: (1) Test executables (test.ml) should use
    test suites from test modules (e.g., Test_user.suite) rather than defining
    their own test lists directly. (2) Test module interfaces (test_*.mli) should
    export 'suite' and may export additional '<name>_suite' values, all with type
    'string * unit Alcotest.test_case list'. Other exports are rejected. (3)
    Alcotest.run should only appear in test.ml, not in individual test_*.ml
    modules.
    - bad/test.ml:1:0: Test file should use test module suites (e.g., Test_user.suite) instead of defining its own test list
    - bad/test_user.mli:1:0: Test module interface should only export correctly typed 'suite' or '<name>_suite' values (string * unit Alcotest.test_case list)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬──────────────────────────────╮
  │ Category     │ Issues                       │
  ├──────────────┼──────────────────────────────┤
  │ Test Quality │ 2 (2 test module convention) │
  ╰──────────────┴──────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E600` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - should find no issues:
Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E600 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 3 files
  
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

Test named suite exports must have the expected type:
  $ (cd bad_named_suite && dune build @check)

  $ merlint --build -r E600 bad_named_suite/
  Dune root: $TESTCASE_ROOT/bad_named_suite/
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (1 total issues)
    [E600] Test Module Convention (1 issue)
    Enforces proper test organization: (1) Test executables (test.ml) should use
    test suites from test modules (e.g., Test_user.suite) rather than defining
    their own test lists directly. (2) Test module interfaces (test_*.mli) should
    export 'suite' and may export additional '<name>_suite' values, all with type
    'string * unit Alcotest.test_case list'. Other exports are rejected. (3)
    Alcotest.run should only appear in test.ml, not in individual test_*.ml
    modules.
    - bad_named_suite/test_user.mli:1:0: Test module interface should only export correctly typed 'suite' or '<name>_suite' values (string * unit Alcotest.test_case list)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬──────────────────────────────╮
  │ Category     │ Issues                       │
  ├──────────────┼──────────────────────────────┤
  │ Test Quality │ 1 (1 test module convention) │
  ╰──────────────┴──────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E600` for the rule's description, hint, and good/bad examples.
  [1]

Dune names identify executable entry points, while their helper modules retain
E600's interface requirement:
  $ (cd entries && dune build @check)

  $ merlint --build -r E600 entries/
  Dune root: $TESTCASE_ROOT/entries/
  Running merlint analysis...
  
  Analyzing 4 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (1 total issues)
    [E600] Test Module Convention (1 issue)
    Enforces proper test organization: (1) Test executables (test.ml) should use
    test suites from test modules (e.g., Test_user.suite) rather than defining
    their own test lists directly. (2) Test module interfaces (test_*.mli) should
    export 'suite' and may export additional '<name>_suite' values, all with type
    'string * unit Alcotest.test_case list'. Other exports are rejected. (3)
    Alcotest.run should only appear in test.ml, not in individual test_*.ml
    modules.
    - entries/test_helper.ml:1:0: Test module entries/test_helper.ml is missing interface file entries/test_helper.mli
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬──────────────────────────────╮
  │ Category     │ Issues                       │
  ├──────────────┼──────────────────────────────┤
  │ Test Quality │ 1 (1 test module convention) │
  ╰──────────────┴──────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E600` for the rule's description, hint, and good/bad examples.
  [1]
