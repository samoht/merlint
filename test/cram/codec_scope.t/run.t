E953 and E955 check a run's own files
======================================

E953 and E955 read the typed tree of each codec module they check. A run about
one file checks the modules of that file and reads no other typed tree, so a
one-file lint costs one read whatever the package holds.

The fixture is one codec package, `doc`, with two libraries: `doc`, whose
top-level module carries a bare `parse` (E953) and a ' value (E955), and
`doc.wire`, whose module carries a ' value (E955).

  $ unset DUNE_BUILD_DIR
  $ (cd monorepo && dune build @check)

A run about `wire.ml` reads its typed tree and no other, and reports there.

  $ merlint --profile -r E953+E955 monorepo/doc/wire/wire.ml > one.out 2>&1
  [1]
  $ awk '$1 == "Typed-tree" { print $3 }' one.out
  1
  $ grep -o 'monorepo/doc/[a-z]*/[a-z]*\.ml:[0-9]*' one.out | sort
  monorepo/doc/wire/wire.ml:1

A run about the package reads both typed trees, once each, and reports in both.

  $ merlint --profile -r E953+E955 monorepo/ > all.out 2>&1
  [1]
  $ awk '$1 == "Typed-tree" { print $3 }' all.out
  2
  $ grep -o 'monorepo/doc/[a-z]*/[a-z]*\.ml:[0-9]*' all.out | sort
  monorepo/doc/lib/doc.ml:1
  monorepo/doc/lib/doc.ml:2
  monorepo/doc/wire/wire.ml:1

A run told which source a change touches names the rules that read it:
E955 reads `wire.ml`'s typed tree, and no rule reads `doc.ml` in a run
about `wire.ml`.

  $ merlint --json -r E953+E955 --reading monorepo/doc/wire/wire.ml monorepo/doc/wire/wire.ml | grep -o '"reading":\[[^]]*\]'
  "reading":["E955"]
  $ merlint --json -r E953+E955 --reading monorepo/doc/lib/doc.ml monorepo/doc/wire/wire.ml | grep -o '"reading":\[[^]]*\]'
  "reading":[]
