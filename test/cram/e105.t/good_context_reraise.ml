let protect f =
  try f () with
  | exn ->
      let bt = Printexc.get_raw_backtrace () in
      Eio.Exn.reraise_with_context exn bt "operation failed"
