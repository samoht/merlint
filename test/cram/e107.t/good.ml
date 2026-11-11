let write path data =
  if path = "" then Error (`Msg "empty path") else Ok (String.length data)

let save path data =
  match write path data with
  | Ok _ -> Ok ()
  | Error _ as e -> e

let save_or_fail path data =
  match write path data with
  | Ok _ -> ()
  | Error (`Msg m) -> failwith m

(* What ignore drops here is a count, not an error. *)
let count path = ignore (String.length path)

(* A fuzz test asks only that the parser does not raise: both outcomes pass. *)
let fuzz data = match write "fuzz" data with Ok _ | Error _ -> ()
