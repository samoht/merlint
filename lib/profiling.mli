(** Simple profiling module for measuring execution times. *)

(** Type of operation being timed. *)
type operation_type =
  | Merlin of string  (** Typed-tree load of a file *)
  | Parse of string  (** Read and parse of a file's source *)
  | File_rule of { rule_code : string; filename : string }
      (** File-scoped rule *)
  | Project_rule of string  (** Project-scoped rule code *)
  | Other of string  (** Other operations *)

type timing = { operation : operation_type; duration : float }
(** A single timing record with operation type and duration in seconds. *)

type t
(** Profiling state. *)

val equal : t -> t -> bool
(** [equal a b] returns true if [a] and [b] have equal timings. Uses polymorphic
    equality. *)

val compare : t -> t -> int
(** [compare a b] returns a comparison result between [a] and [b]. Uses
    polymorphic comparison. *)

val pp : t Fmt.t
(** [pp] is a pretty-printer for the profiling state. *)

val v : ?clock:(unit -> float) -> unit -> t
(** [v ()] is a new profiling state. [clock] gives the time in seconds; it
    defaults to [Unix.gettimeofday]. *)

val timings : t -> timing list
(** [timings t] is every timing recorded in [t], oldest first. *)

val load : t -> file:string -> (unit -> 'a) -> 'a
(** [load t ~file f] is [f ()], timed as the typed-tree load of [file]. A rule
    that forces the load is not charged for it. *)

val parse : t -> file:string -> (unit -> 'a) -> 'a
(** [parse t ~file f] is [f ()], timed as the read and parse of [file]'s source.
    Like a {!load}, it is not charged to the rule that forces it. *)

val file_rule : t -> rule:string -> file:string -> (unit -> 'a) -> 'a
(** [file_rule t ~rule ~file f] is [f ()], timed as file rule [rule] over
    [file], less the {!load}s and {!parse}s [f] runs in its own fiber. *)

val project_rule : t -> rule:string -> (unit -> 'a) -> 'a
(** [project_rule t ~rule f] is [f ()], timed as project rule [rule], less the
    {!load}s and {!parse}s [f] runs in its own fiber. *)

val add_timing : t -> timing -> unit
(** [add_timing t timing] adds a timing record to the profiling state. *)

val reset_state : t -> unit
(** [reset_state t] clears all timings in the state. *)

val print_summary : t -> unit
(** [print_summary t] prints the timing summary of [t], the compiler-libs lock's
    entries, blocked entries, wait and hold, and the process's user and system
    time so far. *)

val print_file_summary : t -> unit
(** [print_file_summary t] prints per-file breakdown from the given state. *)

val print_rule_summary : t -> unit
(** [print_rule_summary t] prints per-rule breakdown from the given state. *)
