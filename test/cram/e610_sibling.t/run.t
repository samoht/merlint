A test whose library module lives in a sibling package has a library module
===========================================================================

E610 asks whether the project provides the library module a test file names.
That question is about the whole project, and a run asked about one file used to
answer it from an index scanned for that file alone: a package next door was
never walked, so a module it provides read as a module nobody provides. The
finding was then about the scope the question was asked in and not about the
tree, and it fired on a correct project.

The fixture is a workspace of two packages, each with its own `dune-project`,
which is what makes the scan narrow: `monorepo/widgets` provides
`widgets/lib/gauge.ml` and `monorepo/app` holds the test that exercises it.

  $ cd monorepo && dune build @check

`app/test/test_gauge.ml` exercises `Widgets.Gauge`, whose source is in the
sibling package. Asked about the whole workspace, E610 says nothing:

  $ merlint --build -r E610 . | grep -c "library module 'gauge.ml' not found"
  0
  [1]

Asked about that one file, it says the same thing, because the answer is a
property of the project and not of the question's scope:

  $ merlint --build -r E610 app/test/test_gauge.ml | grep -c 'E610'
  0
  [1]
  $ merlint --build -r E610 app/test/test_gauge.ml > /dev/null; echo "exit $?"
  exit 0

The same holds for a module in the test's own package, which is the case that
worked either way and is the control here: a reading that went silent for
everything would pass the two above and mean nothing.

  $ merlint --build -r E610 app/test/test_screen.ml | grep -c 'E610'
  0
  [1]

AND THE RULE STILL FIRES. `app/test/test_nowhere.ml` names `nowhere.ml`, which
no package in this workspace provides, and it is reported at file scope and at
workspace scope alike:

  $ merlint --build -r E610 app/test/test_nowhere.ml | grep -c "library module 'nowhere.ml' not found"
  1
  $ merlint --build -r E610 app/test/test_nowhere.ml > /dev/null; echo "exit $?"
  exit 1
  $ merlint --build -r E610 . | grep -c "library module 'nowhere.ml' not found"
  1
