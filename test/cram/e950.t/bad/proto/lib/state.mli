type t = Idle

val v : t
val handle : t -> string -> t
val exported : t -> unit -> t
val machine : (t, unit) Fsm.Process.t
val other : (t, unit) Fsm.Process.t
val direct : t -> t
