merlint --files-from LIST analyzes each path LIST names, one per line, beside
the FILE|DIR arguments, and --reading-from LIST takes each as a --reading
source: a caller with more paths than a command line holds, a merge queue's
lint over a wide change, names them in a file.

  $ rm -rf t && mkdir -p t/lib
  $ cat > t/dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > t/lib/dune <<'EOF'
  > (library (name mylib))
  > EOF
  $ cat > t/lib/mylib.mli <<'EOF'
  > (** A tiny library. *)
  > 
  > val x : int
  > EOF
  $ cat > t/lib/mylib.ml <<'EOF'
  > let x = 1
  > EOF
  $ cd t

The interface named in a list is read as it is named on the command line:

  $ printf 'lib/mylib.mli\n' > ../list
  $ merlint -r E405 --files-from ../list 2>&1 | grep -E -e '- lib/' -e 'Analyzing' -e 'Summary'
  Analyzing 1 files
    - lib/mylib.mli:3:0: Public value 'x' is missing documentation
  Summary: ✗ 1 total issue (applied 1 rule)

A reading list names the rules that read its sources in the JSON report:

  $ merlint --json -r E405 --files-from ../list --reading-from ../list 2>/dev/null | grep -o '"reading":\[[^]]*\]'
  "reading":["E405"]

A list that names no path is refused with status 4, rather than read as no
argument, which would analyze the whole project:

  $ : > ../empty
  $ merlint -r E405 --files-from ../empty > /dev/null 2>&1
  [4]
  $ merlint -r E405 --files-from ../empty 2>&1 | grep '^merlint:'
  merlint: --files-from ../empty names no path
