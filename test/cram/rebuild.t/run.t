A rule that reads a typedtree reads it out of a build artefact, or out of a
typecheck of the source where no artefact describes the source as it is now.
Where the build system can offer neither -- nothing here has ever been built,
so nothing says what to type the file against -- those rules do not run at all.
Reporting that as "no issues" reports a rule set that silently shrank, so
merlint builds what it was asked to read and analyses it again. Refusing is
what is left when the build changes nothing.

Each run below spawns a Dune of its own, which must build this sandbox in this
sandbox whatever build directory the developer running the suite picked for the
outer one:

  $ unset DUNE_BUILD_DIR

The project is written here rather than committed beside this transcript,
because the sandbox keeps whatever a test leaves behind:

  $ rm -rf t && mkdir -p t/lib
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

E205 resolves the module a name comes from, which only a typedtree answers.
Nothing is built, so the first pass reads nothing; merlint builds the directory
holding the file and reads it again, and the finding that was invisible is
reported:

  $ merlint -r E205 t/lib/mylib.ml
  Dune root: $TESTCASE_ROOT/t
  ! [merlint.engine] 1 file has no typedtree: a stanza compiles it, but this build tree holds no artefact for it, so the rules that read a typedtree were skipped. A build of the stanza produces one.
  ! $TESTCASE_ROOT/t/lib/mylib.ml
  Building the file above, then analysing it again.
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✗ Code Style (1 total issues)
    [E205] Consider Using Fmt Module (1 issue)
    The Fmt module provides a more modern and composable approach to formatting.
    It offers better type safety and cleaner APIs compared to Printf/Format
    modules.
    - t/lib/mylib.ml:1:11: Consider using Fmt module instead of Printf for better formatting
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭────────────┬─────────────────────────────────╮
  │ Category   │ Issues                          │
  ├────────────┼─────────────────────────────────┤
  │ Code Style │ 1 (1 consider using fmt module) │
  ╰────────────┴─────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E205` for the rule's description, hint, and good/bad examples.
  [1]

The artefacts are there now, so the next run reads them and builds nothing:

  $ merlint -v -r E205 t/lib/mylib.ml 2>&1 | grep '^Running: ' | wc -l | tr -d ' '
  0

One build, and only for the directory holding the file. A run that repairs
itself asks Dune for the same alias a run given [--build] asks for:

  $ rm -rf t/_build
  $ merlint -v -r E205 t/lib/mylib.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/t/' --build-dir '_build' '@_build/default/lib/check'

A run given [--build] has already had its build. The repair does not run a
second one on top of it:

  $ rm -rf t/_build
  $ merlint -v --build -r E205 t/lib/mylib.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/t/' --build-dir '_build' '@_build/default/lib/check'

An executable helper's typedtree is the byte compile of its module, in the
object directory of the stanza that owns it. The directory check alias asks
Dune for it, and the exact target names it whatever the alias holds. Neither
is the executable, whose link would compile the whole closure natively for a
typedtree the byte compile writes:

  $ mkdir -p t/app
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
  $ rm -rf t/_build
  $ merlint -v -r E205 t/app/helper.ml 2>&1 | grep '^Running: '
  Running: dune build --root '$TESTCASE_ROOT/t/' --build-dir '_build' '@_build/default/app/check' '_build/default/app/.runner.eobjs/byte/dune__exe__Helper.cmt'
  $ test ! -e t/_build/default/app/runner.exe

A build tree can lose an artefact its stanza still names. Built once, then
stripped of the executable's typedtrees, the helper has a stanza and no
artefact, and the warning says that rather than that no stanza compiles it:

  $ dune build --root t ./app/runner.exe 2>/dev/null
  $ rm -rf t/_build/default/app/.runner.eobjs/byte
  $ merlint -r E205 t/app/helper.ml 2>&1 | sed -n '2,3p'
  ! [merlint.engine] 1 file has no typedtree: a stanza compiles it, but this build tree holds no artefact for it, so the rules that read a typedtree were skipped. A build of the stanza produces one.
  ! $TESTCASE_ROOT/t/app/helper.ml

Merlint reads typedtrees from Dune's default context, so repairing one must not
build every other context in the workspace. A release-only check action makes
that otherwise invisible extra work observable:

  $ cat > t/dune-workspace <<'EOF'
  > (lang dune 3.21)
  > (context default)
  > (context
  >  (default
  >   (name release)))
  > EOF
  $ cat >> t/lib/dune <<'EOF'
  > (rule
  >  (alias check)
  >  (enabled_if (= %{context_name} release))
  >  (action (write-file release-was-built "")))
  > EOF
  $ rm -rf t/_build
  $ merlint -r E205 t/lib/mylib.ml >/dev/null 2>&1
  [1]
  $ test ! -e t/_build/release/lib/release-was-built

Refusing is what is left when a build cannot produce the artefact. This project
names a library that does not exist, so Dune can configure nothing for it and
no build merlint runs will change that:

  $ rm -rf u && mkdir -p u/lib
  $ cat > u/dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > u/lib/dune <<'EOF'
  > (library
  >  (name ulib)
  >  (libraries no-such-library-anywhere))
  > EOF
  $ cat > u/lib/ulib.ml <<'EOF'
  > let parse s = try int_of_string s with _ -> 0
  > EOF

E105 runs in the shared typedtree pass, so a file without one is a file it did
not examine. merlint builds, the build fails, and there is no second pass: a
project that does not build is refused at once, with what dune said about it,
rather than analysed against artefacts that describe something else. No verdict
is printed, because none was computed -- the catch-all handler in the source is
neither reported nor called clean.

  $ merlint -r E105 u/lib/ulib.ml
  Dune root: $TESTCASE_ROOT/u
  ! [merlint.engine] 1 file has no typedtree: a stanza compiles it, but this build tree holds no artefact for it, so the rules that read a typedtree were skipped. A build of the stanza produces one.
  ! $TESTCASE_ROOT/u/lib/ulib.ml
  Building the file above, then analysing it again.
  merlint: the project does not build: Command failed with exit code 1: Entering directory '$TESTCASE_ROOT/u'
  File "lib/dune", line 3, characters 12-36:
  3 |  (libraries no-such-library-anywhere))
                  ^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Library "no-such-library-anywhere" not found.
  -> required by library "ulib" in _build/default/lib
  -> required by _build/default/lib/.ulib.objs/byte/ulib.cmi
  -> required by alias lib/check
  Leaving directory '$TESTCASE_ROOT/u'
  merlint: nothing was analysed, because a verdict computed without the artefacts its rules read is not a verdict about this code.
  [4]

The JSON report carries the same refusal as an instrument failure, not as an
unchecked file. Zero analysed and zero unchecked say that no lint verdict was
computed; [build_failure] says why, and [passed] cannot be read as green:

  $ (merlint --json --build -r E105 u/lib/ulib.ml > report.json 2>/dev/null; status=$?; sed -E 's/.*"files_analyzed":([0-9]+).*"unchecked":([0-9]+).*"build_failure":\{"kind":"([^"]+)","error":".*"\},"passed":([^,}]+).*/files_analyzed=\1 unchecked=\2 build_failure=\3 passed=\4/' report.json; exit $status)
  files_analyzed=0 unchecked=0 build_failure=broken passed=false
  [4]

Once per run, there too. A run given [--build] whose build failed does not get
a second build out of the repair: one failing build is the answer, and running
it twice would double the wait before the refusal.

  $ merlint -v --build -r E105 u/lib/ulib.ml 2>&1 | grep '^Running: ' | wc -l | tr -d ' '
  1

The same source in a project that does build is read, and the finding is
reported. The rule did not change; what changed is whether anything could say
what to type the file against:

  $ cp u/lib/ulib.ml t/lib/ulib.ml
  $ merlint -r E105 t/lib/ulib.ml 2>/dev/null | tail -3
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E105` for the rule's description, hint, and good/bad examples.

A build tree older than the source refuses more than it describes. Built once,
then edited so that a library gains a value and one consumer uses it, the
consumer's artefact no longer describes it and its typecheck runs against the
library's interface as it was built, which has no such value. Dune compiles the
consumer; the typechecker, reading that stale interface, refuses it. A refusal
that a build clears is the same as a missing artefact: merlint builds and reads
it again, and the finding in the consumer is reported:

  $ rm -rf v && mkdir -p v/dep v/user v/mid v/app
  $ cat > v/dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > v/dep/dune <<'EOF'
  > (library
  >  (name dep))
  > EOF
  $ cat > v/dep/dep.ml <<'EOF'
  > type t = int
  > 
  > let x : t = 1
  > EOF
  $ cat > v/user/dune <<'EOF'
  > (library
  >  (name user)
  >  (libraries dep))
  > EOF
  $ cat > v/user/user.ml <<'EOF'
  > let y = Dep.x
  > EOF
  $ cat > v/mid/dune <<'EOF'
  > (library
  >  (name mid)
  >  (libraries dep))
  > EOF
  $ cat > v/mid/mid.ml <<'EOF'
  > let y : Dep.t = Dep.x
  > EOF
  $ cat > v/app/dune <<'EOF'
  > (library
  >  (name app)
  >  (libraries dep mid))
  > EOF
  $ cat > v/app/app.ml <<'EOF'
  > let w : Dep.t = Mid.y
  > EOF
  $ dune build --root v @check 2>/dev/null
  $ cat > v/dep/dep.ml <<'EOF'
  > type t = int
  > 
  > let x : t = 1
  > let z : t = 2
  > EOF
  $ cat > v/user/user.ml <<'EOF'
  > let p () = Printf.printf "%d\n" Dep.z
  > EOF
  $ merlint -r E205 v/user/user.ml 2>&1 | grep -E 'refused|Building|user.ml:|Summary'
  ! [merlint.engine] 1 file was refused by the typechecker, so nothing describes it and the rules that read a typedtree were skipped. Fix the error the source carries, or build the module it names that nothing has compiled yet.
  Building the file above, then analysing it again.
    - v/user/user.ml:1:11: Consider using Fmt module instead of Printf for better formatting
  Summary: ✗ 1 total issue (applied 1 rule)

That build rebuilds the library, and a file the first pass typechecked against
the old interface now reads two of them: [mid]'s artefacts were compiled
against [dep] as it was, [dep]'s are new, and the typechecker refuses the pair
as inconsistent. Every file the first pass could not read from a current
artefact is in the build, so the second pass reads each from one:

  $ dune build --root v @check 2>/dev/null
  $ cat > v/dep/dep.ml <<'EOF'
  > type t = int
  > 
  > let x : t = 1
  > let z : t = 2
  > let k : t = 3
  > EOF
  $ cat > v/user/user.ml <<'EOF'
  > let p () = Printf.printf "%d\n" Dep.k
  > EOF
  $ cat > v/app/app.ml <<'EOF'
  > let w : Dep.t = Mid.y
  > let p () = Printf.printf "%d\n" w
  > EOF
  $ merlint -r E205 v/user/user.ml v/app/app.ml 2>&1 | grep -E 'refused|Building|\.ml:|Summary'
  ! [merlint.engine] 1 file was refused by the typechecker, so nothing describes it and the rules that read a typedtree were skipped. Fix the error the source carries, or build the module it names that nothing has compiled yet.
  Building the file above, then analysing it again.
    - v/app/app.ml:2:11: Consider using Fmt module instead of Printf for better formatting
    - v/user/user.ml:1:11: Consider using Fmt module instead of Printf for better formatting
  Summary: ✗ 2 total issues (applied 1 rule)

A build cannot give every file a typedtree. A source a plain [(copy_files ...)]
imports is compiled only as its copy, whose typedtree names the copy, so it
stays unread whatever merlint builds. The repair build runs once and makes
nothing readable, so the first pass's result stands and the file is reported
unread once, not once per pass:

  $ mkdir -p t/bench/one
  $ cat > t/bench/main.ml <<'EOF'
  > let () = print_endline "x"
  > EOF
  $ cat > t/bench/one/dune <<'EOF'
  > (copy_files ../main.ml)
  > (executable
  >  (name main))
  > EOF
  $ merlint -r E205 t/bench/main.ml 2>&1 | grep -E 'typedtree|Building|Summary'
  ! [merlint.engine] 1 file has no typedtree: a stanza compiles it, but this build tree holds no artefact for it, so the rules that read a typedtree were skipped. A build of the stanza produces one.
  Building the file above, then analysing it again.
  Summary: ✗ 0 total issues (applied 1 rule, 1 file unchecked)

A build tree older than the source has artefacts that describe other sources.
Built once, then edited so that a library gains a value and one consumer uses
it, the consumer's artefact no longer describes it, so the consumer is unread
and nothing is typed in its place: merlint builds it, reads the artefact the
build wrote, and the finding in the consumer is reported:

  $ rm -rf w && mkdir -p w/dep w/user w/mid w/app
  $ cat > w/dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > w/dep/dune <<'EOF'
  > (library
  >  (name dep))
  > EOF
  $ cat > w/dep/dep.ml <<'EOF'
  > type t = int
  > 
  > let x : t = 1
  > EOF
  $ cat > w/user/dune <<'EOF'
  > (library
  >  (name user)
  >  (libraries dep))
  > EOF
  $ cat > w/user/user.ml <<'EOF'
  > let y = Dep.x
  > EOF
  $ cat > w/mid/dune <<'EOF'
  > (library
  >  (name mid)
  >  (libraries dep))
  > EOF
  $ cat > w/mid/mid.ml <<'EOF'
  > let y : Dep.t = Dep.x
  > EOF
  $ cat > w/app/dune <<'EOF'
  > (library
  >  (name app)
  >  (libraries dep mid))
  > EOF
  $ cat > w/app/app.ml <<'EOF'
  > let w : Dep.t = Mid.y
  > EOF
  $ dune build --root w @check 2>/dev/null
  $ cat > w/dep/dep.ml <<'EOF'
  > type t = int
  > 
  > let x : t = 1
  > let z : t = 2
  > EOF
  $ cat > w/user/user.ml <<'EOF'
  > let p () = Printf.printf "%d\n" Dep.z
  > EOF
  $ merlint -r E205 w/user/user.ml 2>&1 | grep -E 'refused|Building|user.ml:|Summary'
  Building the file above, then analysing it again.
    - w/user/user.ml:1:11: Consider using Fmt module instead of Printf for better formatting
  Summary: ✗ 1 total issue (applied 1 rule)

Every file whose artefact no longer describes it is in that one build, so the
second pass reads each from an artefact the same build wrote, and none against
an interface the build replaced:

  $ dune build --root w @check 2>/dev/null
  $ cat > w/dep/dep.ml <<'EOF'
  > type t = int
  > 
  > let x : t = 1
  > let z : t = 2
  > let k : t = 3
  > EOF
  $ cat > w/user/user.ml <<'EOF'
  > let p () = Printf.printf "%d\n" Dep.k
  > EOF
  $ cat > w/app/app.ml <<'EOF'
  > let w : Dep.t = Mid.y
  > let p () = Printf.printf "%d\n" w
  > EOF
  $ merlint -r E205 w/user/user.ml w/app/app.ml 2>&1 | grep -E 'refused|Building|\.ml:|Summary'
  Building the 2 files above, then analysing them again.
    - w/app/app.ml:2:11: Consider using Fmt module instead of Printf for better formatting
    - w/user/user.ml:1:11: Consider using Fmt module instead of Printf for better formatting
  Summary: ✗ 2 total issues (applied 1 rule)
