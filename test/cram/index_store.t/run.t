The index store is keyed by the code that writes it
===================================================

merlint keeps the partial indexes of the tree under `_build/.project-index/`,
each read back while every path its scan read stats as it did. What decides
whether a stored partial may be read back is the code that wrote it, the
project index and the parsers it calls, not the binary that holds that code.
A merlint rebuilt for a change elsewhere, or the same merlint at another path,
reads what the first one stored and lists no directory.

  $ mkdir -p tree/pkg/lib && cd tree
  $ cat > dune-project <<EOF
  > (lang dune 3.21)
  > EOF
  $ cat > pkg/dune-project <<EOF
  > (lang dune 3.21)
  > (package (name pkg))
  > EOF
  $ touch pkg/pkg.opam
  $ cat > pkg/lib/dune <<EOF
  > (library (name pkg) (public_name pkg))
  > EOF
  $ echo 'let x = 1' > pkg/lib/pkg.ml
  $ echo 'val x : int' > pkg/lib/pkg.mli

The first run scans and stores; the second reads every partial back.

  $ merlint -v pkg/lib/pkg.ml > /dev/null 2>&1
  [1]
  $ merlint -v pkg/lib/pkg.ml 2>&1 | grep -o 'dirs_listed=[0-9]*'
  dirs_listed=0

A copy of the binary, outside the tree so the tree stays as it was, is
another file at another path holding the same code: it reads the same
partials.

  $ cp "$(command -v merlint)" ../merlint-copy
  $ ../merlint-copy -v pkg/lib/pkg.ml 2>&1 | grep -o 'dirs_listed=[0-9]*'
  dirs_listed=0
