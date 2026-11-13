merlint reads a relative path against the directory it was started in. Under
`dune exec --root` that is the caller's directory, not the root: dune changes
directory to load the root and changes back before it starts the program. A
relative argument names what it names in the caller's shell.

The project is written here rather than committed beside this transcript,
because the sandbox keeps whatever a test leaves behind. Its one finding is
E523, a dune file whose single stanza spells out its (modules ...) field, and
its interface is documented, so E425, which reads interfaces alone, finds
nothing in it:

  $ rm -rf t && mkdir -p t/lib t/notes
  $ cat > t/dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > t/lib/dune <<'EOF'
  > (library
  >  (name mylib)
  >  (modules mylib))
  > EOF
  $ cat > t/lib/mylib.mli <<'EOF'
  > (** A tiny library. *)
  > 
  > type t
  > (** The type for a value. *)
  > EOF
  $ cat > t/lib/mylib.ml <<'EOF'
  > type t = int
  > EOF
  $ echo 'Notes, and no OCaml.' > t/notes/README

From the directory above the root, the relative file is the root's own file,
and the run reports its finding:

  $ dune exec --root t -- merlint -r E523 t/lib/mylib.mli 2>&1 | grep -E 'Dune root|Analyzing|t/lib/dune|Summary'
  Dune root: $TESTCASE_ROOT/t
  Analyzing 1 files
    - t/lib/dune:1:0: t/lib/dune has a single stanza with a redundant (modules ...) field; drop it and let dune auto-discover the .ml files
  Summary: ✗ 1 total issue (applied 1 rule)

A directory that is there but holds no source the dune root reads selects no
file, and a run over no file has no verdict to give. It used to analyse
nothing and report "All checks passed", which a caller reads as a clean tree.
It is refused instead, with status 4, naming the argument as written, the
directory it was resolved against, and the root:

  $ dune exec --root t -- merlint -r E425 t/notes
  Dune root: $TESTCASE_ROOT/t
  merlint: t/notes (resolved against $TESTCASE_ROOT) selects no OCaml source, dune file or package of the dune root $TESTCASE_ROOT/t
  merlint: no verdict is reported, because a pass over a path that selects no file is a pass over no code.
  [4]

The refusal is what makes a wrong root visible. From the library's own
directory, `.` finds no dune root: the search walks up the relative spelling,
which ends at the working directory, so the run takes that directory for the
root. The index then places no source under it, and the run used to report
"All checks passed" over the library it never read:

  $ cd t/lib
  $ dune exec --root .. -- merlint -r E425 .
  Dune root: $TESTCASE_ROOT/t/lib
  merlint: . (resolved against $TESTCASE_ROOT/t/lib) selects no OCaml source, dune file or package of the dune root $TESTCASE_ROOT/t/lib
  merlint: no verdict is reported, because a pass over a path that selects no file is a pass over no code.
  [4]
  $ cd ../..

An absolute path that selects nothing is refused the same way. Beside a
directory that does select files it refuses the whole run, as a missing path
does, because the summary is one verdict over every argument:

  $ merlint -r E425 t/lib "$PWD/t/notes"
  Dune root: $TESTCASE_ROOT/t
  merlint: $TESTCASE_ROOT/t/notes selects no OCaml source, dune file or package of the dune root $TESTCASE_ROOT/t
  merlint: no verdict is reported, because a pass over a path that selects no file is a pass over no code.
  [4]

Under --json the refusal is the document, with every count at zero and the
reason in build_failure:

  $ merlint --json -r E425 t/notes
  {"project_root":"$TESTCASE_ROOT/t","files_analyzed":0,"rules_applied":0,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":{"kind":"unselected","error":"t/notes (resolved against $TESTCASE_ROOT) selects no OCaml source, dune file or package of the dune root $TESTCASE_ROOT/t"},"passed":false,"issues":[],"excluded":[],"reading":[]}
  [4]

Paths that select files run as before:

  $ merlint -r E425 t/lib | grep -E 'Analyzing|Summary'
  Analyzing 2 files
  Summary: ✓ 0 total issues (applied 1 rule)

With no argument the scope is the root the run resolved, and one that holds
nothing a rule reads is refused too. A directory with no dune root above it
is taken for the root:

  $ mkdir nowhere
  $ cd nowhere
  $ merlint -r E425
  Dune root: $TESTCASE_ROOT/nowhere
  merlint: $TESTCASE_ROOT/nowhere, the root this run resolved, holds no OCaml source, dune file or package
  merlint: no verdict is reported, because a pass over a path that selects no file is a pass over no code.
  [4]
  $ cd ..

A directory with no OCaml source can still hold what the project rules read,
here the library's dune file, so it is not refused, and the run reports what
those rules found in it. The rule applied, so the zero is a reading:

  $ rm t/lib/mylib.ml t/lib/mylib.mli
  $ merlint -r E523 t/lib | grep -E 'merlint:|Analyzing|Summary'
  Analyzing 0 files
  Summary: ✓ 0 total issues (applied 1 rule)

Each other thing the index holds keeps a directory selected too. Sources no
stanza claims are read as unclaimed, and the run says it could not check them:

  $ mkdir t/stray && cp t/notes/README t/stray/ && printf 'type t\n' > t/stray/x.mli
  $ merlint -r E425 t/stray 2>&1 | grep -E 'merlint:|Analyzing|Summary'
  Analyzing 0 files
  Summary: ✗ 0 total issues (applied 0 rules, 1 file unchecked)

A source a stanza above claims through (include_subdirs ...) has no dune file
beside it:

  $ mkdir -p t/sub/lib/deep
  $ cat > t/sub/lib/dune <<'EOF'
  > (include_subdirs unqualified)
  > (library
  >  (name sublib))
  > EOF
  $ printf '(** A module below its stanza. *)\n\ntype t\n(** A value. *)\n' > t/sub/lib/deep/deep.mli
  $ printf 'type t = int\n' > t/sub/lib/deep/deep.ml
  $ merlint -r E425 t/sub/lib/deep 2>&1 | grep -E 'merlint:|Analyzing|Summary'
  Analyzing 2 files
  Summary: ✓ 0 total issues (applied 1 rule)

And a package holds its metadata with no dune file and no source. It is a
project inside the root t, which has its .ocamlformat; E500 reads the package,
and finds it has none:

  $ touch t/.ocamlformat
  $ mkdir t/pkg && printf '(lang dune 3.0)\n(package (name pkg))\n' > t/pkg/dune-project
  $ merlint -r E500 t/pkg 2>&1 | grep -E 'merlint:|Analyzing|E500|Summary'
  Analyzing 0 files
    [E500] Missing OCamlformat File (1 issue)
  Summary: ✗ 1 total issue (applied 1 rule)
    Run `merlint help E500` for the rule's description, hint, and good/bad examples.
