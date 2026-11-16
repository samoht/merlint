--build warms what a project rule says it reads beyond the run's own files
==========================================================================

`merlint --build` warms Dune's check alias for what the run was asked to
analyse (build.t). A project rule may read a typed tree beyond that set, and
says so through `Rule.reads`; the engine asks every enabled project rule once
the analysis set is fixed and before any rule reads, and `--build` then asks
dune for the check alias of the directory of each such source beside the
scopes the command line named. Each read then finds the artefact the build
left rather than typechecking the source, or being refused it, or skipping.

Two rules declare reads here. E610 asks whether the project provides the
library module a test names, and the project's index answers for most tests:
the module is a file of some library, or one the test stanza's own libraries
provide. A test the index does not settle is answered from a reference scan
over the typed tree of every source of the libraries its stanza links, those
it names and those they reach, since a module defined inside another
compilation unit is named nowhere but that unit's typed tree, and a library
the test does not link holds no module it can exercise; that scan is E610's
reads, it is made only for such a test, and it holds one typed tree at a
time.
E715 reads the fuzz runner of every test and executable stanza, to see that it
names every fuzz module beside it, and skips a runner it cannot read.

The fixture is three packages, each with its own `dune-project`: `app` holds
the tests and a fuzz runner, `widgets` the library one test exercises, and
`gadgets` a library nothing under `app` depends on, so `app`'s own check
alias builds nothing of it.

  $ unset DUNE_BUILD_DIR
  $ cd monorepo

A run over a library source holds no test file, so E610 has nothing to check
and never asks for the whole project's index: the one index it builds is the
scoped one.

  $ merlint -v --build -r E610 app/lib/screen.ml 2>&1 | grep -c '^\[merlint\] Project_index.build'
  1

E610 over a test file and E956 over any library stanza ask the whole
project's index, while every rule reports over the run's own. Both come from
one scan of the tree: the run's index is a view of the same partials, so the
log prints one build,

  $ merlint -v -r E610+E956 app/test/test_nowhere.ml 2>&1 | grep -c '^\[merlint\] Project_index.build'
  1

and a rule that reports over the run's packages finds what it found over a
scan of its own:

  $ merlint -r E718 app/test/test_nowhere.ml 2>&1 | grep -e '^  - '
    - app/fuzz/dune:1:0: Fuzz directory 'app/fuzz/' is missing --gen-corpus in fuzz dune rule

`test_gauge.ml` names `gauge.ml`, which the sibling package provides, so the
index settles it: the run asks dune for the test's own directory and reads no
typed tree at all.

  $ merlint -v --build -r E610 app/test/test_gauge.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/monorepo/' --build-dir '_build' '@_build/default/app/test/check'
  $ merlint -v --build -r E610 app/test/test_gauge.ml 2>&1 | grep -o 'cmt_reads=[0-9]* typechecks=[0-9]*'
  cmt_reads=0 typechecks=0
  $ merlint -v --build -r E610 app/test/test_gauge.ml 2>&1 | grep -o 'Reader stats: .*'
  Reader stats: facts=0 unusable=0 signatures=0

`test_nowhere.ml` names `nowhere.ml`, which no package provides, so the
reference scan answers for it: the run asks dune for the directory of every
source of the libraries the test links beside the test's own, and not for
`gadgets`, which it does not link,

  $ merlint -v --build -r E610 app/test/test_nowhere.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/monorepo/' --build-dir '_build' '@_build/default/app/test/check' '@_build/default/app/lib/check' '@_build/default/widgets/lib/check'

every one of those reads finds its artefact,

  $ merlint -v --build -r E610 app/test/test_nowhere.ml 2>&1 | grep -o 'cmt_misses=[0-9]*'
  cmt_misses=0
  $ merlint -v --build -r E610 app/test/test_nowhere.ml 2>&1 | grep -o 'unusable=[0-9]*'
  unusable=0

AND THE RULE STILL FIRES, with a reading that is complete: `nowhere.ml` is
absent from every library the test links, not unread in one.

  $ merlint --build -r E610 app/test/test_nowhere.ml | grep 'nowhere.ml'
    - app/test/test_nowhere.ml:1:0: Test file exists but corresponding library module 'nowhere.ml' not found

A check alias is recursive, so a read under a named scope is not asked for
beside it (`app/lib` under `app` here), and the whole project, asked for by
naming nothing, is the bare alias alone:

  $ merlint -v --build -r E610 app app/test/test_nowhere.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/monorepo/' --build-dir '_build' '@_build/default/app/check' '@_build/default/app/test/check' '@_build/default/widgets/lib/check'
  $ merlint -v --build -r E610 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/monorepo/' --build-dir '_build' '@_build/default/check'

E715 reads `app/fuzz/fuzz.ml` whatever file of `app` the run is about, so a run
over the library source asks dune for the runner's directory beside the
source's own, and reads the runner rather than skipping it:

  $ merlint -v --build -r E715 app/lib/screen.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/monorepo/' --build-dir '_build' '@_build/default/app/lib/check' '@_build/default/app/fuzz/check'
  $ merlint -v --build -r E715 app/lib/screen.ml 2>&1 | grep -o 'cmt_hits=[0-9]* cmt_misses=[0-9]*'
  cmt_hits=1 cmt_misses=0
  $ merlint -v --build -r E715 app/lib/screen.ml 2>&1 | grep -o 'facts=[0-9]* unusable=[0-9]*'
  facts=1 unusable=0
