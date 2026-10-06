Two local packages: pkg-b uses pkg-a.helper but doesn't declare pkg-a
in its [depends:]. E941 flags it.

Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E941 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 2 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E941] Missing runtime dependency (1 issue)
    When a library in your package's [(libraries L)] resolves to opam package P, P
    must appear in your package's [depends:]. This includes libraries linked by
    public executables, since [opam install] builds those through [@install].
    Otherwise [opam install] from a fresh switch fails for downstream users --
    your local build only works because P happens to be in the active switch. The
    fix depends on how you author opam metadata: if you hand-write [<pkg>.opam],
    add the package to its [depends:]; if you let dune generate [<pkg>.opam] from
    [dune-project], add it to the [(package (depends ...))] stanza (use
    [<pkg>.opam.template] only for fields dune can't generate). Builtin libraries
    (unix, str, threads, ...), build-tool packages dune resolves separately
    (ocaml, dune, js_of_ocaml), [conf-*] system-library wrappers, and libraries
    owned by the package itself are exempt, and a dependency-only package
    ([(allow_empty)], installing nothing, such as a monorepo's root) is not asked
    to name the packages its workspace builds.
    - bad/pkg-b/pkg-b.opam:1:0: pkg-b uses library pkg-a.helper (from package pkg-a) via the (libraries ...) of pkg-b, but pkg-a is missing from pkg-b.opam's [depends:]. Add it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────╮
  │ Category          │ Issues                           │
  ├───────────────────┼──────────────────────────────────┤
  │ Project Structure │ 1 (1 missing runtime dependency) │
  ╰───────────────────┴──────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E941` for the rule's description, hint, and good/bad examples.
  [1]

Same setup, but pkg-b.opam now declares "pkg-a". No findings.

Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E941 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 2 files
  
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

Public executables are install targets too: pkg-b installs an executable that
links pkg-a.helper, so pkg-b still needs a runtime dependency on pkg-a.

Build bad executable fixture project:
  $ (cd bad-exe && dune build @check)

  $ merlint --build -r E941 bad-exe/
  Dune root: $TESTCASE_ROOT/bad-exe/
  Running merlint analysis...
  
  Analyzing 2 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E941] Missing runtime dependency (1 issue)
    When a library in your package's [(libraries L)] resolves to opam package P, P
    must appear in your package's [depends:]. This includes libraries linked by
    public executables, since [opam install] builds those through [@install].
    Otherwise [opam install] from a fresh switch fails for downstream users --
    your local build only works because P happens to be in the active switch. The
    fix depends on how you author opam metadata: if you hand-write [<pkg>.opam],
    add the package to its [depends:]; if you let dune generate [<pkg>.opam] from
    [dune-project], add it to the [(package (depends ...))] stanza (use
    [<pkg>.opam.template] only for fields dune can't generate). Builtin libraries
    (unix, str, threads, ...), build-tool packages dune resolves separately
    (ocaml, dune, js_of_ocaml), [conf-*] system-library wrappers, and libraries
    owned by the package itself are exempt, and a dependency-only package
    ([(allow_empty)], installing nothing, such as a monorepo's root) is not asked
    to name the packages its workspace builds.
    - bad-exe/pkg-b/pkg-b.opam:1:0: pkg-b uses library pkg-a.helper (from package pkg-a) via the (libraries ...) of a public executable, but pkg-a is missing from pkg-b.opam's [depends:]. Add it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────╮
  │ Category          │ Issues                           │
  ├───────────────────┼──────────────────────────────────┤
  │ Project Structure │ 1 (1 missing runtime dependency) │
  ╰───────────────────┴──────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E941` for the rule's description, hint, and good/bad examples.
  [1]

Build good executable fixture project:
  $ (cd good-exe && dune build @check)

  $ merlint --build -r E941 good-exe/
  Dune root: $TESTCASE_ROOT/good-exe/
  Running merlint analysis...
  
  Analyzing 2 files
  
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

Private benches are not install targets. pkg-b has a private bench library that
links pkg-a.helper, used only by a private executable -- nothing public depends
on it, so it is not install-reachable. [opam install pkg-b] never builds it, so
pkg-a belongs in {with-test}, not [depends:]. E941 stays silent even though
pkg-b.opam does not depend on pkg-a.

Build good bench fixture project:
  $ (cd good-bench && dune build @check)

  $ merlint --build -r E941 good-bench/
  Dune root: $TESTCASE_ROOT/good-bench/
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

E941 answers by resolving a library or binary name to the package that provides
it. Detailed source analysis follows the paths on the command line, but provider
discovery is workspace metadata: narrowing the files must not make a sibling
provider disappear or make the verdict depend on `_build/install`. The fixture
is the monorepo shape: sibling packages, each its own dune project, under one
workspace root.

Pointed at the whole workspace, the index holds pkg-a and the rule decides:

  $ merlint -r E941 unscanned/
  Dune root: $TESTCASE_ROOT/unscanned/
  Running merlint analysis...
  
  Analyzing 6 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E941] Missing runtime dependency (1 issue)
    When a library in your package's [(libraries L)] resolves to opam package P, P
    must appear in your package's [depends:]. This includes libraries linked by
    public executables, since [opam install] builds those through [@install].
    Otherwise [opam install] from a fresh switch fails for downstream users --
    your local build only works because P happens to be in the active switch. The
    fix depends on how you author opam metadata: if you hand-write [<pkg>.opam],
    add the package to its [depends:]; if you let dune generate [<pkg>.opam] from
    [dune-project], add it to the [(package (depends ...))] stanza (use
    [<pkg>.opam.template] only for fields dune can't generate). Builtin libraries
    (unix, str, threads, ...), build-tool packages dune resolves separately
    (ocaml, dune, js_of_ocaml), [conf-*] system-library wrappers, and libraries
    owned by the package itself are exempt, and a dependency-only package
    ([(allow_empty)], installing nothing, such as a monorepo's root) is not asked
    to name the packages its workspace builds.
    - unscanned/pkg-b/pkg-b.opam:1:0: pkg-b uses library pkg-a.helper (from package pkg-a) via the (libraries ...) of pkg-b, but pkg-a is missing from pkg-b.opam's [depends:]. Add it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────╮
  │ Category          │ Issues                           │
  ├───────────────────┼──────────────────────────────────┤
  │ Project Structure │ 1 (1 missing runtime dependency) │
  ╰───────────────────┴──────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E941` for the rule's description, hint, and good/bad examples.
  [1]

Pointed at pkg-b alone, detailed analysis stays scoped to pkg-b while the
provider catalogue still names pkg-a, so the same missing dependency is found:

  $ merlint -r E941 unscanned/pkg-b
  Dune root: $TESTCASE_ROOT/unscanned
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E941] Missing runtime dependency (1 issue)
    When a library in your package's [(libraries L)] resolves to opam package P, P
    must appear in your package's [depends:]. This includes libraries linked by
    public executables, since [opam install] builds those through [@install].
    Otherwise [opam install] from a fresh switch fails for downstream users --
    your local build only works because P happens to be in the active switch. The
    fix depends on how you author opam metadata: if you hand-write [<pkg>.opam],
    add the package to its [depends:]; if you let dune generate [<pkg>.opam] from
    [dune-project], add it to the [(package (depends ...))] stanza (use
    [<pkg>.opam.template] only for fields dune can't generate). Builtin libraries
    (unix, str, threads, ...), build-tool packages dune resolves separately
    (ocaml, dune, js_of_ocaml), [conf-*] system-library wrappers, and libraries
    owned by the package itself are exempt, and a dependency-only package
    ([(allow_empty)], installing nothing, such as a monorepo's root) is not asked
    to name the packages its workspace builds.
    - unscanned/pkg-b/pkg-b.opam:1:0: pkg-b uses library pkg-a.helper (from package pkg-a) via the (libraries ...) of pkg-b, but pkg-a is missing from pkg-b.opam's [depends:]. Add it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────╮
  │ Category          │ Issues                           │
  ├───────────────────┼──────────────────────────────────┤
  │ Project Structure │ 1 (1 missing runtime dependency) │
  ╰───────────────────┴──────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E941` for the rule's description, hint, and good/bad examples.
  [1]

pkg-a is clean under the same narrowing, on two counts. Its gen/ directory
holds a same-directory [%{exe:gen.exe}], the shape every package with a fuzz/
directory has, and that name is a target of this project rather than a binary
any package installs, so the rule decides it without consulting the index. It
also demands [%{bin:no-such-tool-anywhere}], which is a demand for an installed
binary -- and no package this scan left out installs one by that name, so
"nothing provides it" is the answer here and not a question. A scan that never
saw the rest of the tree is still a complete answer for both.

  $ merlint -r E941 unscanned/pkg-a
  Dune root: $TESTCASE_ROOT/unscanned
  Running merlint analysis...
  
  Analyzing 2 files
  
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

pkg-c demands a binary pkg-b installs and declares pkg-b in its [depends:]. The
provider catalogue records public binaries as well as libraries, so narrowing
the detailed scan to pkg-c stays clean for the same reason the whole-workspace
run is clean:

  $ merlint -r E941 unscanned/pkg-c
  Dune root: $TESTCASE_ROOT/unscanned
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

A dependency-only package -- [(allow_empty)] and nothing installed, which is
the shape of a monorepo's root package -- lists in its [depends:] what the
workspace needs from outside it. Its root rule runs tool-bin, which the tool
package of the same workspace installs: the workspace builds it, and naming
tool in root.opam would make [opam install --deps-only ./root.opam]
unsatisfiable, since tool is in no repository. user runs the same binary in its
tests, and user is published on its own, so user must declare tool:

  $ merlint -r E941 aggregate/
  Dune root: $TESTCASE_ROOT/aggregate/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E941] Missing runtime dependency (1 issue)
    When a library in your package's [(libraries L)] resolves to opam package P, P
    must appear in your package's [depends:]. This includes libraries linked by
    public executables, since [opam install] builds those through [@install].
    Otherwise [opam install] from a fresh switch fails for downstream users --
    your local build only works because P happens to be in the active switch. The
    fix depends on how you author opam metadata: if you hand-write [<pkg>.opam],
    add the package to its [depends:]; if you let dune generate [<pkg>.opam] from
    [dune-project], add it to the [(package (depends ...))] stanza (use
    [<pkg>.opam.template] only for fields dune can't generate). Builtin libraries
    (unix, str, threads, ...), build-tool packages dune resolves separately
    (ocaml, dune, js_of_ocaml), [conf-*] system-library wrappers, and libraries
    owned by the package itself are exempt, and a dependency-only package
    ([(allow_empty)], installing nothing, such as a monorepo's root) is not asked
    to name the packages its workspace builds.
    - aggregate/user/user.opam:1:0: user runs %{bin:tool-bin} (from package tool) in a (rule), but tool is missing from user.opam's [depends:]. Add it.
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬──────────────────────────────────╮
  │ Category          │ Issues                           │
  ├───────────────────┼──────────────────────────────────┤
  │ Project Structure │ 1 (1 missing runtime dependency) │
  ╰───────────────────┴──────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E941` for the rule's description, hint, and good/bad examples.
  [1]
