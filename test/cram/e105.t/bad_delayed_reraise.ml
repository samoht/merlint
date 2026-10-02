let protect f =
  try f () with
  | exn ->
      let later () = raise exn in
      ignore later;
      ()
