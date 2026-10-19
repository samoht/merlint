let setup_log log_level =
  Fmt_tty.setup_std_outputs ();
  Logs.set_level log_level;
  let report src level ~over k msgf =
    let app = (Alcotest_engine.Formatters.get_stdout () :> Format.formatter) in
    let dst = (Alcotest_engine.Formatters.get_stderr () :> Format.formatter) in
    let reporter = Logs_fmt.reporter ~app ~dst () in
    reporter.Logs.report src level ~over k msgf
  in
  Logs.set_reporter { Logs.report }

let () = setup_log (Some Debug)

let () =
  let suites =
    [
      Test_categories.suite;
      Test_file_kind.suite;
      Test_config.suite;
      Test_config_parser.suite;
      Test_rule_config.suite;
      Test_project.suite;
      Test_worktree.suite;
      Test_build.suite;
      Test_issue.suite;
      Test_edit.suite;
      Test_location.suite;
      Test_report.suite;
      Test_engine.suite;
      Test_engine.progress_suite;
      Test_engine.provenance_suite;
      Test_engine.workspace_config_suite;
      Test_engine.recovery_suite;
      Test_naming.suite;
      Test_filter.suite;
      Test_docs.suite;
      Test_doc.suite;
      Test_doc_refs.suite;
      Test_command.suite;
      Test_context.suite;
      Test_data.suite;
      Test_file_view.suite;
      Test_doc_comments.suite;
      Test_ast.suite;
      Test_outline.suite;
      Test_suite.suite;
      Test_protocol_modules.suite;
      Test_function_metrics.suite;
      Test_loc.suite;
      Test_type_kind.suite;
      Test_example.suite;
      Test_file.suite;
      Test_path.suite;
      Test_fs.suite;
      Test_guide.suite;
      Test_profiling.suite;
      Test_rule.suite;
      Test_config_doc.suite;
      Test_probe_events.suite;
      Test_e610.suite;
      Test_exit_status.suite;
    ]
  in
  Alcotest.run "merlint" suites
