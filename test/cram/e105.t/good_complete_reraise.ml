let protect choose f =
  try f () with
  | exn -> (
      match choose () with
      | true -> raise exn
      | false -> Printexc.raise_with_backtrace exn (Printexc.get_raw_backtrace ()))
