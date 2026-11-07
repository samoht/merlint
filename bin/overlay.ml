module O = Project_index.Overlay

let codec =
  let module C = Json.Codec in
  C.Object.map ~kind:"overlay" Fun.id
  |> C.Object.member "Replace" (C.Object.as_assoc C.string) ~enc:Fun.id
  |> C.Object.error_unknown |> C.Object.seal

let err_overlay path fmt =
  Fmt.kstr (fun s -> Error s) ("overlay %s: " ^^ fmt) path

let of_path what path s =
  match Fpath.of_string s with
  | Ok p -> Ok p
  | Error (`Msg e) -> err_overlay path "%s %S: %s" what s e

let entry path (p, r) =
  match (of_path "path" path p, r) with
  | (Error _ as e), _ -> e
  | Ok p, "" -> Ok (p, None)
  | Ok p, r -> Result.map (fun r -> (p, Some r)) (of_path "replacement" path r)

let of_file path =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error e -> err_overlay path "%s" e
  | s -> (
      match Json.of_string codec s with
      | Error e -> err_overlay path "%s" (Json.Error.to_string e)
      | Ok replace ->
          List.fold_left
            (fun acc b ->
              match (acc, entry path b) with
              | Error _, _ -> acc
              | Ok l, Ok e -> Ok (e :: l)
              | Ok _, (Error _ as e) -> e)
            (Ok []) replace
          |> Result.map (fun l -> O.v (List.rev l)))

let load t read path =
  match Fpath.of_string path with
  | Error _ -> read path
  | Ok p -> (
      match O.find t p with
      | Some (File r) -> read (Fpath.to_string r)
      | Some Absent | None -> read path)

let absent ~root t =
  let root =
    let r = Fpath.v root in
    let r = if Fpath.is_rel r then Fpath.(v (Sys.getcwd ()) // r) else r in
    match Unix.realpath (Fpath.to_string r) with
    | real -> Fpath.v real
    | exception Unix.Unix_error _ -> Fpath.(r |> normalize |> rem_empty_seg)
  in
  List.map
    (fun p ->
      match Fpath.relativize ~root p with
      | Some rel
        when not (String.starts_with ~prefix:".." (Fpath.to_string rel)) ->
          Fpath.to_string rel
      | Some _ | None -> Fpath.to_string p)
    (O.absent t)
