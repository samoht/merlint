let protect choose f =
  try f () with
  | exn -> if choose () then raise exn else raise_notrace exn
