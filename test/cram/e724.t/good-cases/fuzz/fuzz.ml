(** A fuzz driver that prints the rule running its property. *)

let () =
  match Sys.argv with
  | [| _; "dune-rules" |] ->
      print_string "(rule\n (alias runtest)\n (action (run %{exe:../fuzz.exe})))\n"
  | _ -> ()
