type t = string
let parse s = s
let ( @> ) x y = x ^ y
let ( <@ ) x y = y ^ x
let border_current = "border-current"
let default = "default"
let create ?(debug = false) ~name t =
  if debug then name ^ t else t
let make ?foo ?bar () =
  match foo, bar with
  | Some n, Some s -> string_of_int n ^ s
  | Some n, None -> string_of_int n
  | None, Some s -> s
  | None, None -> default
let of_string s = s
let concat sep parts = String.concat sep parts
let of_pair (x, y) = string_of_int x ^ string_of_int y
let describe t = if t = "" then "empty" else "full"
let skip () = raise Exit
