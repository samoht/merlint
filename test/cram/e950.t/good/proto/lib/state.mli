type t = Idle | Busy
type error = Bad

val v : t
val handle : t -> string -> (t, error) result
val machine : (t, [ `Start | `Stop ]) Fsm.Process.t
