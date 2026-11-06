Two local packages: pkg-b's test links pkg-a.helper, but pkg-b.opam lists
pkg-a in no scope, so [opam install pkg-b --with-test] cannot build the test.
E961 flags it.

  $ merlint -r E961 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E961] Missing test dependency (1 issue)
    A library named in the [(libraries ...)] of a [(test ...)] / [(tests ...)]
    stanza, of a private executable attached to [runtest], or of an [(mdx ...)]
    stanza (which dune links against [mdx.test] and [mdx.top]) resolves to an opam
    package that must appear in the package's [depends:], as a runtime, [{build}]
    or [{with-test}] entry. Otherwise [opam install --with-test] from a fresh
    switch cannot build the tests. In a hand-written [<pkg>.opam], add ["P"
    {with-test}]; in a [dune-project] [(package (depends ...))] stanza, add [(P
    :with-test)]. Builtin libraries (unix, str, threads, ...), build-tool packages
    dune resolves separately (ocaml, dune, js_of_ocaml), [conf-*] system wrappers
    and the package's own libraries are exempt. When P depends, through its
    runtime or [{build}] entries, on the package under test, no entry can hold it:
    opam cannot install the cycle. The test belongs to P: give its stanza
    [(package P)].
    - bad/pkg-b/pkg-b.opam:1:0: pkg-b's tests use library pkg-a.helper (from package pkg-a), but pkg-b.opam lists pkg-a in no scope [opam install --with-test] installs. Add it under [{with-test}].
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬───────────────────────────────╮
  │ Category          │ Issues                        │
  ├───────────────────┼───────────────────────────────┤
  │ Project Structure │ 1 (1 missing test dependency) │
  ╰───────────────────┴───────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E961` for the rule's description, hint, and good/bad examples.
  [1]

An (mdx ...) stanza of pkg-b: dune links its program against mdx.test and
mdx.top, which the switch's mdx package installs, so pkg-b needs mdx for its
tests. One finding names the package once, however many of its libraries the
stanza needs.

  $ merlint -r E961 bad-mdx/
  Dune root: $TESTCASE_ROOT/bad-mdx/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E961] Missing test dependency (1 issue)
    A library named in the [(libraries ...)] of a [(test ...)] / [(tests ...)]
    stanza, of a private executable attached to [runtest], or of an [(mdx ...)]
    stanza (which dune links against [mdx.test] and [mdx.top]) resolves to an opam
    package that must appear in the package's [depends:], as a runtime, [{build}]
    or [{with-test}] entry. Otherwise [opam install --with-test] from a fresh
    switch cannot build the tests. In a hand-written [<pkg>.opam], add ["P"
    {with-test}]; in a [dune-project] [(package (depends ...))] stanza, add [(P
    :with-test)]. Builtin libraries (unix, str, threads, ...), build-tool packages
    dune resolves separately (ocaml, dune, js_of_ocaml), [conf-*] system wrappers
    and the package's own libraries are exempt. When P depends, through its
    runtime or [{build}] entries, on the package under test, no entry can hold it:
    opam cannot install the cycle. The test belongs to P: give its stanza
    [(package P)].
    - bad-mdx/pkg-b/pkg-b.opam:1:0: pkg-b's tests use library mdx.test (from package mdx), but pkg-b.opam lists mdx in no scope [opam install --with-test] installs. Add it under [{with-test}].
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬───────────────────────────────╮
  │ Category          │ Issues                        │
  ├───────────────────┼───────────────────────────────┤
  │ Project Structure │ 1 (1 missing test dependency) │
  ╰───────────────────┴───────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E961` for the rule's description, hint, and good/bad examples.
  [1]

pkg-b.opam lists pkg-a and mdx under {with-test}. No findings.

  $ merlint -r E961 good/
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

pkg-a's test links pkg-c, and pkg-c depends on pkg-a: declaring pkg-c under
{with-test}, as pkg-a.opam does, makes a cycle opam cannot install. The test
belongs to pkg-c.

  $ merlint -r E961 cycle/
  Dune root: $TESTCASE_ROOT/cycle/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E961] Missing test dependency (1 issue)
    A library named in the [(libraries ...)] of a [(test ...)] / [(tests ...)]
    stanza, of a private executable attached to [runtest], or of an [(mdx ...)]
    stanza (which dune links against [mdx.test] and [mdx.top]) resolves to an opam
    package that must appear in the package's [depends:], as a runtime, [{build}]
    or [{with-test}] entry. Otherwise [opam install --with-test] from a fresh
    switch cannot build the tests. In a hand-written [<pkg>.opam], add ["P"
    {with-test}]; in a [dune-project] [(package (depends ...))] stanza, add [(P
    :with-test)]. Builtin libraries (unix, str, threads, ...), build-tool packages
    dune resolves separately (ocaml, dune, js_of_ocaml), [conf-*] system wrappers
    and the package's own libraries are exempt. When P depends, through its
    runtime or [{build}] entries, on the package under test, no entry can hold it:
    opam cannot install the cycle. The test belongs to P: give its stanza
    [(package P)].
    - cycle/pkg-a/pkg-a.opam:1:0: pkg-a's tests use library pkg-c (from package pkg-c), but pkg-c depends on pkg-a, so declaring it makes a cycle opam cannot install. Give the stanza [(package pkg-c)], whose install has both.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬───────────────────────────────╮
  │ Category          │ Issues                        │
  ├───────────────────┼───────────────────────────────┤
  │ Project Structure │ 1 (1 missing test dependency) │
  ╰───────────────────┴───────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E961` for the rule's description, hint, and good/bad examples.
  [1]
