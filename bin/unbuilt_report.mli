(** Sources outside the active build context. *)

val print : report_path:(string -> string) -> string list -> unit
(** [print ~report_path files] names each file whose typed rules do not run in
    this context. *)
