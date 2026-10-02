let protect f =
  try f () with
  | exn ->
      Eio.Exn.reraise_with_context exn (Printexc.get_raw_backtrace ()) "%s"
