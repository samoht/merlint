module String_map = Map.Make (String)

(* Each path as one key: absolute, with its links resolved where it exists,
   so [lib/a.ml], [./lib/a.ml] and the realpath of either are one file. *)
let canonical path =
  let path = Fpath.v path in
  let path =
    if Fpath.is_rel path then Fpath.(v (Sys.getcwd ()) // path) else path
  in
  try Unix.realpath (Fpath.to_string path)
  with Unix.Unix_error _ ->
    Fpath.(path |> normalize |> rem_empty_seg |> to_string)

type t = string String_map.t

let empty = String_map.empty

let codec =
  let module C = Json.Codec in
  C.Object.map ~kind:"overlay" Fun.id
  |> C.Object.member "Replace" (C.Object.as_string_map C.string) ~enc:Fun.id
  |> C.Object.error_unknown |> C.Object.seal

let err_overlay path fmt =
  Fmt.kstr (fun s -> Error s) ("overlay %s: " ^^ fmt) path

let of_file path =
  match In_channel.with_open_bin path In_channel.input_all with
  | exception Sys_error e -> err_overlay path "%s" e
  | s -> (
      match Json.of_string codec s with
      | Error e -> err_overlay path "%s" (Json.Error.to_string e)
      | Ok replace ->
          Ok
            (String_map.fold
               (fun p r acc ->
                 let r = if r = "" then "" else canonical r in
                 String_map.add (canonical p) r acc)
               replace String_map.empty))

let load t read path =
  match String_map.find_opt (canonical path) t with
  | Some r when r <> "" -> read r
  | Some _ | None -> read path

let absent ~root t =
  let root = canonical root in
  String_map.fold
    (fun p r acc ->
      if r <> "" then acc
      else
        let rel =
          match Fpath.relativize ~root:(Fpath.v root) (Fpath.v p) with
          | Some rel
            when not (String.starts_with ~prefix:".." (Fpath.to_string rel)) ->
              Fpath.to_string rel
          | Some _ | None -> p
        in
        rel :: acc)
    t []
  |> List.rev
