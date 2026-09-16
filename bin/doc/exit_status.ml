open Cmdliner

(* A run answers three independent questions, so the status carries three bits:
   findings, incomplete coverage, and refusal. As bits a caller tells them apart
   and any non-zero still reads as failure; folded into one number it could not.

   An incomplete run is never merely a warning: one that exits 0 having read
   half of what it was given is read as "this code is clean".

   Bit 2 is not a louder bit 1: bit 1 says merlint looked and reports on what it
   read, bit 2 says it read none of it, and a caller acts on the two differently.
   It is its own bit rather than cmdliner's [cli_error] (124), which coreutils'
   [timeout] also spends, so a wrapper can tell a refusal from a timeout.
   [reserved_reason] keeps every value the mask can spell clear of the statuses
   something between merlint and its caller already spends; [Test_exit_status]
   checks the last two. *)

let findings = 1
let incomplete = 2
let refused = 4
let bits = [ findings; incomplete; refused ]

let all =
  List.fold_left
    (fun statuses bit -> List.concat_map (fun s -> [ s; s lor bit ]) statuses)
    [ 0 ] bits

(* Statuses something between merlint and its caller already spends, so a
   caller reading one learns nothing about this run. The shell's three and the
   signal range are POSIX; 124 and 125 are cmdliner's, and coreutils'
   [timeout] spends the same two. *)
let reserved_reason status =
  if status < 0 || status > 255 then
    Some
      "outside the range a process exits with, so the shell sees it modulo 256 \
       and 256 arrives as a clean run"
  else if status >= 128 then
    Some "the shell's status for a process a signal killed"
  else
    match status with
    | 123 -> Some "cmdliner's some_error"
    | 124 ->
        Some
          "cmdliner's cli_error, and timeout(1)'s status for a command it \
           killed"
    | 125 ->
        Some
          "cmdliner's internal_error, and timeout(1)'s status for its own \
           failure"
    | 126 -> Some "the shell's status for a command it found but could not run"
    | 127 -> Some "the shell's status for a command it could not find"
    | _ -> None

let of_run ~findings:n ~unchecked ~skipped ~failed =
  (if n > 0 then findings else 0)
  lor if unchecked > 0 || skipped > 0 || failed > 0 then incomplete else 0

(* The status is the only thing a scripted caller reads, so it is documented in
   the manual of every command that produces one. [Cmd.Exit.defaults] documents 0
   with "on success", which an incomplete run is not, so 0 is described here. The
   last two are cmdliner's own. *)
let exits =
  [
    Cmd.Exit.info 0 ~doc:"on a complete run with no findings.";
    Cmd.Exit.info findings
      ~doc:"findings: the code merlint read has issues to fix.";
    Cmd.Exit.info incomplete
      ~doc:"incomplete coverage: merlint could not read part of it.";
    Cmd.Exit.info (findings lor incomplete)
      ~doc:"both: findings, over a run that read only part of the tree.";
    Cmd.Exit.info refused
      ~doc:"refused: nothing was analysed, so there is no verdict.";
    Cmd.Exit.info Cmd.Exit.cli_error
      ~doc:"on a command line merlint could not parse.";
    Cmd.Exit.info Cmd.Exit.internal_error ~doc:"on unexpected internal errors.";
  ]
