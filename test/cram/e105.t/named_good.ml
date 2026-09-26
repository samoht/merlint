let stat path =
  match Unix.stat path with
  | st -> Some st
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> None
