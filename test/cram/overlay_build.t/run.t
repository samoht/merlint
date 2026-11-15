An overlay changes what is analyzed, while a rebuild targets the live tree.
The live module is a library; the overlay describes its old executable and
an old source that cannot type against the current imports. Merlint reports
that source as unchecked, with no build failure or fabricated old target.

  $ mkdir -p t/lib
  $ cp project t/dune-project
  $ cp live.dune t/lib/dune
  $ cp live.source t/lib/test_cli.ml
  $ cp test.source t/lib/test.ml
  $ cd t
  $ merlint --json -r E105 --overlay ../overlay.json lib/test_cli.ml >report.json 2>diagnostics; status=$?; python3 ../report.py report.json; echo "exit: $status"
  build_failure: none
  unchecked: lib/test_cli.ml
  failed_checks: none
  exit: 2

The same repair builds the current library. Reading its real source succeeds.

  $ merlint --json -r E105 lib/test_cli.ml >report.json 2>diagnostics; status=$?; python3 ../report.py report.json; echo "exit: $status"
  build_failure: none
  unchecked: none
  failed_checks: none
  exit: 0
