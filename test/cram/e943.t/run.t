Two local packages: pkg-b uses pkg-a.helper only from its [(test ...)]
stanza, but lists pkg-a in its runtime [depends:]. E943 flags it.

Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E943 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E943] Misclassified runtime dependency (1 issue)
    A dep used only from [(test ...)] / [(tests ...)] or a runtest-attached
    private executable belongs in [:with-test]. A dep used only from a private
    executable that's not attached to [runtest] (generator, benchmark, dev tool)
    belongs in [:with-dev-setup]. Add the appropriate filter: in a hand-written
    [<pkg>.opam], wrap the entry as ["alcotest" {with-test}] or ["bench"
    {with-dev-setup}]; in a [dune-project] [(package (depends ...))] stanza, write
    [(alcotest :with-test)] or [(bench :with-dev-setup)]. A dep not reached by any
    stanza in this package should be removed from this package; a sibling
    executable must declare its own dependency. Build-tool packages dune resolves
    separately (dune, dune-configurator, js_of_ocaml, ocaml) and [conf-*] system
    wrappers are exempt.
    - bad/pkg-b/pkg-b.opam:1:0: pkg-b.opam declares pkg-a in [depends:], but pkg-a is only reached through test-scope stanzas (tests or runtest-attached executables) (e.g. library pkg-a.helper). Move it under a [{with-test}] filter.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────╮
  │ Category          │ Issues                                 │
  ├───────────────────┼────────────────────────────────────────┤
  │ Project Structure │ 1 (1 misclassified runtime dependency) │
  ╰───────────────────┴────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E943` for the rule's description, hint, and good/bad examples.
  [1]

Same setup, but pkg-b.opam now declares pkg-a with {with-test}. No findings.

Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E943 good/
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

A sibling executable package using pkg-a does not justify pkg-b declaring pkg-a.

Build unused fixture project:
  $ (cd unused && dune build @check)

  $ merlint --build -r E943 unused/
  Dune root: $TESTCASE_ROOT/unused/
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E943] Misclassified runtime dependency (1 issue)
    A dep used only from [(test ...)] / [(tests ...)] or a runtest-attached
    private executable belongs in [:with-test]. A dep used only from a private
    executable that's not attached to [runtest] (generator, benchmark, dev tool)
    belongs in [:with-dev-setup]. Add the appropriate filter: in a hand-written
    [<pkg>.opam], wrap the entry as ["alcotest" {with-test}] or ["bench"
    {with-dev-setup}]; in a [dune-project] [(package (depends ...))] stanza, write
    [(alcotest :with-test)] or [(bench :with-dev-setup)]. A dep not reached by any
    stanza in this package should be removed from this package; a sibling
    executable must declare its own dependency. Build-tool packages dune resolves
    separately (dune, dune-configurator, js_of_ocaml, ocaml) and [conf-*] system
    wrappers are exempt.
    - unused/pkg-b/pkg-b.opam:1:0: pkg-b.opam declares pkg-a in [depends:], but pkg-a is not reached by any stanza in package pkg-b. Move it to the package that uses it, or remove it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────╮
  │ Category          │ Issues                                 │
  ├───────────────────┼────────────────────────────────────────┤
  │ Project Structure │ 1 (1 misclassified runtime dependency) │
  ╰───────────────────┴────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E943` for the rule's description, hint, and good/bad examples.
  [1]

A private executable installed through a (copy ...) rule belongs to the
installing package: tool ships main as tool, so helper (which main links) is a
runtime dep of tool, not a misclassification. The bin/ directory is
multi-package (it also hosts other's public exe), so main is attributed to tool
only via the install -> copy -> main.exe chain.

Build installed fixture project:
  $ (cd installed && dune build @check)

  $ merlint --build -r E943 installed/
  Dune root: $TESTCASE_ROOT/installed/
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

A base-unix marker provides no library: a stanza reaches it through unix.
links-unix links unix and declares base-unix; no-unix declares it and links
nothing, so its marker is unused. links-threaded declares base-threads,
the depopt logs gates logs.threaded on (E944), so linking logs.threaded
reaches it.

  $ merlint -r E943 markers/
  Dune root: $TESTCASE_ROOT/markers/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E943] Misclassified runtime dependency (1 issue)
    A dep used only from [(test ...)] / [(tests ...)] or a runtest-attached
    private executable belongs in [:with-test]. A dep used only from a private
    executable that's not attached to [runtest] (generator, benchmark, dev tool)
    belongs in [:with-dev-setup]. Add the appropriate filter: in a hand-written
    [<pkg>.opam], wrap the entry as ["alcotest" {with-test}] or ["bench"
    {with-dev-setup}]; in a [dune-project] [(package (depends ...))] stanza, write
    [(alcotest :with-test)] or [(bench :with-dev-setup)]. A dep not reached by any
    stanza in this package should be removed from this package; a sibling
    executable must declare its own dependency. Build-tool packages dune resolves
    separately (dune, dune-configurator, js_of_ocaml, ocaml) and [conf-*] system
    wrappers are exempt.
    - markers/no-unix/no-unix.opam:1:0: no-unix.opam declares base-unix in [depends:], but base-unix is not reached by any stanza in package no-unix. Move it to the package that uses it, or remove it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────╮
  │ Category          │ Issues                                 │
  ├───────────────────┼────────────────────────────────────────┤
  │ Project Structure │ 1 (1 misclassified runtime dependency) │
  ╰───────────────────┴────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E943` for the rule's description, hint, and good/bad examples.
  [1]
