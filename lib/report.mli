(** Pass and fail marks for the terminal report. *)

val print_status : bool -> string
(** [print_status passed] is the check mark when [passed] and the cross
    otherwise. *)

val print_color : bool -> string -> string
(** [print_color passed text] is [text] styled green when [passed] and red
    otherwise. *)
