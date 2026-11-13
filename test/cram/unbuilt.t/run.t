Some sources are compiled by one build context and not by another: the branch
of a (select ...) whose condition this host does not meet, and the modules of a
stanza whose (enabled_if ...) is false here. Dune never compiles them in this
context, so no typedtree of them exists here and typing one from source fails
on whatever it selects on, which says nothing about the code. merlint runs the
rules that read the source on them as on any file, runs no rule that reads a
typedtree, names each such file once, and does not count it as unchecked: a run
in the context that builds them checks them fully.

Each run below spawns a Dune of its own, which must build this sandbox in this
sandbox whatever build directory the developer running the suite picked for the
outer one:

  $ unset DUNE_BUILD_DIR

The project is written here rather than committed beside this transcript,
because the sandbox keeps whatever a test leaves behind. `pick` selects on a
library no host installs, so Dune compiles the fallback under the target's
name and nothing of the present branch; `off` is a library Dune never builds:

  $ rm -rf t && mkdir -p t/lib t/off
  $ cat > t/dune-project <<'EOF'
  > (lang dune 3.0)
  > EOF
  $ cat > t/lib/dune <<'EOF'
  > (library
  >  (name alt)
  >  (libraries
  >   (select pick.ml from
  >    (no_such_library_here -> pick.present.ml)
  >    (-> pick.absent.ml))
  >   (select pick.mli from
  >    (no_such_library_here -> pick.present.mli)
  >    (-> pick.absent.mli))))
  > EOF
  $ cat > t/lib/pick.absent.mli <<'EOF'
  > (** The fallback. *)
  > 
  > val v : int
  > (** [v] is zero. *)
  > EOF
  $ cat > t/lib/pick.absent.ml <<'EOF'
  > let v = 0
  > EOF
  $ cat > t/lib/pick.present.mli <<'EOF'
  > (** The branch this host does not pick. *)
  > 
  > val v : int
  > (** [v] is the library's value. *)
  > 
  > type level = Debug | Info | Error
  > (** The type for the severity of a log entry. *)
  > EOF
  $ cat > t/lib/pick.present.ml <<'EOF'
  > type level = Debug | Info | Error
  > 
  > let v = No_such_library_here.v
  > EOF
  $ cat > t/lib/legacy.ml <<'EOF'
  > let v = 1
  > EOF
  $ cat > t/off/dune <<'EOF'
  > (library
  >  (name off)
  >  (enabled_if false))
  > EOF
  $ cat > t/off/off.ml <<'EOF'
  > let v = Not_a_module_here.v
  > EOF

E425 reads an interface's parsetree and E100 reads a typedtree. The branch the
host does not pick still gets E425's finding; neither file this context does
not build is typechecked, each is named, and the run is complete:

  $ merlint --build -r E100+E425 t
  Dune root: $TESTCASE_ROOT/t
  Running merlint analysis...
  
  Analyzing 6 files
  
  t/lib/pick.present.ml: not built in this context: type rules not run
  t/lib/pick.present.mli: not built in this context: type rules not run
  t/off/off.ml: not built in this context: type rules not run
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✗ Documentation (1 total issues)
    [E425] Type Documentation Bound to a Constructor (1 issue)
    A variant declaration has no closing delimiter, so a doc comment placed after
    the last constructor attaches to that constructor: odoc renders the type's
    description under one case and the type itself stays undocumented. Put the
    type's documentation before the declaration, on the line above 'type'. If the
    comment really does describe that last constructor, the type is simply
    undocumented: give it its own doc comment before the declaration and the
    constructor's doc becomes unambiguous. Documentation written after the
    declaration is safe for records, aliases and abstract types, which end with a
    delimiter.
    - t/lib/pick.present.mli:7:0: Type 'level' has no documentation: the comment after its last constructor documents 'Error'. Put the type's doc before 'type level'
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭───────────────┬─────────────────────────────────────────────────╮
  │ Category      │ Issues                                          │
  ├───────────────┼─────────────────────────────────────────────────┤
  │ Documentation │ 1 (1 type documentation bound to a constructor) │
  ╰───────────────┴─────────────────────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 2 rules)
  ✗ Some checks failed. See details above.
    Run `merlint help E425` for the rule's description, hint, and good/bad examples.
  [1]

The JSON document names them apart from the unchecked files, and they leave
`passed` to the findings:

  $ merlint --json -r E100 t
  {"project_root":"$TESTCASE_ROOT/t","files_analyzed":6,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":["t/lib/pick.present.ml","t/lib/pick.present.mli","t/off/off.ml"],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}

A file merlint.toml excludes with ["*"] is not linted at all: it is not
analysed, not typechecked, and not named. legacy.ml is edited after the build
into a source the typechecker refuses, so a typecheck of it would leave the run
unchecked:

  $ cat > t/merlint.toml <<'EOF'
  > [[rules]]
  > files = "lib/pick.present.*"
  > exclude = ["*"]
  > 
  > [[rules]]
  > files = ["off/*.ml", "lib/legacy.ml"]
  > exclude = ["*"]
  > EOF
  $ echo 'let w : int = "not an int"' >> t/lib/legacy.ml
  $ merlint -r E100+E425 t
  Dune root: $TESTCASE_ROOT/t
  Running merlint analysis...
  
  Analyzing 2 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 2 rules)
  ✓ All checks passed!
