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
  Alcotest.run "merlint rules"
    [
      Test_e001.suite;
      Test_e005.suite;
      Test_e010.suite;
      Test_e100.suite;
      Test_e101.suite;
      Test_e105.suite;
      Test_e106.suite;
      Test_e110.suite;
      Test_e200.suite;
      Test_e205.suite;
      Test_e210.suite;
      Test_e215.suite;
      Test_e216.suite;
      Test_e217.suite;
      Test_e218.suite;
      Test_e219.suite;
      Test_e220.suite;
      Test_e221.suite;
      Test_e300.suite;
      Test_e305.suite;
      Test_e310.suite;
      Test_e315.suite;
      Test_e320.suite;
      Test_e325.suite;
      Test_e330.suite;
      Test_e331.suite;
      Test_e332.suite;
      Test_e333.suite;
      Test_e334.suite;
      Test_e335.suite;
      Test_e336.suite;
      Test_e340.suite;
      Test_e350.suite;
      Test_e351.suite;
      Test_e400.suite;
      Test_e405.suite;
      Test_e410.suite;
      Test_e415.suite;
      Test_e420.suite;
      Test_e425.suite;
      Test_e500.suite;
      Test_e505.suite;
      Test_e510.suite;
      Test_e515.suite;
      Test_e520.suite;
      Test_e521.suite;
      Test_e522.suite;
      Test_e523.suite;
      Test_e524.suite;
      Test_e525.suite;
      Test_e526.suite;
      Test_e600.suite;
      Test_e605.suite;
      Test_e606.suite;
      Test_e607.suite;
      Test_e610.suite;
      Test_e615.suite;
      Test_e616.suite;
      Test_e617.suite;
      Test_e618.suite;
      Test_e619.suite;
      Test_e620.suite;
      Test_e621.suite;
      Test_e622.suite;
      Test_e700.suite;
      Test_e705.suite;
      Test_e710.suite;
      Test_e715.suite;
      Test_e718.suite;
      Test_e720.suite;
      Test_e721.suite;
      Test_e722.suite;
      Test_e724.suite;
      Test_e725.suite;
      Test_e726.suite;
      Test_e727.suite;
      Test_e800.suite;
      Test_e801.suite;
      Test_e802.suite;
      Test_e803.suite;
      Test_e805.suite;
      Test_e806.suite;
      Test_e807.suite;
      Test_e810.suite;
      Test_e815.suite;
      Test_e816.suite;
      Test_e820.suite;
      Test_e825.suite;
      Test_e830.suite;
      Test_e835.suite;
      Test_e900.suite;
      Test_e905.suite;
      Test_e910.suite;
      Test_e912.suite;
      Test_e913.suite;
      Test_project_index.suite;
      Test_e915.suite;
      Test_e916.suite;
      Test_e920.suite;
      Test_e921.suite;
      Test_e922.suite;
      Test_e923.suite;
      Test_e930.suite;
      Test_e931.suite;
      Test_e932.suite;
      Test_e940.suite;
      Test_e941.suite;
      Test_e942.suite;
      Test_e943.suite;
      Test_e944.suite;
      Test_e945.suite;
      Test_e946.suite;
      Test_e947.suite;
      Test_e948.suite;
      Test_e949.suite;
      Test_e950.suite;
      Test_e951.suite;
      Test_e952.suite;
      Test_e953.suite;
      Test_e954.suite;
      Test_e955.suite;
      Test_e956.suite;
      Test_e957.suite;
      Test_e958.suite;
      Test_e959.suite;
      Test_script.suite;
      Test_dep_deps.suite;
      Test_interop.suite;
      Test_opam_tags.suite;
      Test_query.suite;
      Test_suite.suite;
    ]
