root is the workspace's dependency-only package: it lists what the workspace
needs from outside. It names tool, which the workspace builds, so
[opam install --deps-only ./root.opam] would take tool from a repository
instead. E965 flags it:

  $ merlint -r E965 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E965] Workspace package in a dependency-only package (1 issue)
    A dependency-only package ([(allow_empty)], installing nothing, such as a
    monorepo's root) lists what its workspace needs from outside, and is installed
    as [opam install --deps-only <pkg>.opam]. A package of the workspace named in
    any of its scopes is then taken from a repository, at whatever version the
    repository holds and bound by no lock, instead of being built from the
    workspace's source, and that copy need not compile against the rest. Remove
    the entry: the workspace builds the package, and a rule running its binary
    needs no declaration in a dependency-only package (E941).
    - bad/root.opam:1:0: root.opam names tool, a package of this workspace. Remove it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────────────────────────╮
  │ Category          │ Issues                                               │
  ├───────────────────┼──────────────────────────────────────────────────────┤
  │ Project Structure │ 1 (1 workspace package in a dependency-only package) │
  ╰───────────────────┴──────────────────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E965` for the rule's description, hint, and good/bad examples.
  [1]

The root names only packages from outside the workspace; user, published on
its own, may name tool:

  $ merlint -r E965 good/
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
