E957 flags a source file whose SPDX-License-Identifier names a licence the
license field of the opam package that owns it does not declare.

The fixture has three packages: lspec (Apache-2.0, the part adapted from
another project), lcore (ISC) and lmixed (Apache-2.0 AND ISC). In the bad
fixture, lspec's module was relicensed to ISC, lcore's test carries
Apache-2.0, and one of lcore's modules carries ISC AND MIT, whose MIT
lcore does not declare; lmixed's files carry either licence, one of them with an
exception, and core/plain.ml carries no header, so none of those is
flagged.

Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build --json -r E957 bad/
  {"project_root":"$TESTCASE_ROOT/bad/","files_analyzed":8,"rules_applied":1,"total_issues":3,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E957","title":"Source licence outside its package's licence","category":"Project Structure","message":"SPDX-License-Identifier: ISC AND MIT is outside the licence of package lcore (ISC)","location":{"file":"bad/core/extra.ml","start":{"line":3,"column":0},"end":{"line":3,"column":0}}},{"code":"E957","title":"Source licence outside its package's licence","category":"Project Structure","message":"SPDX-License-Identifier: ISC is outside the licence of package lspec (Apache-2.0)","location":{"file":"bad/spec/lspec.ml","start":{"line":3,"column":0},"end":{"line":3,"column":0}}},{"code":"E957","title":"Source licence outside its package's licence","category":"Project Structure","message":"SPDX-License-Identifier: Apache-2.0 is outside the licence of package lcore (ISC)","location":{"file":"bad/test/test.ml","start":{"line":3,"column":0},"end":{"line":3,"column":0}}}],"excluded":[],"reading":[]}
  [1]

Test good example - every header names a licence its package declares. A
private library, helpers, is installed by no package, so the ISC header it
carries is not held to the licence of lspec, whose test links it:
Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E957 good/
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
