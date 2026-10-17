(** [t] is the state. *)
type t

(** [mode] selects how [make] runs. *)
type mode = Fast | Slow

module type S = sig end

(** [make x] builds a [t] in mode [Fast], a [t] again, for an [S]. *)
val make : int -> t
