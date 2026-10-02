let protect f =
  try f () with
  | _exn ->
      let exn = Failure "replacement" in
      raise exn
