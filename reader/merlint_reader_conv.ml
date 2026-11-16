(* The converters a shim calls back into: the reader's own, for the forms every
   compiler spells alike. *)

module F = Fact

type t = {
  loc : Location.t -> F.loc;
  string_loc : string Location.loc -> string F.located;
  longident : Longident.t Location.loc -> F.Longident.t F.located;
  path : Path.t -> F.Path.t;
  ident : Ident.t -> F.Ident.t;
  arg_label : Asttypes.arg_label -> F.arg_label;
  type_expr : Types.type_expr -> F.Type.t;
  attributes : Parsetree.attributes -> F.Attribute.t list;
  expression : Typedtree.expression -> F.Expression.t;
  pattern : Typedtree.pattern -> F.Pattern.t;
  core_type : Typedtree.core_type -> F.Core_type.t;
  module_expr : Typedtree.module_expr -> F.Module_expr.t;
  structure_item : Typedtree.structure_item -> F.Structure.item;
  open_declaration : Typedtree.open_declaration -> F.Open_declaration.t;
  extension_constructor :
    Typedtree.extension_constructor -> F.Extension_constructor.t;
  value_case : Typedtree.value Typedtree.case -> F.Expression.case;
  computation_case : Typedtree.computation Typedtree.case -> F.Expression.case;
  module_type : Types.module_type -> F.Module_type.t;
}
