E958 flags a tracked script that no other file names: no dune rule, hook, page
or sibling runs it. The callers are read from the files the Git index tracks,
so each fixture is a repository of regular files, not the links the
sandbox holds.

  $ for d in bad good; do cp -RL $d $d.files && rm -rf $d && mv $d.files $d; done
  $ git -C bad init -q && git -C bad add -A
  $ git -C good init -q && git -C good add -A

In the bad fixture, tools/dune runs called.sh and check-lonely.sh. orphan.sh is
named by nothing, and lonely.sh only inside the longer name check-lonely.sh,
which is not its name. The cram page's fixture and the interop oracle's
generator are scripts by construction and are not judged:

  $ merlint -r E958 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✗ Project Structure (2 total issues)
    [E958] Script nothing calls (2 issues)
    A tracked .py, .sh, .bash or .js file that no other file in its top-level
    directory, at the root or under .githooks/ and .github/ names is run by
    nothing: no dune rule, hook, page or sibling script. Delete it, or name it
    from what runs it. A cram page's directory, an interop oracle and a Python
    package (a pyproject.toml or requirements.txt at or above it) are scripts by
    construction and are not judged.
    - bad/tools/lonely.sh:1:0: tools/lonely.sh is a script no other file names, so nothing runs it
    - bad/tools/orphan.sh:1:0: tools/orphan.sh is a script no other file names, so nothing runs it
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────────┬────────────────────────────╮
  │ Category          │ Issues                     │
  ├───────────────────┼────────────────────────────┤
  │ Project Structure │ 2 (2 script nothing calls) │
  ╰───────────────────┴────────────────────────────╯
  
  
  Summary: ✗ 2 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E958` for the rule's description, hint, and good/bad examples.
  [1]

In the good fixture, tools/dune names both scripts it runs, one of them at the
root:

  $ merlint -r E958 good/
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

A tree with no Git index has no tracked file to read a caller from, so the
rule says it could not answer rather than finding nothing:

  $ rm -rf good/.git
  $ merlint --json -r E958 good/tools/called.sh
  {"project_root":"$TESTCASE_ROOT/good","files_analyzed":0,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[{"rule":"E958","file":null,"kind":"unevaluated","error":"which file names a script: the root holds no Git index to read the tracked files from"}],"build_failure":null,"passed":false,"issues":[],"excluded":[],"reading":[]}
  [2]
