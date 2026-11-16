(** Queries over a unit's {!Fact} tree shared by rules. *)

module Path : sig
  val parts : Fact.Path.t -> string list
  (** [parts path] returns the cleaned components of [path]. *)
end

module Longident : sig
  val parts : Fact.Longident.t -> string list
  (** [parts lid] returns the components of [lid]. *)

  val ends_with : Fact.Longident.t -> string list -> bool
  (** [ends_with lid suffix] checks whether [lid] ends with [suffix]. *)
end

module Expr : sig
  val callee_parts : Fact.Expression.t -> string list option
  (** [callee_parts expr] returns the resolved callee components when [expr] is
      a call-like expression. *)

  val callee_ends_with : Fact.Expression.t -> string list -> bool
  (** [callee_ends_with expr suffix] checks the resolved callee suffix. *)

  val calls : Fact.Expression.t -> string list -> bool
  (** [calls expr suffix] checks whether [expr] calls a callee ending in
      [suffix]. *)

  val application :
    Fact.Expression.t -> Fact.Expression.t * Fact.Expression.t list
  (** [application expr] flattens a curried application into its head expression
      and supplied unlabelled arguments, preserving source order. *)

  val positional_args :
    (Fact.arg_label * Fact.Expression.t option) list -> Fact.Expression.t list
  (** [positional_args args] returns the supplied unlabelled call arguments. *)

  val string : Fact.Expression.t -> string option
  (** [string expr] returns the string constant carried by [expr], if any. *)

  val body : Fact.Expression.t -> Fact.Expression.t
  (** [body expr] unwraps function expressions to their body expression. *)

  val applies_format : format:Fact.Expression.t -> Fact.Expression.t -> bool
  (** [applies_format ~format expr] is [true] when [expr]'s type is the result
      type of [format], a [format4] or [format6] value: the application [expr]
      supplied every argument [format] names, whatever abbreviation of that
      result type the context gave it. It compares type nodes; [false] when
      [format]'s type is not a format type. *)
end

module Pattern : sig
  val var_name : Fact.Pattern.t -> string option
  (** [var_name pat] returns the variable name bound by [pat], if any. *)
end
