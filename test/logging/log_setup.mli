(** Logging through Alcotest's current capture destinations. *)

val setup : Logs.level option -> unit
(** [setup level] installs the thread-safe test reporter at [level]. *)
