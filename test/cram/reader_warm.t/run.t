A run whose tree has typed trees reads their format from their first bytes,
and starts the reader the cache holds for it without asking Dune which
compiler builds the tree: Dune is asked only when the cache has none. A
wrapper in front of Dune records each subcommand it is asked.

  $ export XDG_CACHE_HOME=$PWD/cache
  $ dune build @check
  $ real=$(command -v dune)
  $ mkdir -p _wrap
  $ cat > _wrap/dune <<EOF
  > #!/bin/sh
  > echo "\$1" >> $PWD/dune.log
  > exec $real "\$@"
  > EOF
  $ chmod +x _wrap/dune
  $ export PATH=$PWD/_wrap:$PATH

The first run finds no reader, asks Dune for the compiler and compiles one:

  $ merlint -r E107 bad.ml > /dev/null; echo $?
  1
  $ grep -q '^exec$' dune.log && echo asked
  asked

The second run starts that reader and asks Dune nothing, with the same
finding:

  $ : > dune.log
  $ merlint -r E107 bad.ml | grep -E '^ *- '
    - bad.ml:4:21: A result is discarded by ignore: its Error is dropped
    - bad.ml:5:27: A result is discarded by ignore: its Error is dropped
    - bad.ml:6:29: A result is discarded by ignore: its Error is dropped
    - bad.ml:7:27: A result is discarded by let _ =: its Error is dropped
    - bad.ml:8:27: A result is discarded by let _written =: its Error is dropped
  $ grep -c '^exec$' dune.log
  0
  [1]
