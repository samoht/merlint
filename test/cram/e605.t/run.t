Test bad example - should find missing test files:
Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E605 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 5 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (2 total issues)
    [E605] Untested module — write tests for it (2 issues)
    This rule is not a checkbox exercise. The goal is real test coverage and real
    code quality, not a [test_<module>.ml] file that satisfies the linter. Treat
    each untested module as an opportunity: write the tests you'd want a reviewer
    to write before you trusted the code in production. Anchor on the spec when
    one exists -- cite section numbers, copy test vectors verbatim. Probe the edge
    cases the implementation hopes you won't try: empty / single-element /
    maximum-length inputs, NaN, malformed UTF-8, negative sizes, off-by-one
    boundaries, integer overflow. Drive at least one hostile case (random bytes,
    truncated payloads, malicious lengths); the public API should fail with a
    clear error, not crash or corrupt state. Use exact expected values, not loose
    ranges. A trivial module still deserves the exercise -- writing the tests
    usually surfaces the corner the author didn't think through.
    - bad/lib/config.ml:1:0: Module 'config' has no tests yet — write thoughtful, adversarial tests against it. Expected file: bad/test/test_config.ml
    - bad/lib/parser.ml:1:0: Module 'parser' has no tests yet — write thoughtful, adversarial tests against it. Expected file: bad/test/test_parser.ml
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────────────────────────────╮
  │ Category     │ Issues                                     │
  ├──────────────┼────────────────────────────────────────────┤
  │ Test Quality │ 2 (2 untested module — write tests for it) │
  ╰──────────────┴────────────────────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E605` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - should find no issues (includes bin/common.ml which is an executable module, not a library, and lib/internal.ml which is a private module):
Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E605 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 11 files
  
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




Test multidir - analyzing lib and test together should not report missing tests when they exist:
  $ merlint --build -r E605 good/lib good/test
  Dune root: $TESTCASE_ROOT/good
  Running merlint analysis...
  
  Analyzing 9 files
  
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

Test executable modules are not flagged - bin/common.ml should not require a test:
  $ merlint --build -r E605 good/bin/common.ml
  Dune root: $TESTCASE_ROOT/good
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

Test a case runner: test.bc.exe prints the rules that test/cases/dune includes
from their committed copy, dune.inc, so @runtest runs its modules and
test/test_config.ml covers lib/config.ml, and lib/hold.ml, which no
test_hold.ml names but test_config.ml calls, as a compiled test stanza's
import would:
  $ (cd cases && dune build @check)

  $ merlint --build -r E605 cases/
  Dune root: $TESTCASE_ROOT/cases/
  Running merlint analysis...
  
  Analyzing 4 files
  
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

Test a module a compiled test reaches through an alias: test/test_holds.ml
binds module H = Aliased.Hold and calls H.v, so lib/hold.ml is tested although
no test_hold.ml exists; lib/stray.ml, which no test reads, is still reported:
  $ (cd aliased && dune build @check)

  $ merlint --build -r E605 aliased/
  Dune root: $TESTCASE_ROOT/aliased/
  Running merlint analysis...
  
  Analyzing 5 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (1 total issues)
    [E605] Untested module — write tests for it (1 issue)
    This rule is not a checkbox exercise. The goal is real test coverage and real
    code quality, not a [test_<module>.ml] file that satisfies the linter. Treat
    each untested module as an opportunity: write the tests you'd want a reviewer
    to write before you trusted the code in production. Anchor on the spec when
    one exists -- cite section numbers, copy test vectors verbatim. Probe the edge
    cases the implementation hopes you won't try: empty / single-element /
    maximum-length inputs, NaN, malformed UTF-8, negative sizes, off-by-one
    boundaries, integer overflow. Drive at least one hostile case (random bytes,
    truncated payloads, malicious lengths); the public API should fail with a
    clear error, not crash or corrupt state. Use exact expected values, not loose
    ranges. A trivial module still deserves the exercise -- writing the tests
    usually surfaces the corner the author didn't think through.
    - aliased/lib/stray.ml:1:0: Module 'stray' has no tests yet — write thoughtful, adversarial tests against it. Expected file: aliased/test/test_stray.ml
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────────────────────────────╮
  │ Category     │ Issues                                     │
  ├──────────────┼────────────────────────────────────────────┤
  │ Test Quality │ 1 (1 untested module — write tests for it) │
  ╰──────────────┴────────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E605` for the rule's description, hint, and good/bad examples.
  [1]
