Bad: README.md links to a page that is not there, to a heading its target
does not have and to one of its own it does not have, names a source that is
not there, in a sentence and as a section's heading, and cites a line past the
end of a file and a name the file does not define. A heading that is a path
alone and titles the fenced example under it names the page's example, not the
tree's file, though its directory is there: good/README.md shows
lib/foo_test.ml that way and is clean. The pages are read from the files the
Git index tracks, so each fixture is a repository of regular files.

  $ for d in bad good nested; do cp -RL $d $d.files && rm -rf $d && mv $d.files $d; done
  $ git -C bad init -q && git -C bad add -A
  $ git -C good init -q && git -C good add -A
  $ git -C nested init -q && git -C nested add -A

  $ merlint -r E924 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✗ Documentation (7 total issues)
    [E924] Dead reference in documentation (7 issues)
    A Markdown or odoc page names only what is there: each relative link resolves
    to a file, each #fragment to a heading or anchor of its target, each path
    written as code (`lib/foo.ml`) to a file or directory, and each citation
    (`lib/foo.ml:120`, `lib/foo.ml:decode`) to a line inside the file or a name it
    defines. Point the reference at what the tree holds now, or delete the
    sentence when its subject is gone.
    - bad/README.md:5:0: README.md:5: links to doc/guide.md#install, which no heading of doc/guide.md defines
    - bad/README.md:5:0: README.md:5: links to doc/gone.md, which is not there
    - bad/README.md:6:0: README.md:6: links to #start, which no heading here defines
    - bad/README.md:6:0: README.md:6: names lib/bar.ml, which is not there
    - bad/README.md:7:0: README.md:7: cites lib/foo.ml:encode, which lib/foo.ml does not define
    - bad/README.md:7:0: README.md:7: cites line 9 of lib/foo.ml, which ends at line 2
    - bad/README.md:9:0: README.md:9: names lib/gone.ml, which is not there
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────┬───────────────────────────────────────╮
  │ Category      │ Issues                                │
  ├───────────────┼───────────────────────────────────────┤
  │ Documentation │ 7 (7 dead reference in documentation) │
  ╰───────────────┴───────────────────────────────────────╯
  
  
  Summary: ✗ 7 total issues (applied 1 rule)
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

A package's merlint.toml excludes its verbatim spec copy from E924 wherever
merlint runs from, here the directory above the Dune root: the copy's dead
link is suppressed, and the package's own page is still checked.

  $ merlint -r E924 nested/
  Dune root: $TESTCASE_ROOT/nested/
  Running merlint analysis...
  
  Analyzing 0 files
  
  ! 1 issues suppressed by merlint.toml exclusions:
    [E924] 1 suppressed
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✗ Documentation (1 total issues)
    [E924] Dead reference in documentation (1 issue)
    A Markdown or odoc page names only what is there: each relative link resolves
    to a file, each #fragment to a heading or anchor of its target, each path
    written as code (`lib/foo.ml`) to a file or directory, and each citation
    (`lib/foo.ml:120`, `lib/foo.ml:decode`) to a line inside the file or a name it
    defines. Point the reference at what the tree holds now, or delete the
    sentence when its subject is gone.
    - nested/pkg/README.md:1:0: pkg/README.md:1: links to notes.md, which is not there
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────┬───────────────────────────────────────╮
  │ Category      │ Issues                                │
  ├───────────────┼───────────────────────────────────────┤
  │ Documentation │ 1 (1 dead reference in documentation) │
  ╰───────────────┴───────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E924` for the rule's description, hint, and good/bad examples.
  [1]
