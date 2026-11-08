Test bad example - a cram page named after the alias @check:
  $ merlint -r E529 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 0 files
  
  [1]

Test good example - a cram page named after what it tests:
  $ merlint -r E529 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 0 files
  
