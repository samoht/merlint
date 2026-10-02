let protect f =
  try f () with
  | exn -> Printexc.raise_with_backtrace exn
