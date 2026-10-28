(** A fuzz driver that prints its property's rule under another alias. *)

let () =
  match Sys.argv with
  | [| _; "dune-rules" |] ->
      print_string "(rule\n (alias smoke)\n (action (run %{exe:../fuzz.exe})))\n"
  | _ -> ()
