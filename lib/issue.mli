(** Issue types and formatting. *)

type 'a t
(** Issue with a specific payload type. *)

val v : ?loc:Location.t -> ?severity:int -> ?measure:int -> 'a -> 'a t
(** [v ?loc ?severity ?measure payload] creates a new issue. Severity defaults
    to 0; higher values indicate more severe issues. [measure] is the quantity
    the rule bounds, for a rule that bounds one: a gate that compares two
    readings counts a finding whose measure grew as new. *)

val payload : 'a t -> 'a
(** [payload issue] returns the payload of an issue. *)

val pp : 'a Fmt.t -> 'a t Fmt.t
(** [pp payload_pp] creates a pretty-printer. *)

val message : 'a Fmt.t -> 'a t -> string
(** [message payload_pp issue] renders only the issue payload. *)

val compare : 'a t -> 'a t -> int
(** [compare a b] compares issues by severity (descending), then by location. *)

val location : 'a t -> Location.t option
(** [location issue] returns the location of an issue. *)

val severity : 'a t -> int
(** [severity issue] returns the severity of an issue. *)

val measure : 'a t -> int option
(** [measure issue] is the quantity the rule bounds, if it bounds one. *)
