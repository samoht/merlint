A source edited since its last build has no artefact that describes it, so
merlint typechecks it against the directories the build system names for its
stanza. Those must be the directories the compiler itself reads. A library's
private modules are kept out of its public interface directory, and Dune hands
a consumer that directory as an include and the library's object directory as
a hidden one (-H): a public module may alias a private one, and typing a use
of that alias needs the private module's interface. Dune's Merlin
configuration names the public directory and not the hidden one, so the
typecheck of a consumer that uses such an alias is refused, although the
compiler accepts the same source. The compiler's own load path, recorded in
the stanza's .cmt, names both.

Each run below spawns a Dune of its own, which must build this sandbox in this
sandbox whatever build directory the developer running the suite picked for the
outer one:

  $ unset DUNE_BUILD_DIR

Two libraries each define a module Foo, with different types. In core, Foo is
private, and the public module Pub re-exports it as an alias. In app, Foo uses
core's through that alias, reading a field of a record its own Foo does not
have:

  $ rm -rf t && mkdir -p t/core t/app
  $ cat > t/dune-project <<'EOF'
  > (lang dune 3.17)
  > EOF
  $ cat > t/core/dune <<'EOF'
  > (library
  >  (name core)
  >  (private_modules foo))
  > EOF
  $ cat > t/core/foo.ml <<'EOF'
  > type status = { stale : bool; inputs : string list }
  > 
  > let status () = { stale = false; inputs = [] }
  > EOF
  $ cat > t/core/pub.ml <<'EOF'
  > module Foo = Foo
  > EOF
  $ cat > t/app/dune <<'EOF'
  > (library
  >  (name app)
  >  (libraries core))
  > EOF
  $ cat > t/app/foo.ml <<'EOF'
  > type t = int
  > 
  > let stale () = (Core.Pub.Foo.status ()).stale
  > EOF
  $ dune build --root t 2>&1

The build accepts both. Each source is then edited:

  $ echo '(* edited *)' >> t/core/foo.ml
  $ echo '(* edited *)' >> t/app/foo.ml

Neither artefact describes its source now, so both sources are typechecked:

  $ merlint -v -r E205 t/core/foo.ml t/app/foo.ml 2>&1 | grep -o -e 'cmt_hits=[0-9]*' -e 'typechecks=[0-9]*'
  cmt_hits=0
  typechecks=2

Each Foo is typed against its own library, the alias included, and both are
checked: no file is refused and none is left unchecked.

  $ merlint -v -r E205 t/core/foo.ml t/app/foo.ml 2>&1 | grep -e 'refused' -e 'could not be checked'
  [1]
  $ merlint -r E205 t/core/foo.ml t/app/foo.ml | grep 'Summary'
  Summary: ✓ 0 total issues (applied 1 rule)

A source whose artefact no longer describes it is unread, and nothing types it
in place: merlint builds both, and each Foo is read from the artefact its own
library's build wrote, the alias resolved as the compiler resolved it. No file
is refused and none is left unchecked:

  $ echo '(* edited again *)' >> t/core/foo.ml
  $ echo '(* edited again *)' >> t/app/foo.ml
  $ merlint -r E205 t/core/foo.ml t/app/foo.ml 2>&1 | grep -e 'Building' -e 'refused' -e 'could not be checked' -e 'Summary'
  Building the 2 files above, then analysing them again.
  Summary: ✓ 0 total issues (applied 1 rule)
