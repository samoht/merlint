Test bad example - protocol package missing probe:
Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E932 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E932] Protocol probe dependency (1 issue)
    Every package tagged [protocol] must depend on [probe], and each public
    protocol library in that package must link [probe] in its [(libraries ...)]
    stanza, directly or through a library that re-exports it, such as
    [probe.hermetic]. Protocol libraries should declare a closed [Event.t]
    vocabulary and expose [Event.emit_probe] so adapters can publish typed
    Runtime_events probes without owning an in-process subscription API.
    - bad/pkg/pkg.opam:1:0: pkg is tagged [protocol] but does not depend on probe
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬─────────────────────────────────╮
  │ Category          │ Issues                          │
  ├───────────────────┼─────────────────────────────────┤
  │ Project Structure │ 1 (1 protocol probe dependency) │
  ╰───────────────────┴─────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E932` for the rule's description, hint, and good/bad examples.
  [1]

Test bad link example - protocol package declares probe but the public
library does not link it:
Build bad-link fixture project:
  $ (cd bad-link && dune build @check)

  $ merlint --build -r E932 bad-link/
  Dune root: $TESTCASE_ROOT/bad-link/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E932] Protocol probe dependency (1 issue)
    Every package tagged [protocol] must depend on [probe], and each public
    protocol library in that package must link [probe] in its [(libraries ...)]
    stanza, directly or through a library that re-exports it, such as
    [probe.hermetic]. Protocol libraries should declare a closed [Event.t]
    vocabulary and expose [Event.emit_probe] so adapters can publish typed
    Runtime_events probes without owning an in-process subscription API.
    - bad-link/pkg/pkg.opam:1:0: pkg is tagged [protocol], but public library pkg does not link probe in its (libraries ...) stanza
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬─────────────────────────────────╮
  │ Category          │ Issues                          │
  ├───────────────────┼─────────────────────────────────┤
  │ Project Structure │ 1 (1 protocol probe dependency) │
  ╰───────────────────┴─────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E932` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - protocol package depends on probe:
Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E932 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 0 files
  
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

Test good view example - the protocol library links probe through a library
that re-exports it:
  $ dune build --root good-view @check

  $ merlint --build -r E932 good-view/
  Dune root: $TESTCASE_ROOT/good-view/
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

Test bad view example - the view links probe without re-exporting it, so a
library linking the view does not link probe:
  $ dune build --root bad-view @check

  $ merlint --build -r E932 bad-view/
  Dune root: $TESTCASE_ROOT/bad-view/
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E932] Protocol probe dependency (1 issue)
    Every package tagged [protocol] must depend on [probe], and each public
    protocol library in that package must link [probe] in its [(libraries ...)]
    stanza, directly or through a library that re-exports it, such as
    [probe.hermetic]. Protocol libraries should declare a closed [Event.t]
    vocabulary and expose [Event.emit_probe] so adapters can publish typed
    Runtime_events probes without owning an in-process subscription API.
    - bad-view/pkg.opam:1:0: pkg is tagged [protocol], but public library pkg does not link probe in its (libraries ...) stanza
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬─────────────────────────────────╮
  │ Category          │ Issues                          │
  ├───────────────────┼─────────────────────────────────┤
  │ Project Structure │ 1 (1 protocol probe dependency) │
  ╰───────────────────┴─────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E932` for the rule's description, hint, and good/bad examples.
  [1]
