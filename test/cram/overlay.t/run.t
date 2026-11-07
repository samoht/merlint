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

The project index reads the tree's dune, dune-project and opam files through
the overlay too, so a rule that judges a package's metadata judges the overlaid
files. Package a's library links b, a sibling package's library, which a.opam
does not declare:

  $ cd ..
  $ rm -rf p && mkdir -p p/a/lib p/b/lib
  $ echo '(lang dune 3.0)' > p/dune-project
  $ for x in a b; do
  >   echo '(lang dune 3.0)' > p/$x/dune-project
  >   echo 'opam-version: "2.0"' > p/$x/$x.opam
  >   echo 'let x = 1' > p/$x/lib/$x.ml
  > done
  $ echo '(library (name a) (public_name a) (libraries b))' > p/a/lib/dune
  $ echo '(library (name b) (public_name b))' > p/b/lib/dune
  $ echo '(library (name a) (public_name a))' > unlinked
  $ echo 'opam-version: "2.0"
  > depends: ["b"]' > declared
  $ cd p
  $ merlint -r E941 a/lib/a.ml 2>&1 | grep -E -e '- a/' -e 'Summary'
    - a/a.opam:1:0: a uses library b (from package b) via the (libraries ...) of a, but b is missing from a.opam's [depends:]. Add it.
  Summary: ✗ 1 total issue (applied 1 rule)

Read with a dune file that links nothing, or with an opam file that declares
b, it has no finding:

  $ printf '{"Replace": {"a/lib/dune": "%s/../unlinked"}}\n' "$PWD" > ../dune.json
  $ merlint -r E941 --overlay ../dune.json a/lib/a.ml 2>&1 | grep -E -e '- a/' -e 'Summary'
  Summary: ✓ 0 total issues (applied 1 rule)
  $ printf '{"Replace": {"a/a.opam": "%s/../declared"}}\n' "$PWD" > ../opam.json
  $ merlint -r E941 --overlay ../opam.json a/lib/a.ml 2>&1 | grep -E -e '- a/' -e 'Summary'
  Summary: ✓ 0 total issues (applied 1 rule)

A dune file the overlay reads as absent is no entry of its directory, so no
library of a links b:

  $ echo '{"Replace": {"a/lib/dune": ""}}' > ../nodune.json
  $ merlint -r E941 --overlay ../nodune.json a/lib/a.ml 2>&1 | grep -E -e '- a/' -e 'Summary'
  Summary: ✗ 0 total issues (applied 1 rule, 1 file unchecked)

The run that reads the tree's own files after them finds what it found before:
an overlaid scan stores nothing the next run reuses, though the listing it
changed has the same stat as the tree's.

  $ merlint -r E941 a/lib/a.ml 2>&1 | grep -E -e '- a/' -e 'Summary'
    - a/a.opam:1:0: a uses library b (from package b) via the (libraries ...) of a, but b is missing from a.opam's [depends:]. Add it.
  Summary: ✗ 1 total issue (applied 1 rule)

A rule judging a package reads its opam, dune-project and dune files, so
--reading names it for any of them:

  $ merlint -r E941 --json --reading a/lib/dune a/lib/a.ml 2>/dev/null | grep -o '"reading":\[[^]]*\]'
  "reading":["E941"]
  $ merlint -r E941 --json --reading a/a.opam a/lib/a.ml 2>/dev/null | grep -o '"reading":\[[^]]*\]'
  "reading":["E941"]
