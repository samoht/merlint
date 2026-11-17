open Merlint

(* Tests for the Build helpers (dune build @check / cmt refresh).
   The shell-out paths need an Eio process_mgr and a real dune-project on
   disk; integration coverage lives in the cram suite. What is pinned here is
   the classification every typedtree-backed rule reads before it decides
   whether a file can be analysed at all. *)

let rec rm_rf path =
  match Unix.lstat path with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
      Sys.readdir path |> Array.iter (fun n -> rm_rf (Filename.concat path n));
      Unix.rmdir path
  | _ -> Sys.remove path

let with_temp_dir f =
  let dir = Filename.temp_file "merlint-build" "" in
  Sys.remove dir;
  Unix.mkdir dir 0o755;
  Fun.protect ~finally:(fun () -> rm_rf dir) (fun () -> f dir)

let mkdir_p path =
  let rec loop path =
    if Sys.file_exists path then ()
    else begin
      loop (Filename.dirname path);
      Unix.mkdir path 0o755
    end
  in
  loop path

let write path contents =
  mkdir_p (Filename.dirname path);
  let oc = open_out path in
  Fun.protect
    ~finally:(fun () -> close_out oc)
    (fun () -> output_string oc contents)

let good = "let describe s = String.length s\n"

(* A process holding dune's build lock of [root], an exclusive [flock] on
   [_build/.lock] with [pid] written in it as dune writes its own. It lets go
   when the FIFO beside the lock is written (exit 0), and by itself five
   seconds after taking the lock (exit 3), so a wait answered only at that
   second release reads it from the exit. *)
let holder_script =
  "use Fcntl ':flock'; use IO::Handle; open(my $f, '+>>', $ARGV[0]) or die; \
   flock($f, LOCK_EX) or die; truncate($f, 0); $f->autoflush(1); print $f \
   $ARGV[2]; STDOUT->autoflush(1); $SIG{ALRM} = sub { exit 3 }; alarm 5; print \
   \"locked\\n\"; open(my $c, '<', $ARGV[1]) or die; my $l = <$c>; flock($f, \
   LOCK_UN); close $f; exit 0;"

let hold_dune_lock ~sw env root ~pid =
  let lock = Filename.concat root "_build/.lock" in
  mkdir_p (Filename.dirname lock);
  let fifo = lock ^ ".release" in
  Unix.mkfifo fifo 0o600;
  let r, w = Eio_unix.pipe sw in
  let p =
    Eio.Process.spawn ~sw
      (Eio.Stdenv.process_mgr env)
      ~stdout:w
      [ "/usr/bin/env"; "perl"; "-e"; holder_script; lock; fifo; pid ]
  in
  Eio.Flow.close w;
  let clock = Eio.Stdenv.clock env in
  let line =
    Eio.Time.with_timeout_exn clock 5.0 (fun () ->
        Eio.Buf_read.(line (of_flow ~max_size:64 r)))
  in
  if not (String.equal line "locked") then
    Alcotest.failf "the holder of %s said %S" lock line;
  fun () ->
    (* Opened for reading and writing, the FIFO never blocks the opener,
       whether or not the holder still reads it. *)
    let fd = Unix.openfile fifo [ Unix.O_RDWR ] 0 in
    Fun.protect
      ~finally:(fun () -> Unix.close fd)
      (fun () -> ignore (Unix.write_substring fd "x\n" 0 2 : int));
    match
      Eio.Time.with_timeout_exn clock 5.0 (fun () -> Eio.Process.await p)
    with
    | `Exited 0 -> `Released
    | `Exited 3 -> `Gave_up
    | `Exited n -> Alcotest.failf "the holder of %s exited %d" lock n
    | `Signaled n -> Alcotest.failf "the holder of %s took signal %d" lock n

let answer =
  Alcotest.testable
    (fun ppf -> function
      | `Free -> Fmt.string ppf "free" | `Released -> Fmt.string ppf "released")
    ( = )

(* Dune's build lock another dune holds is waited for by the kernel's
   blocking flock, which answers when that dune lets go (Cargo's flock.rs:
   try, say once, block): the wait says once whom it waits for, is not
   answered while the lock is held, and is answered after the holder lets go
   at the case's word. A wait on a cadence answers a period after the word,
   past the five seconds the case allows. *)
let test_waits_for_dune () =
  with_temp_dir @@ fun root ->
  Eio_main.run @@ fun env ->
  let clock = Eio.Stdenv.clock env in
  Eio.Switch.run @@ fun sw ->
  let release = hold_dune_lock ~sw env root ~pid:"4242" in
  let said = ref [] in
  let waiting, now_waiting = Eio.Promise.create () in
  let answered =
    Eio.Fiber.fork_promise ~sw (fun () ->
        Build.await_unlocked ~fs:(Eio.Stdenv.fs env) ~root:(Fpath.v root)
          ~on_wait:(fun pid ->
            said := pid :: !said;
            ignore (Eio.Promise.try_resolve now_waiting ())))
  in
  Eio.Time.with_timeout_exn clock 5.0 (fun () -> Eio.Promise.await waiting);
  Alcotest.(check bool)
    "not answered while held" false
    (Eio.Promise.is_resolved answered);
  Alcotest.(check bool)
    "the holder let go at the word" true
    (release () = `Released);
  Alcotest.check answer "answered at the release" `Released
    (Eio.Time.with_timeout_exn clock 5.0 (fun () ->
         Eio.Promise.await_exn answered));
  Alcotest.(check (list (option int)))
    "said once, naming the holder" [ Some 4242 ] !said

(* No build lock, or one nobody holds: the build may start at once, and
   nothing is said. *)
let test_free_at_once () =
  with_temp_dir @@ fun root ->
  Eio_main.run @@ fun env ->
  let fs = Eio.Stdenv.fs env in
  let said = ref 0 in
  let on_wait _ = incr said in
  Alcotest.check answer "no lock" `Free
    (Build.await_unlocked ~fs ~root:(Fpath.v root) ~on_wait);
  write (Filename.concat root "_build/.lock") "";
  Alcotest.check answer "a lock nobody holds" `Free
    (Build.await_unlocked ~fs ~root:(Fpath.v root) ~on_wait);
  Alcotest.(check int) "nothing said" 0 !said

(* The bound is the caller's: a wait cancelled while the holder holds
   answers at the cancel, and the holder lets go at the word given after it,
   not at its own five-second bound. *)
let test_wait_cancelled () =
  with_temp_dir @@ fun root ->
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let release = hold_dune_lock ~sw env root ~pid:"4242" in
  let waiting, now_waiting = Eio.Promise.create () in
  let answer =
    Eio.Fiber.first
      (fun () ->
        ignore
          (Build.await_unlocked ~fs:(Eio.Stdenv.fs env) ~root:(Fpath.v root)
             ~on_wait:(fun _ -> Eio.Promise.resolve now_waiting ()));
        `Answered)
      (fun () ->
        Eio.Promise.await waiting;
        `Cancelled)
  in
  Alcotest.(check bool) "answered at the cancel" true (answer = `Cancelled);
  Alcotest.(check bool)
    "the holder let go at the word, after the cancel" true
    (release () = `Released)

(* The reason of each shared-cache miss in the trace of the last dune run at
   [root], read with [dune trace cat], each once. *)
let cache_miss_reasons root =
  let trace = Filename.concat root "_build/trace.csexp" in
  let ic =
    Unix.open_process_args_in "dune"
      [| "dune"; "trace"; "cat"; "--trace-file"; trace |]
  in
  let rec read acc =
    match input_line ic with
    | exception End_of_file -> acc
    | line when not (Astring.String.is_infix ~affix:{|"name":"miss"|} line) ->
        read acc
    | line -> (
        match Astring.String.cut ~sep:{|"reason":"|} line with
        | None -> read acc
        | Some (_, rest) -> (
            match Astring.String.cut ~sep:{|"|} rest with
            | None -> read acc
            | Some (reason, _) -> read (reason :: acc)))
  in
  let reasons = read [] in
  match Unix.close_process_in ic with
  | Unix.WEXITED 0 -> List.sort_uniq String.compare reasons
  | _ -> Alcotest.failf "dune trace cat --trace-file %s failed" trace

(* A merlint that [dune exec] started inherits INSIDE_DUNE, which tells a dune
   that it runs as an action of another one. That dune keeps every rule out of
   the shared cache and digests the choice into each rule, so it rebuilds from
   source what the cache and the build directory already hold. merlint's build
   is a build of its own root and no other dune's action, so each rule it runs
   is looked up in the shared cache. The cache starts empty here, so every
   lookup misses, for the one reason an empty cache gives. *)
let test_build_reaches_the_shared_cache () =
  with_temp_dir @@ fun root ->
  write (Filename.concat root "dune-project") "(lang dune 3.0)\n";
  write (Filename.concat root "lib/dune") "(library (name foo))\n";
  write (Filename.concat root "lib/foo.ml") good;
  (* The shared cache is on by the user's configuration, as on a developer's
     machine, and named by no DUNE_CACHE, which would win over INSIDE_DUNE: what
     turns it off can only be what merlint hands dune. *)
  write
    (Filename.concat root "config/dune/config")
    "(lang dune 3.0)\n(cache enabled)\n";
  let set =
    [
      ("INSIDE_DUNE", Filename.concat root "_build/default");
      ("DUNE_TRACE", "+cache");
      ("XDG_CACHE_HOME", Filename.concat root "cache");
      ("XDG_CONFIG_HOME", Filename.concat root "config");
    ]
  in
  let replaced entry =
    List.exists
      (fun name -> Astring.String.is_prefix ~affix:(name ^ "=") entry)
      ("DUNE_CACHE" :: List.map fst set)
  in
  let env =
    Array.of_list
      (List.filter
         (fun e -> not (replaced e))
         (Array.to_list (Unix.environment ()))
      @ List.map (fun (name, value) -> name ^ "=" ^ value) set)
  in
  Eio_main.run @@ fun eio ->
  (match
     Build.ensure_project_built ~env ~root:(Fpath.v root)
       ~scopes:[ Fpath.v (Filename.concat root "lib") ]
       ~targets:[]
       (Eio.Stdenv.process_mgr eio)
   with
  | Ok () -> ()
  | Error unbuilt -> Alcotest.fail (Build.message unbuilt));
  Alcotest.(check (list string))
    "every rule was looked up in the shared cache" [ "not found in cache" ]
    (cache_miss_reasons root)

let suite =
  ( "build",
    [
      Alcotest.test_case "dune's build lock is waited for until its release"
        `Quick test_waits_for_dune;
      Alcotest.test_case "a free build lock is not waited for" `Quick
        test_free_at_once;
      Alcotest.test_case "a wait for dune's build lock ends at a cancel" `Quick
        test_wait_cancelled;
      Alcotest.test_case
        "a build started under dune exec reaches the shared cache" `Quick
        test_build_reaches_the_shared_cache;
    ] )
