Test bad example - pure I/O-free package depends on Unix and on the ambient clocks:
Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E930 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E930] I/O-free policy (1 issue)
    Any package tagged codec.* or protocol must follow the I/O-free contract. The
    org standardises on Eio: no package may depend on lwt, miou, or mirage
    runtimes. Pure I/O-free packages (codec.* / protocol without an eio tag) must
    additionally not depend on eio*, unix, or ambient clocks.
    - bad/pkg/pkg.opam:1:0: bad/pkg/pkg.opam: I/O-free policy violated by depends: unix; bad/pkg/lib/dune libraries: unix; bad/pkg/lib/dune libraries: ptime.clock.os; bad/pkg/lib/dune libraries: mtime.clock
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬───────────────────────╮
  │ Category          │ Issues                │
  ├───────────────────┼───────────────────────┤
  │ Project Structure │ 1 (1 i/o-free policy) │
  ╰───────────────────┴───────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E930` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - pure I/O-free package avoids runtime IO dependencies:
Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E930 good/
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
