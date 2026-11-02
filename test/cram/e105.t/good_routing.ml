(* A catch combinator transports the original exception to its caller's
   handler; collecting it as typed data preserves that same choice. *)
let catch f on_error =
  match f () with value -> value | exception exn -> on_error exn

let deferred f on_error () = try f () () with exn -> on_error exn ()
let collect f = match f () with () -> None | exception exn -> Some exn

let aliased f on_error =
  try f ()
  with exn ->
    let original = exn in
    on_error original
