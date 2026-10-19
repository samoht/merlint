external propagate : exn -> 'a = "%raise"

let protect cleanup f =
  try f ()
  with exn ->
    cleanup ();
    propagate exn

external propagate_again : exn -> 'a = "%reraise"
external propagate_notrace : exn -> 'a = "%raise_notrace"

let protect_again cleanup f =
  try f ()
  with exn ->
    cleanup ();
    propagate_again exn

let protect_notrace cleanup f =
  try f ()
  with exn ->
    cleanup ();
    propagate_notrace exn
