merlint --fix applies the rewrite a finding carries to the file it names, and
reports each finding it could not rewrite. A finding carries a rewrite when the
rule can compute it from the source alone: E217's applications of Fmt.str
become the matching Fmt helper, and E420's code spans become the odoc link the
finding names.

Build fixture project:
  $ dune build @check

E217. Each site becomes the helper the finding suggests, built from the source
text of its callee and of Fmt.str's arguments, so a qualified constructor stays
qualified and a parenthesised argument keeps its parentheses. print_endline and
prerr_endline end their format with "@.", Buffer.add_string with "@?", since
those flush where the original wrote at once. A format that is not a literal
cannot take that suffix, so that finding has no rewrite and is reported:
  $ merlint --build -r E217 --fix kstr.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  kstr.ml: 10 edits
  - kstr.ml:15:17: [E217] Wrap with [Fmt.pr "...@."] instead of [... (Fmt.str ...)] (no edit)
  
  Fixed 10 of 11 findings.
  [1]

  $ cat kstr.ml
  let parse_error msg = Fmt.kstr (fun s -> Error s) "parse: %s" msg
  let qualified msg = Fmt.kstr (fun s -> Stdlib.Error s) "q: %s" msg
  let log s = print_endline s
  let trace n = Fmt.kstr log "n=%d" n
  let shift n = Fmt.kstr log "%a" Fmt.int (n + 1)
  let maybe x = Fmt.kstr (fun s -> Some s) "value: %s" x
  
  let log_event buf kind msg =
    Fmt.pf (Fmt.with_buffer buf) "[%s] %s\n@?" kind msg
  
  let dump_stdout n = Fmt.pr "n=%d@." n
  let dump_stderr n = Fmt.epr "n=%d@." n
  let put_string s = Fmt.pr "%s" s
  let put_error s = Fmt.epr "%s" s
  let show fmt n = print_endline (Fmt.str fmt n)

The rewritten file compiles, and a second run finds only the finding it could
not rewrite and changes nothing:
  $ dune build @check
  $ merlint --build -r E217 --fix kstr.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  - kstr.ml:15:17: [E217] Wrap with [Fmt.pr "...@."] instead of [... (Fmt.str ...)] (no edit)
  
  Fixed 0 of 1 findings.
  [1]

E420. Every code span a finding names becomes its link, each occurrence in the
comment, and the span that opens a comment with the documented name is left as
it is. Every finding had a rewrite, so the run succeeds:
  $ merlint -r E420 --fix links.mli
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  links.mli: 5 edits
  
  Fixed 5 of 5 findings.

  $ cat links.mli
  (** [t] is the state. *)
  type t
  
  (** [mode] selects how {!val-make} runs. *)
  type mode = Fast | Slow
  
  module type S = sig end
  
  (** [make x] builds a {!type-t} in mode {!constructor-Fast}, a {!type-t} again, for an {!module-type-S}. *)
  val make : int -> t

  $ dune build @check
  $ merlint -r E420 links.mli
  Dune root: $TESTCASE_ROOT/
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
