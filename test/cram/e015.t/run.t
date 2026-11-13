Build fixture project, with a long module a dune rule generates:
  $ for i in $(seq 2001); do echo "let v$i = $i"; done > gen/generated.ml
  $ dune build @check

The fixture's merlint.toml lowers the bound to 30 lines. A module over it is
flagged, with its line count as the finding's measure:
  $ merlint --build -r E015 bad.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (1 total issues)
    [E015] Long Modules (1 issue)
    This issue means a module's implementation is too long to hold in mind or to
    review as one unit. Fix it by splitting the module along the concerns it
    mixes, each part with its own interface, and keeping the original module as
    the composition of the parts. Raising the bound or excluding the file does not
    fix it. A module a dune rule generates is skipped: its generator answers for
    it. Tests count: split a long test module by the module or the behaviour each
    group of cases covers.
    - bad.ml:1:0: Module is 31 lines long (threshold: 30)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────╮
  │ Category     │ Issues             │
  ├──────────────┼────────────────────┤
  │ Code Quality │ 1 (1 long modules) │
  ╰──────────────┴────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E015` for the rule's description, hint, and good/bad examples.
  [1]

  $ merlint --build -r E015 --json bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E015","title":"Long Modules","category":"Code Quality","message":"Module is 31 lines long (threshold: 30)","location":{"file":"bad.ml","start":{"line":1,"column":0},"end":{"line":31,"column":0}},"measure":31}],"excluded":[],"reading":[]}
  [1]

The same code split into two modules, each under the bound, passes:
  $ merlint --build -r E015 good.ml good_render.ml
  Dune root: $TESTCASE_ROOT/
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

The default bound is 2000 lines: a module of 2000 lines passes and one of 2001
is flagged.
  $ rm merlint.toml
  $ for i in $(seq 2000); do echo "let v$i = $i"; done > at_bound.ml
  $ for i in $(seq 2001); do echo "let v$i = $i"; done > over_bound.ml
  $ merlint --build -r E015 at_bound.ml over_bound.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 2 files
  
  ✗ Code Quality (1 total issues)
    [E015] Long Modules (1 issue)
    This issue means a module's implementation is too long to hold in mind or to
    review as one unit. Fix it by splitting the module along the concerns it
    mixes, each part with its own interface, and keeping the original module as
    the composition of the parts. Raising the bound or excluding the file does not
    fix it. A module a dune rule generates is skipped: its generator answers for
    it. Tests count: split a long test module by the module or the behaviour each
    group of cases covers.
    - over_bound.ml:1:0: Module is 2001 lines long (threshold: 2000)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────╮
  │ Category     │ Issues             │
  ├──────────────┼────────────────────┤
  │ Code Quality │ 1 (1 long modules) │
  ╰──────────────┴────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E015` for the rule's description, hint, and good/bad examples.
  [1]

A module a dune rule generates is the generator's to keep short: the rule
skips it, as the rules that skip generated sources do.
  $ merlint --build -r E015 gen/generated.ml
  Dune root: $TESTCASE_ROOT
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
