let setup log_level =
  Fmt_tty.setup_std_outputs ();
  Logs.set_level log_level;
  let report src level ~over k msgf =
    let app = (Alcotest_engine.Formatters.get_stdout () :> Format.formatter) in
    let dst = (Alcotest_engine.Formatters.get_stderr () :> Format.formatter) in
    let reporter = Logs_fmt.reporter ~app ~dst () in
    reporter.Logs.report src level ~over k msgf
  in
  Logs.set_reporter { Logs.report }

(* Logs exposes its reporter mutex to threading integrations. A no-op mutex
   with an entry gate forces the previously unprotected reporter to format two
   records at once. Thread-safe setup replaces that mutex before either call.
   No time threshold or repeated racing determines this test's result. *)
let reporting_from_workers () =
  let saved_reporter = Logs.reporter () and saved_level = Logs.level () in
  let saved_app = Alcotest_engine.Formatters.get_stdout ()
  and saved_dst = Alcotest_engine.Formatters.get_stderr () in
  let output = Buffer.create 128 in
  let dst = Alcotest_engine.Formatters.make_stderr () in
  Format.pp_set_formatter_out_functions
    (dst :> Format.formatter)
    (Format.pp_get_formatter_out_functions
       (Format.formatter_of_buffer output)
       ());
  let entered = Atomic.make 0 and active = Atomic.make 0 in
  let first_inside = Atomic.make false and second_done = Atomic.make false in
  let overlap = Atomic.make false in
  let rec await flag =
    if not (Atomic.get flag) then (
      Domain.cpu_relax ();
      await flag)
  in
  let lock () = if Atomic.fetch_and_add entered 1 = 1 then await first_inside in
  let print ppf first =
    if Atomic.fetch_and_add active 1 <> 0 then Atomic.set overlap true;
    Fun.protect
      ~finally:(fun () -> ignore (Atomic.fetch_and_add active (-1)))
      (fun () ->
        if first then (
          Atomic.set first_inside true;
          if Atomic.get entered > 0 then await second_done);
        Format.pp_print_string ppf (if first then "first" else "second"))
  in
  let source = Logs.Src.create "merlint.test_log" in
  let completed = Atomic.make 0 in
  let send first =
    Fun.protect
      ~finally:(fun () -> if not first then Atomic.set second_done true)
      (fun () ->
        try
          Logs.kmsg
            (fun () -> ignore (Atomic.fetch_and_add completed 1))
            ~src:source Logs.Debug
            (fun m -> m "%a" print first);
          Ok ()
        with exn -> Error (Printexc.to_string exn))
  in
  Fun.protect
    ~finally:(fun () ->
      Alcotest_engine.Formatters.set_stdout saved_app;
      Alcotest_engine.Formatters.set_stderr saved_dst;
      setup saved_level;
      Logs.set_reporter saved_reporter)
    (fun () ->
      Logs.set_reporter_mutex ~lock ~unlock:(fun () -> ());
      setup (Some Logs.Debug);
      (* Setup precedes capture: the reporter must consult the current getter,
         rather than cache the formatter that was installed with it. *)
      Alcotest_engine.Formatters.set_stderr dst;
      let first = Domain.spawn (fun () -> send true) in
      await first_inside;
      let second = Domain.spawn (fun () -> send false) in
      let first = Domain.join first and second = Domain.join second in
      let captured = Buffer.contents output in
      Alcotest.(check (result unit string))
        "first record completes" (Ok ()) first;
      Alcotest.(check (result unit string))
        "second record completes" (Ok ()) second;
      Alcotest.(check bool)
        "one formatter is never entered concurrently" false (Atomic.get overlap);
      Alcotest.(check int)
        "both continuations run exactly once" 2 (Atomic.get completed);
      Alcotest.(check string)
        "current capture contains both complete records"
        "test.exe: [DEBUG] first\ntest.exe: [DEBUG] second\n"
        captured)

let suite =
  ( "log",
    [
      Alcotest.test_case "worker reporting preserves capture" `Quick
        reporting_from_workers;
    ] )
