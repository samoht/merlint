E959 flags a Python file outside a Python package, an interop oracle and a cram
page: a gate, hook, generator or tool written in Python where the tree's own
are OCaml executables.

  $ for d in bad good; do cp -RL $d $d.files && rm -rf $d && mv $d.files $d; done
  $ git -C bad init -q && git -C bad add -A
  $ git -C good init -q && git -C good add -A

In the bad fixture, tools/gate.py is a gate its rule runs with python3, and
pkg/test/fixtures/gen.py a fixture generator:

  $ merlint -r E959 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (2 total issues)
    [E959] Python file outside a Python package (2 issues)
    A tree's gates, hooks, generators and tools are OCaml executables on its own
    libraries, so a Python file is either a Python package's (a pyproject.toml or
    requirements.txt at or above it), an interop oracle's generator under
    test/interop, or a cram page's fixture. Port anything else to the OCaml
    executable that owns its subject, keeping its test as the specification.
    - bad/pkg/test/fixtures/gen.py:1:0: pkg/test/fixtures/gen.py is Python outside an interop oracle, a cram page and a Python package
    - bad/tools/gate.py:1:0: tools/gate.py is Python outside an interop oracle, a cram page and a Python package
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────────╮
  │ Category          │ Issues                                     │
  ├───────────────────┼────────────────────────────────────────────┤
  │ Project Structure │ 2 (2 python file outside a python package) │
  ╰───────────────────┴────────────────────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E959` for the rule's description, hint, and good/bad examples.
  [1]

In the good fixture, sdk/ is a Python package (its pyproject.toml), the
interop oracle's generator regenerates traces from the reference tool, and the
cram page's fixture belongs to its page:

  $ merlint -r E959 good/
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

A file named on the command line is judged as one under a directory is, so a
change that adds a Python file is judged by its name:

  $ merlint -r E959 bad/tools/gate.py
  Dune root: $TESTCASE_ROOT/bad
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (1 total issues)
    [E959] Python file outside a Python package (1 issue)
    A tree's gates, hooks, generators and tools are OCaml executables on its own
    libraries, so a Python file is either a Python package's (a pyproject.toml or
    requirements.txt at or above it), an interop oracle's generator under
    test/interop, or a cram page's fixture. Port anything else to the OCaml
    executable that owns its subject, keeping its test as the specification.
    - bad/tools/gate.py:1:0: tools/gate.py is Python outside an interop oracle, a cram page and a Python package
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────────────────────╮
  │ Category          │ Issues                                     │
  ├───────────────────┼────────────────────────────────────────────┤
  │ Project Structure │ 1 (1 python file outside a python package) │
  ╰───────────────────┴────────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E959` for the rule's description, hint, and good/bad examples.
  [1]
