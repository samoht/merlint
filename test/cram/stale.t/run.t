A unit's typed tree describes the source the compiler read, which is the source
on disk only until someone edits it. An artefact newer than its source is not
therefore an artefact of that source: dune restores cached .cmt files by
hardlink, so one compiled from other content can carry the later timestamp.
Build, edit the implementation, give the stale artefact the newer mtime, and
put an issue on the new line. A run keeps what the last one left, so the
source is written afresh first:

  $ rm -rf _build
  $ cat > lib.ml <<'EOF'
  > let v n = n
  > EOF
  $ dune build @check
  $ printf '\nlet parse s = try int_of_string s with _ -> 0\n' >> lib.ml
  $ touch _build/default/.lib.objs/byte/lib.cmt

The digest the compiler recorded names the content it read, so the artefact is
refused. The source is not typed in its place: merlint builds it, reads the
typed tree the build wrote, and the rule points at the line that is there now:

  $ merlint -r E105 lib.ml
  Dune root: $TESTCASE_ROOT/
  ! [merlint.engine] 1 file has no typedtree: a stanza compiles it, but this build tree holds no artefact for it, so the rules that read a typedtree were skipped. A build of the stanza produces one.
  ! $TESTCASE_ROOT/lib.ml
  Building the file above, then analysing it again.
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (1 total issues)
    [E105] Catch-all Exception Handler (1 issue)
    A handler that matches every exception (with _, with e, | exception _, |
    exception e) and discards it also catches Eio.Cancel.Cancelled and program
    defects such as Not_found or Invalid_argument: a cancelled fiber carries on
    with a made-up answer and a bug reads as an ordinary failure. Match the
    exceptions the call can raise, such as Eio.Io (Eio.Fs.E (Not_found _), _) or
    Unix.Unix_error (ENOENT, _, _), and let the rest propagate. Clean up with
    Fun.protect ~finally or Switch.on_release, or re-raise the bound exception
    with Printexc.raise_with_backtrace. Passing the original exception to a formal
    handler or returning it as typed data makes the handling choice explicit for
    the caller.
    - lib.ml:3:39: Catch-all exception handler found. This can hide unexpected errors.
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬───────────────────────────────────╮
  │ Category     │ Issues                            │
  ├──────────────┼───────────────────────────────────┤
  │ Code Quality │ 1 (1 catch-all exception handler) │
  ╰──────────────┴───────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E105` for the rule's description, hint, and good/bad examples.
  [1]
