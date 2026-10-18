# CLAUDE.md

This file guides Claude Code (claude.ai/code) when it works on this
repository.

## Project overview

Merlint is an opinionated OCaml linter. It reads the typed trees that dune
writes (`.cmt` and `.cmti` files) and checks conventions of code quality,
style, naming, documentation, project structure and testing. Each rule has
a code such as `E100` and lives in its own module under `lib/rules/`.

## Development commands

### Building and testing

```bash
dune build          # build
dune test           # run the tests
dune fmt            # format; required before every commit
dune install        # install locally
dune clean          # remove build output
```

### Running the tool

Run the binary this workspace built. `dune exec` sets `INSIDE_DUNE=1`,
which stops merlint from asking dune for the merlin configuration, so
modules of executables and `(select ...)` arms go unchecked and the run
exits 2.

```bash
dune build bin/main.exe
_build/default/bin/main.exe lib/          # analyse lib/
_build/default/bin/main.exe --build .     # build first, then analyse
_build/default/bin/main.exe --exclude 'vendor/**' .
```

### Running one cram test

```bash
# name the test directory without its .t extension
dune build @test/cram/e200
dune build @test/cram/e001
```

### Setting up a clone

```bash
opam install . --deps-only
precommit init      # pre-commit hook: dune fmt, then merlint
```

## Layout

- `lib/` is the library: the engine, the file and project views that
  rules query, configuration, and the report.
- `lib/rules/` holds one module per rule (`e100.ml` defines `E100`), each
  exporting a `rule : Rule.t`.
- `bin/` is the command-line interface: `main.ml` for analysis,
  `cmd_help.ml` for `merlint help`, and `doc/` for the exit status and
  configuration references.
- `scripts/` holds the two build-time programs: one generates
  `lib/examples.ml` from the cram fixtures, the other checks the cram
  tests.

## Writing a rule

A rule that flags an absence (a suite not referenced, a type that does not
match, a module never imported) asks the typed tree, and the typed tree may
be missing or stale. Such a query returns `Suite.resolved`, and the rule
skips on `Unresolved`: read as "no", an unanswered query makes the rule
fire on every file of its kind whenever the build directory is empty. Test
both branches: with no artefacts built the rule reports nothing, and with
artefacts built it still fires on the bad fixture, or "skips correctly" and
"went silent" look the same.

## Testing

- Each rule has a cram test directory under `test/cram/` (`e100.t/`, for
  example) with a `good.ml` and a `bad.ml`, or `good/` and `bad/`
  directories, and a `run.t` transcript.
- The fixtures are the source of truth for the examples: `lib/examples.ml`
  is generated from them at build time.
- `scripts/check_test_integrity.exe` runs during `dune test` and checks
  that each rule's cram test runs merlint on both its good and its bad
  fixtures.
- `test/rules/` holds an Alcotest suite per rule.

## Documentation

- `docs/STYLE_GUIDE.md` and `docs/index.html` are generated from the rule
  definitions by `merlint help --all --format=md` and `--format=html`,
  and `dune runtest` compares them with what the rules render. Edit
  `lib/guide.ml` and the rules, then `dune promote` writes the pages;
  never edit the generated files by hand.
- The exit status is a bit set: 1 for findings, 2 for incomplete coverage,
  4 for a refusal in which nothing was analysed. `bin/doc/exit_status.ml`
  defines it and the "Exit status" section of `README.md` explains it;
  do not restate the values anywhere else.

## Things to avoid

- Never run `dune`, `ocamlmerlin` or `prune` inside a `*.t` cram
  directory.

## Debugging

`MERLINT_LOG` sets the log level, in the `RUST_LOG` syntax, such as `debug`. To see why a rule fires on a
fixture, run the binary on it by hand:

```bash
MERLINT_LOG=debug _build/default/bin/main.exe -r E100 test/cram/e100.t/bad.ml
```
