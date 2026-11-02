let find tbl key =
  match Hashtbl.find tbl key with v -> Some v | exception _ -> None
