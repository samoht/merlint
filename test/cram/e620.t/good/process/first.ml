let () =
  assert (Sys.argv = [| Sys.argv.(0); "start-first" |]);
  print_endline "first:start-first";
  exit 2
