merlint reads typed trees through a reader the tree's own compiler compiles,
kept in a cache keyed by the compiler's typed-tree format and the reader's
source. Paths below print the format as MAGIC and the source's digest as
DIGEST.

  $ export XDG_CACHE_HOME=$PWD/cache
  $ dune build @check
  $ normalise () { sed -E 's/Caml1999T[0-9]+/MAGIC/; s/[0-9a-f]{32}/DIGEST/'; }

The cache is empty before the first run:

  $ test -e cache/merlint; echo $?
  1

The first run compiles the reader, keeps it in the cache and reads the tree
with it:

  $ merlint -r E107 bad.ml > /dev/null; echo $?
  1
  $ find cache/merlint -type f | normalise
  cache/merlint/readers/MAGIC/DIGEST
  $ reader=$(echo cache/merlint/readers/*/*)
  $ $reader identify | normalise
  MAGIC/DIGEST

The second run finds it and compiles nothing: the file is the same one, which
a reader compiled again and renamed onto the path would not be.

  $ ls -i $reader | awk '{print $1}' > first
  $ merlint -r E107 bad.ml > /dev/null; echo $?
  1
  $ ls -i $reader | awk '{print $1}' | cmp -s - first && echo same reader
  same reader

A reader cut short or overwritten does not identify, and the next run compiles
it again and replaces it:

  $ printf 'garbage' > $reader
  $ merlint -r E107 bad.ml > /dev/null; echo $?
  1
  $ $reader identify | normalise
  MAGIC/DIGEST
  $ find cache/merlint -type f | normalise
  cache/merlint/readers/MAGIC/DIGEST
