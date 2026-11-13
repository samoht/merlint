E956 flags a (libraries ...) entry none of whose compilation units appear
in the imports the compiler recorded for the stanza's units.

The bad fixture is the probe/wire incident in miniature: the consumer
stanza links [spy] and [wire]; [spy] is a wrapped library with an internal
[wire.ml] (unit [Spy__Wire]); the consumer genuinely uses the [wire]
codec's entry unit [Wire] and mentions the token "Wire" in a comment, but
never imports any unit of [spy]. A text-based module-reference scan
credits spy with the comment token; the import record does not.

Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build --json -r E956 bad/
  {"project_root":"$TESTCASE_ROOT/bad/","files_analyzed":4,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E956","title":"Dead library dependency","category":"Project Structure","message":"spy is linked by stanza consumer but never imported: no compilation unit of spy appears in the stanza's .cmt imports. Remove it from (libraries ...).","location":{"file":"bad/consumer/dune","start":{"line":1,"column":0},"end":{"line":1,"column":0}}}],"excluded":[],"reading":[]}
  [1]

Test good example - both libraries are imported by the consumer, and the
umbrella library (re_export ...)s them to its dependents without importing
them itself. A separate consumer imports [Spy__.Wire] through its internal
alias without using the public [Spy] entry unit; the dependency is needed
for that compiling import as well:
An additional consumer links only [carrier_two], which re-exports the empty
[carrier_one], which re-exports [pkg.wire]. The compiling consumer imports
[Wire] without importing either empty carrier. Disabling implicit transitive
dependencies proves those re-exports supply the import. Their dependency is
live even though no carrier wrapper appears in the consumer's typed imports.
The [copied] test stanza compiles two modules that are no source file of its
directory: [codec.ml], brought in by a [(copy_files ...)] glob, imports
[wire], and [generated.ml], written by a rule, imports [spy]. Its own
[copied.ml] imports neither, so both entries are live only through units the
stanza's object directory holds.

Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E956 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 9 files
  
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

A narrowed run must reach the same verdict as the whole-project one. Here the
dead entry's provider is the [pkg] package in [narrow/provider/], a project of
the workspace outside the [narrow/bad/] directory the run was given: the run's
own index knows [pkg.spy] from the provider census but never read its units,
and an entry whose provider was never read is not an entry whose provider has
no unit. The rule resolves entries against the project's own index, so the
stanza it was given is judged the same either way.

  $ merlint --build --json -r E956 narrow/bad/
  {"project_root":"$TESTCASE_ROOT/narrow","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E956","title":"Dead library dependency","category":"Project Structure","message":"pkg.spy is linked by stanza consumer but never imported: no compilation unit of pkg.spy appears in the stanza's .cmt imports. Remove it from (libraries ...).","location":{"file":"narrow/bad/dune","start":{"line":1,"column":0},"end":{"line":1,"column":0}}}],"excluded":[],"reading":[]}
  [1]
