(* A local fallback is not the caller's handler, even under the same name. *)
let shadowed f on_error =
  ignore on_error;
  let on_error _ = 0 in
  try f () with exn -> on_error exn

let replaced f on_error =
  try f ()
  with exn ->
    ignore exn;
    on_error (Failure "replacement")

let lost f =
  try f ()
  with exn ->
    ignore exn;
    Some (Failure "replacement")

let discarded f =
  try f ()
  with exn ->
    let saved = Some exn in
    ignore saved;
    None

let discarded_match f =
  try f () with exn -> ( match Some exn with Some _ -> None | None -> None)
