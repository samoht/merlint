let write path data =
  if path = "" then Error (`Msg "empty path") else Ok (String.length data)

let save path data = ignore (write path data)
let save_piped path data = write path data |> ignore
let save_applied path data = ignore @@ write path data
let save_bound path data = let _ = write path data in ()
let save_named path data = let _written = write path data in ()
