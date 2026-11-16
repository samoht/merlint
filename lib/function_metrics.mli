(** Control-flow metrics of top-level value bindings, read from a unit's facts.
*)

type complexity = {
  total : int;
  if_then_else : int;
  matches : int;
  try_handlers : int;
  boolean_operators : int;
  loops : int;
}
(** Control-flow complexity counters for an expression. *)

type value = {
  name : string;
  loc : Fact.loc;
  is_function : bool;
  complexity : int;
  complexity_breakdown : complexity;
  nesting : int;
  match_cases : int;
  trailing_record_fields : int;
  pure_data : bool;
}
(** Top-level value metrics consumed by complexity and size rules. *)

val complexity : Fact.Expression.t -> int
(** [complexity expr] returns the cyclomatic complexity of [expr]. *)

val nesting : Fact.Expression.t -> int
(** [nesting expr] returns the maximum control-flow nesting depth of [expr]. *)

val of_structure : Fact.Structure.t -> value list
(** [of_structure structure] extracts metrics for top-level value bindings. *)

val of_nesting_structure : Fact.Structure.t -> value list
(** [of_nesting_structure structure] includes local bindings and anonymous
    callbacks for nesting analysis. *)
