(** Walks of a unit's {!Fact} tree.

    A walk visits every node of a tree, each in the order the source writes it,
    and calls the function of its kind on it. An {!type-iterator} gives one
    function per kind; each of {!default}'s visits the node's children, so a
    walk that overrides one calls the default to go on below it. *)

open Fact

type iterator = {
  structure_item : iterator -> Structure.item -> unit;
  signature_item : iterator -> Signature.item -> unit;
  value_binding : iterator -> Value_binding.t -> unit;
  expr : iterator -> Expression.t -> unit;
  pat : iterator -> Pattern.t -> unit;
  case : iterator -> Expression.case -> unit;
  module_expr : iterator -> Module_expr.t -> unit;
  module_type : iterator -> Module_type_expr.t -> unit;
  typ : iterator -> Core_type.t -> unit;
  attribute : iterator -> Attribute.t -> unit;
  type_declaration : iterator -> Type_declaration.t -> unit;
  type_extension : iterator -> Type_extension.t -> unit;
  type_exception : iterator -> Type_exception.t -> unit;
  value_declaration : iterator -> Value_declaration.t -> unit;
  module_binding : iterator -> Module_binding.t -> unit;
  module_declaration : iterator -> Module_declaration.t -> unit;
}
(** The type for iterators: what each kind of node does. *)

val default : iterator
(** [default] visits each node's children and does nothing else. *)

val tree : iterator -> tree -> unit
(** [tree w t] walks [t] with [w]. *)
