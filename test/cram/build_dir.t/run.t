merlint's repair build writes where its rules read. The rules read the
typedtrees of the default context under Dune's build directory for the root,
which is [_build] unless DUNE_BUILD_DIR names another for the root this
process was started in (Dune.Root.build_dir). The Dune merlint starts is given
that directory with --build-dir, so the artefacts it builds are the ones read.

  $ unset DUNE_BUILD_DIR
  $ here=$(pwd)

The project is written here rather than committed beside this transcript,
because the sandbox keeps whatever a test leaves behind. E205 resolves the
module a name comes from, which only a typedtree answers; nothing is built, so
the finding is reported only once the repair build has put a typedtree where
merlint reads it.

  $ mkdir -p t/lib t/app
  $ cat > t/dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > t/lib/dune <<'EOF'
  > (library
  >  (name mylib))
  > EOF
  $ cat > t/lib/mylib.ml <<'EOF'
  > let p () = Printf.printf "x\n"
  > EOF
  $ cat > t/app/dune <<'EOF'
  > (executable
  >  (name runner)
  >  (modules runner helper))
  > EOF
  $ cat > t/app/runner.ml <<'EOF'
  > let () = Helper.run ()
  > EOF
  $ cat > t/app/helper.ml <<'EOF'
  > let run () = Printf.printf "x\n"
  > EOF
  $ cp -R t u
  $ cat > u/lib/dune <<'EOF'
  > (library
  >  (name other))
  > EOF
  $ mv u/lib/mylib.ml u/lib/other.ml
  $ cd t

A build directory outside the root has no path below it to name, so the
requests are the source directories' own:

  $ export DUNE_BUILD_DIR=$here/out
  $ merlint -v -r E205 lib/mylib.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/t/' --build-dir '$TESTCASE_ROOT/out' '@lib/check'
  $ test -f ../out/default/lib/.mylib.objs/byte/mylib.cmt
  $ test ! -e _build/default
  $ merlint -r E205 lib/mylib.ml | grep -e '^Dune root' -e 'lib/mylib.ml:'
  Dune root: $TESTCASE_ROOT/t
    - lib/mylib.ml:1:11: Consider using Fmt module instead of Printf for better formatting

An executable helper's typedtree is built in the object directory of the
stanza that owns it, named the same way, and no executable is linked:

  $ merlint -v -r E205 app/helper.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/t/' --build-dir '$TESTCASE_ROOT/out' '@app/check' 'app/.runner.eobjs/byte/dune__exe__Helper.cmt'
  $ test -f ../out/default/app/.runner.eobjs/byte/dune__exe__Helper.cmt
  $ test ! -e ../out/default/app/runner.exe
  $ test ! -e _build/default

A relative build directory is below the root, and the requests name its
default context:

  $ export DUNE_BUILD_DIR=rel
  $ merlint -v -r E205 lib/mylib.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/t/' --build-dir 'rel' '@rel/default/lib/check'
  $ test -f rel/default/lib/.mylib.objs/byte/mylib.cmt
  $ test ! -e _build/default

DUNE_BUILD_DIR belongs to the root this process was started in, here the
directory above the two projects, where the runs below start. Another root
keeps its own [_build], where merlint reads its typedtrees, and the Dune
started for it builds there too rather than in the directory the variable
names:

  $ cd ..
  $ export DUNE_BUILD_DIR=$here/out
  $ merlint -v -r E205 u/lib/other.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/u/' --build-dir '_build' '@_build/default/lib/check'
  $ test -f u/_build/default/lib/.other.objs/byte/other.cmt
  $ test ! -e out/default/lib/.other.objs
  $ merlint -r E205 u/lib/other.ml | grep -e '^Dune root' -e 'lib/other.ml:'
  Dune root: $TESTCASE_ROOT/u
    - u/lib/other.ml:1:11: Consider using Fmt module instead of Printf for better formatting
