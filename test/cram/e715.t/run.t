Test bad example - fuzz_parser not included in fuzz.ml:
Build bad fixture project:
  $ (cd bad && dune build @check)

  $ merlint --build -r E715 bad/
  Dune root: $TESTCASE_ROOT/bad/
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✗ Test Quality (1 total issues)
    [E715] Fuzz Module Not Included (1 issue)
    All fuzz modules should be included in the fuzz runner (fuzz.ml) via
    Fuzz_*.suite references. This ensures all fuzz tests are actually executed.
    - bad/fuzz/fuzz.ml:1:0: Fuzz module fuzz_parser is not included in bad/fuzz/fuzz.ml
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬────────────────────────────────╮
  │ Category     │ Issues                         │
  ├──────────────┼────────────────────────────────┤
  │ Test Quality │ 1 (1 fuzz module not included) │
  ╰──────────────┴────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E715` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - all fuzz modules included:
Build good fixture project:
  $ (cd good && dune build @check)

  $ merlint --build -r E715 good/
  Dune root: $TESTCASE_ROOT/good/
  Running merlint analysis...
  
  Analyzing 3 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!

A landing that touches another directory of the project. A worker's _build is the
tree as it was before the rebase that brought the landing's base in, so an
artefact under a package the landing never opened describes source that has
moved on; and the lint a landing runs names its own files, which builds those
and not the runner this rule reads.

The project is written here rather than committed beside good/ and bad/,
because this page edits it: a committed fixture reaches its second run already
carrying the first run's edit, and the build that is supposed to happen before
the edit then fails on it.

  $ mkdir -p stale/lib stale/fuzz
  $ cat > stale/dune-project <<EOF
  > (lang dune 3.16)
  > EOF
  $ cat > stale/lib/dune <<EOF
  > (library
  >  (name e715_stale))
  > EOF
  $ cat > stale/lib/parser.ml <<EOF
  > (** A library module, in a directory of its own. *)
  > 
  > let parse s = Ok s
  > EOF
  $ cat > stale/fuzz/dune <<EOF
  > (executable
  >  (name fuzz)
  >  (libraries alcobar))
  > EOF
  $ cat > stale/fuzz/fuzz_parser.ml <<EOF
  > (** Fuzz parser module - included in fuzz.ml. *)
  > 
  > let suite = ("parser", [])
  > EOF
  $ cat > stale/fuzz/fuzz.ml <<EOF
  > (** Fuzz runner that includes every fuzz module. *)
  > 
  > let () = Alcobar.run "parser" [ Fuzz_parser.suite ]
  > EOF

Build it, so every artefact describes the source beside it:

  $ (cd stale && dune build @check)

Now the rebase, in the two files it moved: a fuzz module the tree did not have,
and the runner that names it. Nothing rebuilds.

  $ cat > stale/fuzz/fuzz_lexer.ml <<EOF
  > (** Fuzz lexer module - included in fuzz.ml. *)
  > 
  > let suite = ("lexer", [])
  > EOF

  $ cat > stale/fuzz/fuzz.ml <<EOF
  > (** Fuzz runner that includes every fuzz module. *)
  > 
  > let () = Alcobar.run "parser" [ Fuzz_parser.suite; Fuzz_lexer.suite ]
  > EOF

The runner on disk names both modules, and the artefact under it names one:

  $ cat stale/fuzz/fuzz.ml
  (** Fuzz runner that includes every fuzz module. *)
  
  let () = Alcobar.run "parser" [ Fuzz_parser.suite; Fuzz_lexer.suite ]

The landing lints the file it changed. The runner names both fuzz modules, so
there is nothing here for E715 to report: the only thing that says otherwise is
an artefact nobody asked this run to build.

  $ merlint --build -r E715 stale/lib/parser.ml
  Dune root: $TESTCASE_ROOT/stale
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!
