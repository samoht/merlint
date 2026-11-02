let read path =
  try Some (open_in path)
  with e ->
    prerr_endline (Printexc.to_string e);
    None
