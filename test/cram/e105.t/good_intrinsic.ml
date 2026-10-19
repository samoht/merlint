external propagate : exn -> 'a = "%raise"

let protect cleanup f =
  try f ()
  with exn ->
    cleanup ();
    propagate exn
