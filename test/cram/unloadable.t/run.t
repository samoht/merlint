A tree Dune cannot load names no compiler, so merlint cannot compile its
reader. A rule that reads no facts runs all the same; a run in which a rule
asks the reader for facts is refused, naming why the reader could not start.

The tree is built while Dune can load it, so its units have typed trees, and
then a dune file is broken. A run keeps what the last one left, so every
file is written afresh first:

  $ export XDG_CACHE_HOME=$PWD/cache
  $ rm -rf _build
  $ cat > dune-project <<'X'
  > (lang dune 3.0)
  > X
  $ cat > dune <<'X'
  > (library (name lib))
  > X
  $ cat > lib.mli <<'X'
  > val parse : string -> int
  > X
  $ cat > lib.ml <<'X'
  > let parse s = try int_of_string s with _ -> 0
  > X
  $ dune build @check
  $ cat > dune <<'X'
  > (library (name lib) (no_such_field))
  > X

E400 reads the interface's source, never its facts, so it runs and reports:

  $ merlint -r E400 lib.mli 2>&1 | grep -E '\[E400\]|lib.mli:|Summary'
    [E400] Missing MLI Documentation (1 issue)
    - lib.mli:1:0: Module lib (lib.mli) is missing documentation comment
  Summary: ✗ 1 total issue (applied 1 rule)

E105 asks the reader for the facts of lib.ml, which has a typed tree, so the
run is refused with why no reader started, and nothing is reported:

  $ merlint -r E105 lib.ml 2>&1 | grep -E '^merlint:|Summary' | sed -E 's/: Command failed.*/: .../'
  merlint: the build could not say which compiler it uses: ...
  merlint: nothing was analysed, because merlint has no reader of this tree's typed trees.
  $ merlint -r E105 lib.ml > /dev/null 2>&1; echo $?
  4
