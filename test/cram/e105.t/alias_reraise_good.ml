let protect f =
  try f ()
  with exn -> (
    let same = exn in
    match same with
    | Failure _ as alias -> raise alias
    | alias ->
        Printexc.raise_with_backtrace alias (Printexc.get_raw_backtrace ()))
