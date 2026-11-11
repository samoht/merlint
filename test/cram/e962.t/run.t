pkg-b.opam declares pkg-a and base-threads under {with-test}, but its test
links neither pkg-a's library nor threads. E962 flags both.

  $ merlint -r E962 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (2 total issues)
    [E962] Unused test dependency (2 issues)
    A [{with-test}] entry of [depends:] is installed by [opam install --with-test]
    for the package's tests, so it must be a package one of the package's stanzas
    uses: a library named in the [(libraries ...)] of a test, an [(mdx ...)]
    stanza, a private or public executable or a library, an executable a rule of
    its [runtest] runs (by [%{exe:...}], by a path, or to build a file the rule
    reads), or a binary run as [%{bin:NAME}]. A package-less [runtest] rule of a
    root with several packages runs under each one's [runtest]. A [base-unix],
    [base-threads] or [base-bigarray] marker is used when a stanza links [unix],
    [threads] or [bigarray]. A package that provides no library (a tool a cram
    test runs by name), [conf-*] system wrappers and build-tool packages (dune,
    ocaml) are exempt, and an entry also listed as a runtime dependency is E943's
    to judge.
    - bad/pkg-b/pkg-b.opam:1:0: pkg-b.opam declares pkg-a under [{with-test}], but no stanza of package pkg-b uses it. Remove it.
    - bad/pkg-b/pkg-b.opam:1:0: pkg-b.opam declares base-threads under [{with-test}], but no stanza of package pkg-b uses it. Remove it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────╮
  │ Category          │ Issues                       │
  ├───────────────────┼──────────────────────────────┤
  │ Project Structure │ 2 (2 unused test dependency) │
  ╰───────────────────┴──────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E962` for the rule's description, hint, and good/bad examples.
  [1]

The test links pkg-a.helper and threads.posix, which justifies pkg-a and
base-threads. pkg-c's binary runs through
%{bin:pkgc-tool}. tool provides a binary and no library, so a cram test may
run it by name: it is exempt. No findings.

  $ merlint -r E962 good/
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

x and y share a root whose test has no (package ...) field, so the test runs
under the runtest of both and each needs pkg-a: neither entry is unused, though
E622 asks for the field.

  $ merlint -r E962 shared/
  Dune root: $TESTCASE_ROOT/shared/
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

A test uses the libraries of the executables its rules run. x's runtest runs
by_path.exe through a literal path, in the rule that builds the file its diff
reads, by_exe.exe as %{exe:...}, and pkg-c's tool as %{bin:...}: pkg-a, pkg-b
and pkg-c are used. The package-less runtest rule in e2e/shared runs under the
runtest of both x and y, so the pkg-d its helper links is used by each. y's
runtest reaches no helper that links pkg-a: E962 flags that entry alone.

  $ merlint -r E962 runs/
  Dune root: $TESTCASE_ROOT/runs/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E962] Unused test dependency (1 issue)
    A [{with-test}] entry of [depends:] is installed by [opam install --with-test]
    for the package's tests, so it must be a package one of the package's stanzas
    uses: a library named in the [(libraries ...)] of a test, an [(mdx ...)]
    stanza, a private or public executable or a library, an executable a rule of
    its [runtest] runs (by [%{exe:...}], by a path, or to build a file the rule
    reads), or a binary run as [%{bin:NAME}]. A package-less [runtest] rule of a
    root with several packages runs under each one's [runtest]. A [base-unix],
    [base-threads] or [base-bigarray] marker is used when a stanza links [unix],
    [threads] or [bigarray]. A package that provides no library (a tool a cram
    test runs by name), [conf-*] system wrappers and build-tool packages (dune,
    ocaml) are exempt, and an entry also listed as a runtime dependency is E943's
    to judge.
    - runs/y.opam:1:0: y.opam declares pkg-a under [{with-test}], but no stanza of package y uses it. Remove it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────╮
  │ Category          │ Issues                       │
  ├───────────────────┼──────────────────────────────┤
  │ Project Structure │ 1 (1 unused test dependency) │
  ╰───────────────────┴──────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E962` for the rule's description, hint, and good/bad examples.
  [1]

logs builds logs.threaded only when base-threads is installed, so a test
linking logs.threaded uses base-threads, as E944 asks, though it links no
threads library itself.

  $ merlint -r E962 gated/
  Dune root: $TESTCASE_ROOT/gated/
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
