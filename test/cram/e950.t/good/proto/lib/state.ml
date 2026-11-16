type t = Idle | Busy
type error = Bad

let v = Idle
let handle t = function "bad" -> Error Bad | _ -> Ok t

let action t = function
  | `Start -> Busy
  | `Stop -> if t = Idle then invalid_arg "State: stopped while idle" else Idle

let reduce t e = action t e
let machine = Fsm.Process.v ~reduce
