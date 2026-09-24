Build fixture project:
  $ dune build @check

A deeply nested local function is reported at its own binding:
  $ merlint --build -r E010 local_nested.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (1 total issues)
    [E010] Deep Nesting (1 issue)
    This issue means your code has too many nested conditions making it hard to
    follow. Fix it by extracting nested logic into helper functions, using early
    returns to reduce nesting, or combining conditions when appropriate. Aim for
    maximum nesting depth of 4.
    - local_nested.ml:2:2: Function 'wait' has nesting depth of 5 (threshold: 4)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────╮
  │ Category     │ Issues             │
  ├──────────────┼────────────────────┤
  │ Code Quality │ 1 (1 deep nesting) │
  ╰──────────────┴────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E010` for the rule's description, hint, and good/bad examples.
  [1]

A deeply nested callback and its containing call path are reported:
  $ merlint --build -r E010 anonymous_nested.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (2 total issues)
    [E010] Deep Nesting (2 issues)
    This issue means your code has too many nested conditions making it hard to
    follow. Fix it by extracting nested logic into helper functions, using early
    returns to reduce nesting, or combining conditions when appropriate. Aim for
    maximum nesting depth of 4.
    - anonymous_nested.ml:1:0: Function 'supervise' has nesting depth of 5 (threshold: 4)
    - anonymous_nested.ml:3:4: Function '<anonymous>' has nesting depth of 5 (threshold: 4)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────╮
  │ Category     │ Issues             │
  ├──────────────┼────────────────────┤
  │ Code Quality │ 2 (2 deep nesting) │
  ╰──────────────┴────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E010` for the rule's description, hint, and good/bad examples.
  [1]

A function nested in a functor body is reported at its own location:
  $ merlint --build -r E010 functor_body.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (1 total issues)
    [E010] Deep Nesting (1 issue)
    This issue means your code has too many nested conditions making it hard to
    follow. Fix it by extracting nested logic into helper functions, using early
    returns to reduce nesting, or combining conditions when appropriate. Aim for
    maximum nesting depth of 4.
    - functor_body.ml:9:2: Function 'process' has nesting depth of 5 (threshold: 4)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────╮
  │ Category     │ Issues             │
  ├──────────────┼────────────────────┤
  │ Code Quality │ 1 (1 deep nesting) │
  ╰──────────────┴────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E010` for the rule's description, hint, and good/bad examples.
  [1]

Test bad example - should find deep nesting issues:
  $ merlint --build -r E010 bad.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (1 total issues)
    [E010] Deep Nesting (1 issue)
    This issue means your code has too many nested conditions making it hard to
    follow. Fix it by extracting nested logic into helper functions, using early
    returns to reduce nesting, or combining conditions when appropriate. Aim for
    maximum nesting depth of 4.
    - bad.ml:1:0: Function 'process' has nesting depth of 5 (threshold: 4)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────╮
  │ Category     │ Issues             │
  ├──────────────┼────────────────────┤
  │ Code Quality │ 1 (1 deep nesting) │
  ╰──────────────┴────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E010` for the rule's description, hint, and good/bad examples.
  [1]






Test good example - should find no issues:
  $ merlint --build -r E010 good.ml
  Dune root: $TESTCASE_ROOT/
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
