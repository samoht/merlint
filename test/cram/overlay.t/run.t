merlint --overlay FILE reads a file as another file holds it, the overlay of
`go build -overlay` (go help build): a JSON object whose Replace member maps
each path, absolute or relative to the working directory, to the file holding
the contents to read in its place, or to the empty string for a path left out
of the run. A caller compares two versions of a tree's sources over one build
of the tree, as a merge queue's lint compares a change with its target.

The project is written here rather than committed beside this transcript. Its
interface documents its one value, so E405 finds nothing in it, and before.mli
is the same interface without that documentation:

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
  > (** [x] is one. *)
  > EOF
  $ cat > t/lib/mylib.ml <<'EOF'
  > let x = 1
  > EOF
  $ cat > before.mli <<'EOF'
  > (** A tiny library. *)
  > 
  > val x : int
  > EOF
  $ cd t

As the tree holds it, the interface has no finding:

  $ merlint -r E405 lib/mylib.mli 2>&1 | grep -E -e '- lib/' -e 'Summary'
  Summary: ✓ 0 total issues (applied 1 rule)

Read as before.mli holds it, it has one, reported at the tree's path:

  $ cat > ../relative.json <<'EOF'
  > {"Replace": {"lib/mylib.mli": "../before.mli"}}
  > EOF
  $ merlint -r E405 --overlay ../relative.json lib/mylib.mli 2>&1 | grep -E -e '- lib/' -e 'Summary'
    - lib/mylib.mli:3:0: Public value 'x' is missing documentation
  Summary: ✗ 1 total issue (applied 1 rule)

An absolute path names the same file:

  $ printf '{"Replace": {"%s/lib/mylib.mli": "%s/../before.mli"}}\n' "$PWD" "$PWD" > ../absolute.json
  $ merlint -r E405 --overlay ../absolute.json lib/mylib.mli 2>&1 | grep -E -e '- lib/' -e 'Summary'
    - lib/mylib.mli:3:0: Public value 'x' is missing documentation
  Summary: ✗ 1 total issue (applied 1 rule)

A path whose replacement is empty is left out of the run, as a file the other
version lacks:

  $ cat > ../absent.json <<'EOF'
  > {"Replace": {"lib/mylib.mli": ""}}
  > EOF
  $ merlint -r E405 --overlay ../absent.json lib 2>&1 | grep -E 'Analyzing'
  Analyzing 1 files
  $ merlint -r E405 lib 2>&1 | grep -E 'Analyzing'
  Analyzing 2 files

An overlay of another shape is refused, with status 4, before anything is
read:

  $ echo '{"Replace": {"lib/mylib.mli": 1}}' > ../wrong.json
  $ merlint -r E405 --overlay ../wrong.json lib/mylib.mli 2>&1 | grep -c '^merlint: overlay ../wrong.json'
  1
  $ merlint -r E405 --overlay ../wrong.json lib/mylib.mli > /dev/null 2>&1
  [4]
