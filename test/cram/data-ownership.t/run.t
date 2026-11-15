Dune data_only_dirs defines fixture ownership for explicit --files-from input.
Ordinary unclaimed source still makes the command fail (exit status contract).

  $ mkdir -p sample/test/cases
  $ echo '(lang dune 3.21)' > sample/dune-project
  $ echo '(data_only_dirs cases)' > sample/test/dune
  $ echo 'let invalid : int = "negative typing fixture"' > sample/test/cases/fixture.ml
  $ echo sample/test/cases/fixture.ml > files
  $ merlint -r none --files-from=files > /dev/null 2>&1

A rule input alone does not declare data ownership.

  $ echo '(rule (alias runtest) (deps cases/fixture.ml) (action (echo checked)))' > sample/test/dune
  $ merlint -r none --files-from=files > /dev/null 2>&1
  [2]
