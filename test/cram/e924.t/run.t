Bad: README.md links to a page that is not there, to a heading its target
does not have and to one of its own it does not have, names a source that is
not there, and cites a line past the end of a file and a name the file does
not define. The pages are read from the files the Git index tracks, so each
fixture is a repository of regular files.

  $ for d in bad good; do cp -RL $d $d.files && rm -rf $d && mv $d.files $d; done
  $ git -C bad init -q && git -C bad add -A
  $ git -C good init -q && git -C good add -A

  $ merlint -r E924 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✗ Documentation (6 total issues)
    [E924] Dead reference in documentation (6 issues)
    A Markdown or odoc page names only what is there: each relative link resolves
    to a file, each #fragment to a heading or anchor of its target, each path
    written as code (`lib/foo.ml`) to a file or directory, and each citation
    (`lib/foo.ml:120`, `lib/foo.ml:decode`) to a line inside the file or a name it
    defines. Point the reference at what the tree holds now, or delete the
    sentence when its subject is gone.
    - README.md:5:0: README.md:5: links to doc/guide.md#install, which no heading of doc/guide.md defines
    - README.md:5:0: README.md:5: links to doc/gone.md, which is not there
    - README.md:6:0: README.md:6: links to #start, which no heading here defines
    - README.md:6:0: README.md:6: names lib/bar.ml, which is not there
    - README.md:7:0: README.md:7: cites lib/foo.ml:encode, which lib/foo.ml does not define
    - README.md:7:0: README.md:7: cites line 9 of lib/foo.ml, which ends at line 2
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────┬───────────────────────────────────────╮
  │ Category      │ Issues                                │
  ├───────────────┼───────────────────────────────────────┤
  │ Documentation │ 6 (6 dead reference in documentation) │
  ╰───────────────┴───────────────────────────────────────╯
  
  
  Summary: ✗ 6 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E924` for the rule's description, hint, and good/bad examples.
  [1]
  $ merlint -r E924 good/
  Dune root: $TESTCASE_ROOT/good/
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
