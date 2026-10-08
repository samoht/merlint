(** E957: Source licence outside its package's licence. *)

val identifiers : string -> string list
(** [identifiers expr] is the licence identifiers of the SPDX licence expression
    [expr] (SPDX 2.3, Annex D), lowercased, without the [AND], [OR] and [WITH]
    operators, the exception after each [WITH], the parentheses and a trailing
    [+]. *)

val rule : Rule.t
(** [rule] is the E957 rule definition. *)
