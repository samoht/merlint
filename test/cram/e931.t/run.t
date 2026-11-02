Test bad example - I/O-free library reads the wall clock:
Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E931 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E931] Ambient clock in I/O-free library code (1 issue)
    I/O-free packages (tagged [codec.*] or [protocol]) must not read the wall
    clock or monotonic clock from library code. Time is an input, not a side
    effect: take [~now] as a parameter, let the caller's adapter or CLI [bin/]
    call [Mtime_clock.now] / [Ptime_clock.now] / [Unix.gettimeofday] / [Sys.time]
    and pass the value in. Library attribution follows dune's [(public_name P.X)]
    via [Project_index] so a sibling adapter package is scanned against its own
    tags, not its I/O-free sister's. Private libraries referenced only by tests or
    uninstalled development executables are exempt. Installed private executables
    retain runtime scope.
    - bad/pkg/pkg.opam:1:0: pkg: ambient clock in I/O-free lib code: bad/pkg/lib/pkg.ml:1:19 ambient clock [Unix.gettimeofday] in lib code: take [~now] as a parameter; the caller's adapter is the right place to read the wall clock
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────────────────╮
  │ Category          │ Issues                                       │
  ├───────────────────┼──────────────────────────────────────────────┤
  │ Project Structure │ 1 (1 ambient clock in i/o-free library code) │
  ╰───────────────────┴──────────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E931` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - I/O-free library takes time as input:
Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E931 good/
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

Only the private fixture is for tests and benchmarks. Runtime is private but
reached by the public command; Published is public even though only tests use it.
All three sit in test/, so directory spelling cannot establish their scope.

  $ merlint --build -r E931 ownership/
  Dune root: $TESTCASE_ROOT/ownership/
  Running merlint analysis...
  
  Analyzing 8 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (3 total issues)
    [E931] Ambient clock in I/O-free library code (3 issues)
    I/O-free packages (tagged [codec.*] or [protocol]) must not read the wall
    clock or monotonic clock from library code. Time is an input, not a side
    effect: take [~now] as a parameter, let the caller's adapter or CLI [bin/]
    call [Mtime_clock.now] / [Ptime_clock.now] / [Unix.gettimeofday] / [Sys.time]
    and pass the value in. Library attribution follows dune's [(public_name P.X)]
    via [Project_index] so a sibling adapter package is scanned against its own
    tags, not its I/O-free sister's. Private libraries referenced only by tests or
    uninstalled development executables are exempt. Installed private executables
    retain runtime scope.
    - ownership/clocked.opam:1:0: clocked: ambient clock in I/O-free lib code: ownership/test/shipped.ml:1:13 ambient clock [Sys.time] in lib code: take [~now] as a parameter; the caller's adapter is the right place to read the wall clock
    - ownership/clocked.opam:1:0: clocked: ambient clock in I/O-free lib code: ownership/test/runtime.ml:1:13 ambient clock [Sys.time] in lib code: take [~now] as a parameter; the caller's adapter is the right place to read the wall clock
    - ownership/clocked.opam:1:0: clocked: ambient clock in I/O-free lib code: ownership/test/published.ml:1:13 ambient clock [Sys.time] in lib code: take [~now] as a parameter; the caller's adapter is the right place to read the wall clock
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────────────────╮
  │ Category          │ Issues                                       │
  ├───────────────────┼──────────────────────────────────────────────┤
  │ Project Structure │ 3 (3 ambient clock in i/o-free library code) │
  ╰───────────────────┴──────────────────────────────────────────────╯
  
  
  Summary: ✗ 3 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E931` for the rule's description, hint, and good/bad examples.
  [1]
