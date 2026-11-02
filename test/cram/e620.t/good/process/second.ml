let () =
  assert (Sys.argv = [| Sys.argv.(0); "start-second" |]);
  print_endline "second:start-second"
