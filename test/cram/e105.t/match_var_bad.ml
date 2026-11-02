let parse s =
  match int_of_string s with
  | n -> Ok n
  | exception exn -> Error (Printexc.to_string exn)
