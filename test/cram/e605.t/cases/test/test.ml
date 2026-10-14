let () =
  match Sys.argv with
  | [| _; "dune-rules" |] ->
      print_string "(rule (alias runtest) (action (run %{exe:../test.exe})))\n"
  | _ -> Test_config.run ()
