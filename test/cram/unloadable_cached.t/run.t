The reader reads a tree's typed trees and parses its sources, so every rule
needs it. A tree Dune cannot load is linted by the reader the cache holds for
its typed trees' format, which starts without asking Dune; with no such
reader, Dune cannot name the compiler to compile one, and a run in which a
rule asks the reader anything is refused, naming why.

The tree is built while Dune can load it, the reader is compiled for it, and
then a dune file is broken. A run keeps what the last one left, so every
file is written afresh first:

  $ export XDG_CACHE_HOME=$PWD/cache
  $ rm -rf _build cache cold
  $ cat > dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > dune <<'EOF'
  > (library (name lib))
  > EOF
  $ cat > lib.mli <<'EOF'
  > val parse : string -> int
  > EOF
  $ cat > lib.ml <<'EOF'
  > let parse s = try int_of_string s with _ -> 0
  > EOF
  $ dune build @check
  $ merlint -r E105 lib.ml > /dev/null; echo $?
  1
  $ cat > dune <<'EOF'
  > (library (name lib) (no_such_field))
  > EOF

With the reader cached, E405, which reads the declarations and doc comments
of the interface's parse, and E105, which reads the implementation's facts,
both run and report:

  $ merlint -r E405 lib.mli 2>&1 | grep -E '\[E405\]|lib.mli:|Summary'
    [E405] Missing Value Documentation (1 issue)
    - lib.mli:1:0: Public value 'parse' is missing documentation
  Summary: ✗ 1 total issue (applied 1 rule)
  $ merlint -r E105 lib.ml 2>&1 | grep -E '\[E105\]|Summary'
    [E105] Catch-all Exception Handler (1 issue)
  Summary: ✗ 1 total issue (applied 1 rule)

With an empty cache, E405 asks the reader for a parse, so the run is refused
with why no reader started, and nothing is reported:

  $ export XDG_CACHE_HOME=$PWD/cold
  $ merlint -r E405 lib.mli 2>&1 | grep -E '^merlint:|Summary' | sed -E 's/: Command failed.*/: .../'
  merlint: the build could not say which compiler it uses: ...
  merlint: nothing was analysed, because merlint has no reader of this tree's typed trees.
  $ merlint -r E405 lib.mli > /dev/null 2>&1; echo $?
  4
