exception Cancelled

let protect f =
  try f () with
  | exn -> (
      match exn with Cancelled -> raise exn | _ -> Error "failed")
