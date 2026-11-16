type t = Idle

let v = Idle

let handle t = function
  | "bad" -> failwith "nope"
  | "unreachable" -> assert false
  | _ -> t

let check t = if t = Idle then invalid_arg "check" else t
let reduce t () = check t
let exported _ () = invalid_arg "exported"
let machine = Fsm.Process.v ~reduce
let other = Fsm.Process.v ~reduce:exported
let direct t = check t
