An unqualified module-artifact lookup is ambiguous when separate declarations
both own Shared. Direct executable builds can use separate object directories;
this check alias specifically requests the module artifact.

  $ dune build --root bad @check > ownership.txt 2>&1
  [1]

E620 answers the ownership question directly from the source declarations,
including projects Dune cannot compile because of that conflict:

  $ merlint -r E620 bad/ > bad.txt
  [1]
  $ rg 'Test declarations' bad.txt
    - bad/test/dune:1:0: Test declarations 'test' and 'test_extra' claim the same modules: shared

Build and execute the valid native fixtures. The independent processes retain
exact command-line arguments, accepted exits, and adjacent golden output; the
single grouped declaration intentionally shares its helper. The existing
copy_files fixture still compiles the same source in distinct directories.

  $ dune build --root good @check > good-build.txt 2>&1
  $ dune runtest --root good > native-tests.txt 2>&1
  $ merlint --build -r E620 good/ > good.txt
  $ rg Summary good.txt
  Summary: ✓ 0 total issues (applied 1 rule)
