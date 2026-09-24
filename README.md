# Merlint

An opinionated linter for modern OCaml development.

The OCaml compiler rejects ill-typed programs, but it says nothing about
an `Obj.magic` in a parser, a catch-all exception handler, a module with
no interface, or a test directory that dune never runs. Merlint checks
for these and about 120 other conventions, covering code quality, style,
naming, documentation, project structure and testing. It reads the typed
trees that dune writes (the `.cmt` and `.cmti` files). A typed tree is the
compiler's abstract syntax tree after type checking, with every identifier
resolved to its definition and every expression annotated with its type;
`ocamlc -bin-annot` saves it as a `.cmt` for an implementation and a
`.cmti` for an interface. A rule that reads it knows that `magic` is
`Obj.magic` even behind an `open` or a module alias, which a search of the
source text cannot know, so most rules see exactly what the compiler saw. It needs no configuration to start, and it
sorts issues by severity so the most serious come first.

For a complete reference of all rules, visit the official documentation:
**[https://samoht.github.io/merlint/](https://samoht.github.io/merlint/)**

## Output

Merlint groups issues by category, tags each with an error code, and
explains how to fix them.

```
Analysing 15 files

✓ Code Quality (0 total issues)
✗ Code Style (2 total issues)
  [E100] Unsafe Type Casting
  This issue means you're using unsafe type casting that can crash your program.
  Fix it by replacing Obj.magic with proper type definitions.
  - src/utils.ml:33:8: Never use Obj.magic
  [E200] Deprecated Str Module
  This issue means you're using the outdated Str module. Fix it by using the
  modern Re module which is more powerful and has better performance.
  - src/parser.ml:45:2: Use Re module instead of Str
✗ Naming Conventions (1 total issues)
  [E300] Variant Naming Convention
  This issue means your variant names don't follow OCaml conventions. Fix them
  by using Snake_case (e.g., Some_value, Waiting_for_input).
  - src/types.ml:8:2: Variant 'waitingForInput' should be 'Waiting_for_input'

Summary: ✗ 3 total issues
```

## Installation

On macOS or Linux, the quickest way is the Homebrew tap:

<!-- $MDX skip -->
```sh
$ brew install samoht/monopam/merlint
```

That auto-taps `samoht/monopam`; equivalently, `brew tap samoht/monopam`
once and then `brew install merlint`.

Or install with opam:

<!-- $MDX skip -->
```sh
$ opam install merlint
```

If opam cannot find the package, it has not yet landed in the public
`opam-repository`. Add the overlay repository, then install it:

<!-- $MDX skip -->
```sh
$ opam repo add samoht https://tangled.org/gazagnaire.org/opam-overlay.git
$ opam update
$ opam install merlint
```

## Requirements

- OCaml 5.2 or later, which Eio requires.
- Dune. Merlint reads the `.cmt` and `.cmti` files that dune writes, so
  run it inside a dune project after `dune build @check`, or pass
  `--build` to have it build them. A file whose typed tree is missing or
  stale has its typed-tree rules skipped, and merlint names each such
  file.

## Usage

The file count and rule totals vary by project, so the analysis output
below is not pinned; the commands themselves are exercised by the test
suite.

<!-- $MDX non-deterministic=output -->
```sh
$ # Analyse the entire project
$ merlint

$ # Analyse specific files or directories
$ merlint lib/ bin/

$ # Filter rules (e.g., run all rules except E110)
$ merlint --rules all-E110

$ # Emit a machine-readable JSON report instead of the formatted tables
$ merlint --json
```

`merlint --help` lists the rest. `--exclude 'vendor/**'` skips vendored
or generated code (dune `(vendored_dirs ...)` subtrees are skipped
automatically), and `--bail` reports only the first issue in normal
report order, for a quick pass/fail signal.

`--json` prints one JSON object, the format for editors, CI and git
hooks. It suppresses the `Dune root:` banner and the summary tables and
leaves the exit status unchanged, so it still works as a gate. The object
holds the file and rule counts, a `passed` boolean, the `issues` array
(each issue with its location) and the `excluded` array.

Four more arrays list what a run did not cover:

- `unclaimed_files`: no dune stanza compiles these files, so no rule ran
  on them.
- `unchecked_files`: a rule needed a typed tree and no `.cmt` or `.cmti`
  described the source.
- `skipped_paths`: paths named on the command line that are neither
  `.ml` nor `.mli`, which no rule reads.
- `failed_checks`: rules that raised, so their findings are missing. This
  is a defect in merlint rather than in the code it read.

A file that no stanza compiles appears only in `unclaimed_files`, since
that set carries the right remedy. `passed` is false while any of the
four arrays is non-empty. The arrays are complete at every verbosity, so
one run over a repository lists everything it could not check. The
human-readable output shows ten entries of each and `-v` shows them all,
and every skipped path is listed under the summary.

`build_failure` is `null` on a normal report. When merlint refuses to
analyse, it holds a `kind` and the `error` behind it, with what dune
said. `contended` means another dune process holds the build root, so the
build never started; `broken` means the build ran and the project does
not compile; `unscoped` means a directory merlint was asked to analyse
lies outside the dune root, so there is no `@check` alias to build for
it; and `internal` means the fault is merlint's own. A
refused run has every count at zero and `passed` false, because no
verdict was computed. All four kinds exit with status `4`, and `kind` is
the field a caller branches on.

## Exit status

Merlint answers three separate questions: whether the code has findings,
whether merlint read everything it was pointed at, and whether it read
anything at all. The status is therefore a bit set rather than one
number. Bit `1` means findings and bit `2` means incomplete coverage, so
`0` to `3` are their four combinations. Status `4` is never combined with
them, because a refused run computes neither answer. Statuses `124` and
`125` are set by cmdliner before merlint's own code runs, and lie outside
the mask:

| Status | Meaning                                                       |
|--------|---------------------------------------------------------------|
| `0`    | complete run, no findings                                     |
| `1`    | findings: the code merlint read has issues to fix             |
| `2`    | incomplete coverage: merlint could not read part of it        |
| `3`    | both: findings, over a run that read only part of the tree    |
| `4`    | refused: nothing was analysed, so there is no verdict         |
| `124`  | cmdliner's: a command line merlint could not parse            |
| `125`  | cmdliner's: an unexpected internal error                      |

Status `2` is an error, and should not be read as a warning. A run that
read half of what it was given and exited `0` would be taken to mean
that the code is clean, although no rule examined the files that no
stanza claims. A path merlint has no rule for sets the same bit, because
the run never opened it, and so does a rule that raised, where the fault
is merlint's. Status `3` combines the two: the findings are real, and the
list they come from is incomplete. A gate that only wants pass or fail
treats any non-zero status as failure and needs no change.

Status `4` carries no verdict. Merlint refuses to analyse when a path it
was given does not exist, when its `merlint.toml` or its `-r` filter
does not parse, and when the project does not build: without the typed
trees its rules read, it cannot tell a clean tree from one that does not
typecheck. When another dune process holds the build root, merlint tries
the build six times, 10 seconds apart, and each time says which root it
is waiting on and for how long; after the sixth attempt, about 50 seconds
in, it refuses with status `4`. A busy tree costs time rather than
getting a free pass. A
project that does not compile is refused at once, with what dune said.

Merlint uses `4` rather than `124` because cmdliner exits `124` on a
command line it cannot parse, and `timeout(1)` exits `124` when it kills
the command it wrapped. CI usually runs linters under `timeout`, so a
refusal reported as `124` would look like a run that never finished,
which calls for different work. No status merlint uses clashes with one
the shell, a signal or `timeout` already uses. The `exit_status` test
suite checks this: it computes every status a run can return (each
combination of the bits, and `4`) and fails if one of them is reserved,
that is `123` to `127` (`124` for `timeout`, `126` and `127` for a
command that is not executable or not found), `128` to `255` (a process
killed by signal `n` exits `128 + n`), or a value outside `0` to `255`,
which the shell reads modulo 256.

To see what a rule means and how to fix it, and to render the rule
reference, ask `merlint help`:

<!-- $MDX skip -->
```sh
$ merlint help E100                                       # one rule, with examples
$ merlint help config                                     # the merlint.toml reference
$ merlint help --all --format=html -o docs/index.html     # the full rule reference
$ merlint help --all --format=md -o STYLE_GUIDE.md
```

## Configuration

Merlint reads `merlint.toml` from your project root. Run
`merlint help config` for the full reference: the settings keys, the
`workspace` declaration a checkout built from a workspace elsewhere
needs, the `[[rules]]` block format (single glob or list of globs), and
the pattern syntax. The test suite passes every example it shows through
the parser, so the reference and the implementation cannot disagree.

```toml
max-complexity = 15
max-function-length = 100

[[rules]]
files = ["lib/color.ml*", "lib/margin.ml*", "lib/padding.ml*"]
exclude = ["E330"]
```

## Rules

Merlint sorts rules into categories, and within a run orders the issues
by severity so the most serious appear first:

- **Code Quality**: `Obj.magic`, catch-all exception handlers, high
  cyclomatic complexity, long functions, and deep nesting.
- **Code Style**: modernisation such as `Re` over `Str` and `Fmt` over
  `Printf`.
- **Naming Conventions**: variant, module, and identifier naming.
- **Documentation**: interface documentation standards.
- **Project Structure**: missing interfaces and dune/opam consistency.
- **Test Quality**: test discipline and coverage of each rule's own
  examples.
- **Interop Testing** and **Code Generation**: conventions for interop
  traces and generated code.

For the complete list of rules and error codes, see the **[official
documentation](https://samoht.github.io/merlint/)**; for the conventions
behind them, the **[Style Guide](docs/STYLE_GUIDE.md)**.

## AI transparency

**Merlint was developed with substantial help from an AI assistant**,
[Claude Code](https://www.anthropic.com/claude-code) by Anthropic. This
has two consequences for users.

AI-generated code can contain unusual patterns or subtle bugs. Merlint
runs on its own source and on a monorepo of more than 150 OCaml packages,
but test it on your own code before relying on it.

The copyright status, licence implications and liability of AI-generated
code have not been tested in court, and nobody can trace which training
data shaped a given piece of code. The [Software Freedom
Conservancy](https://sfconservancy.org/blog/2022/feb/03/github-copilot-copyleft-gpl/)
and the
[FSF](https://www.fsf.org/blogs/licensing/fsf-funded-call-for-white-papers-on-questions-around-copilot/)
have written about these questions.

As with any tool that reports on code, keep your code under version
control and review each change you make in response.

## Licence

ISC, see LICENSE.md for details.

## Acknowledgements

Many thanks to the [Merlin](https://github.com/ocaml/merlin)
maintainers for an indispensable API that makes OCaml tooling
possible.
