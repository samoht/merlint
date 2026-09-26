let open_or_none path =
  try Some (open_in path) with
  | e -> ( match e with Sys_error _ -> None | e -> raise e)
