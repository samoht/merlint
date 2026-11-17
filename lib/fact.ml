(* The definitions are the interface's; this file depends on the standard
   library alone, so the reader compiles it as merlint does. *)

type position = { line : int; col : int; offset : int }
type loc = { start : position; stop : position; ghost : bool }
type 'a located = { txt : 'a; loc : loc }

module Ident = struct
  type scope = Local | Persistent | Predef
  type t = { name : string; stamp : int; scope : scope }

  let name t = t.name
  let persistent t = t.scope = Persistent

  let same a b =
    String.equal a.name b.name
    &&
    match (a.scope, b.scope) with
    | Local, Local -> a.stamp = b.stamp
    | Persistent, Persistent | Predef, Predef -> true
    | _ -> false

  let pp ppf t = Format.pp_print_string ppf t.name
end

module Path = struct
  type t =
    | Ident of Ident.t
    | Dot of t * string
    | Apply of t * t
    | Derived of t * string option

  let rec name = function
    | Ident id -> id.name
    | Dot (p, s) -> name p ^ "." ^ s
    | Apply (f, x) -> name f ^ "(" ^ name x ^ ")"
    | Derived (p, Some s) -> name p ^ "." ^ s
    | Derived (p, None) -> name p

  let rec head = function
    | Ident id -> id
    | Dot (p, _) | Apply (p, _) | Derived (p, _) -> head p

  let rec last = function
    | Ident id -> id.name
    | Dot (_, s) | Derived (_, Some s) -> s
    | Apply (_, x) -> last x
    | Derived (p, None) -> last p

  let flatten p =
    let rec go acc = function
      | Ident id -> Some (id, acc)
      | Dot (p, s) -> go (s :: acc) p
      | Apply _ -> None
      | Derived (p, _) -> go acc p
    in
    go [] p

  let rec same a b =
    match (a, b) with
    | Ident a, Ident b -> Ident.same a b
    | Dot (a, s), Dot (b, t) -> String.equal s t && same a b
    | Apply (f, x), Apply (g, y) -> same f g && same x y
    | Derived (a, s), Derived (b, t) ->
        Option.equal String.equal s t && same a b
    | _ -> false

  let predef name = Ident { Ident.name; stamp = 0; scope = Predef }
  let pp ppf p = Format.pp_print_string ppf (name p)
end

module Longident = struct
  type t = Name of string | Dot of t * string | Apply of t * t

  let flatten l =
    let rec go acc = function
      | Name s -> s :: acc
      | Dot (l, s) -> go (s :: acc) l
      | Apply _ -> acc
    in
    go [] l

  let last = function Name s | Dot (_, s) -> s | Apply _ -> ""
end

type arg_label = Nolabel | Labelled of string | Optional of string

module Type = struct
  type t = { id : int; mutable desc : desc }

  and desc =
    | Var of string option
    | Univar of string option
    | Arrow of arg_label * t * t
    | Tuple of (string option * t) list
    | Constr of Path.t * t list
    | Object of t
    | Field of string * t * t
    | Nil
    | Variant of row
    | Poly of t * t list
    | Package of Path.t * (string list * t) list
    | Other of t list

  and row = {
    tags : (string * tag) list;
    more : t;
    closed : bool;
    name : (Path.t * t list) option;
  }

  and tag = Present of t option | Either of bool * t list | Absent

  let v id desc = { id; desc }
  let set t desc = t.desc <- desc
  let equal a b = a.id = b.id
end

module Value = struct
  type kind = Plain | Primitive of { name : string; arity : int } | Other
  type t = { type_ : Type.t; kind : kind }
end

module Field = struct
  type t = { name : string; mutable_ : bool; type_ : Type.t }
end

module Constructor = struct
  type t = { name : string; args : args; result : Type.t option }
  and args = Tuple of Type.t list | Record of Field.t list
end

module Type_decl = struct
  type t = {
    params : Type.t list;
    kind : kind;
    manifest : Type.t option;
    private_ : bool;
  }

  and kind =
    | Abstract
    | Record of Field.t list
    | Variant of Constructor.t list
    | Open
end

module Module_type = struct
  type t =
    | Ident of Path.t
    | Signature of signature
    | Functor of t option * t
    | Alias of Path.t

  and signature = item list

  and item =
    | Value of Ident.t * Value.t
    | Type of Ident.t * Type_decl.t
    | Module of Ident.t * t
    | Module_type of Ident.t * t option
    | Other
end

module Attribute = struct
  type t = { name : string located; payload : payload; loc : loc }
  and payload = String of string * loc | Idents of string list list | Other
end

module Constant = struct
  type t =
    | Int of string
    | Char of char
    | String of string * loc * string option
    | Float of string
end

type rec_flag = Nonrecursive | Recursive
type partial = Partial | Total

module Core_type = struct
  type t = {
    desc : desc;
    type_ : Type.t;
    loc : loc;
    attributes : Attribute.t list;
  }

  and desc =
    | Constr of Path.t * Longident.t located * t list
    | Arrow of arg_label * t * t
    | Other of t list
end

module Pattern = struct
  type t = {
    desc : desc;
    loc : loc;
    type_ : Type.t;
    attributes : Attribute.t list;
    constraints : Core_type.t list;
  }

  and desc =
    | Any
    | Var of Ident.t * string located
    | Alias of t * Ident.t * string located
    | Constant of Constant.t
    | Tuple of (string option * t) list
    | Construct of Longident.t located * string * t list
    | Variant of string * t option
    | Record of (Longident.t located * string * t) list * bool
    | Array of t list
    | Lazy of t
    | Or of t * t
    | Value of t
    | Exception of t
    | Other of t list
end

module Label_declaration = struct
  type t = {
    id : Ident.t;
    name : string located;
    mutable_ : bool;
    type_ : Core_type.t;
    loc : loc;
    attributes : Attribute.t list;
  }
end

module Constructor_declaration = struct
  type t = {
    id : Ident.t;
    name : string located;
    args : args;
    result : Core_type.t option;
    loc : loc;
    attributes : Attribute.t list;
  }

  and args = Tuple of Core_type.t list | Record of Label_declaration.t list
end

module Type_declaration = struct
  type t = {
    id : Ident.t;
    name : string located;
    params : Core_type.t list;
    decl : Type_decl.t;
    kind : kind;
    private_ : bool;
    manifest : Core_type.t option;
    loc : loc;
    attributes : Attribute.t list;
  }

  and kind =
    | Abstract
    | Variant of Constructor_declaration.t list
    | Record of Label_declaration.t list
    | Open
end

module Extension_constructor = struct
  type t = {
    id : Ident.t;
    name : string located;
    kind : kind;
    loc : loc;
    attributes : Attribute.t list;
  }

  and kind =
    | Decl of Constructor_declaration.args * Core_type.t option
    | Rebind of Path.t * Longident.t located
end

module Type_extension = struct
  type t = {
    path : Path.t;
    written : Longident.t located;
    constructors : Extension_constructor.t list;
    loc : loc;
    attributes : Attribute.t list;
  }
end

module Type_exception = struct
  type t = {
    constructor : Extension_constructor.t;
    loc : loc;
    attributes : Attribute.t list;
  }
end

module Value_declaration = struct
  type t = {
    id : Ident.t;
    name : string located;
    type_ : Core_type.t;
    prim : string list;
    loc : loc;
    attributes : Attribute.t list;
  }
end

module Open_description = struct
  type t = {
    path : Path.t;
    written : Longident.t located;
    override : bool;
    loc : loc;
    attributes : Attribute.t list;
  }
end

module Class_field = struct
  type t = { desc : desc; loc : loc; attributes : Attribute.t list }

  and desc =
    | Variable of string * Core_type.t
    | Method of string * Core_type.t
    | Other
end

module rec Expression : sig
  type t = {
    desc : desc;
    loc : loc;
    type_ : Type.t;
    attributes : Attribute.t list;
    constraints : Core_type.t list;
  }

  and desc =
    | Ident of Path.t * Longident.t located * Value.t
    | Constant of Constant.t
    | Let of rec_flag * Value_binding.t list * t
    | Function of Function_param.t list * body
    | Apply of t * (arg_label * t option) list
    | Match of t * case list * case list * partial
    | Try of t * case list * case list
    | Tuple of (string option * t) list
    | Construct of Longident.t located * string * t list
    | Variant of string * t option
    | Record of { fields : (string * record_field) list; extended : t option }
    | Field of t * Longident.t located * string
    | Setfield of t * Longident.t located * string * t
    | Array of t list
    | If of t * t * t option
    | Sequence of t * t
    | While of t * t
    | For of { index : Ident.t; low : t; high : t; body : t }
    | Send of t * string
    | New of Path.t
    | Instvar of Path.t
    | Setinstvar of Path.t * t
    | Override of (string located * t) list
    | Local of Structure.item * t
    | Assert of t
    | Lazy of t
    | Object of t list
    | Pack of Module_expr.t
    | Letop of { let_ : Binding_op.t; ands : Binding_op.t list; body : case }
    | Unreachable
    | Extension_constructor of Longident.t located * Path.t
    | Atomic_loc of t * Longident.t located * string

  and record_field = Kept | Overridden of Longident.t located * t

  and body =
    | Body of t
    | Cases of {
        cases : case list;
        partial : partial;
        loc : loc;
        attributes : Attribute.t list;
      }

  and case = { lhs : Pattern.t; guard : t option; rhs : t }
end =
  Expression

and Binding_op : sig
  type t = {
    op : Path.t;
    name : string located;
    expression : Expression.t;
    loc : loc;
  }
end =
  Binding_op

and Function_param : sig
  type t = { label : arg_label; param : Ident.t; kind : kind; loc : loc }
  and kind = Pattern of Pattern.t | Default of Pattern.t * Expression.t
end =
  Function_param

and Value_binding : sig
  type t = {
    pattern : Pattern.t;
    expression : Expression.t;
    attributes : Attribute.t list;
    loc : loc;
  }
end =
  Value_binding

and Module_expr : sig
  type t = {
    desc : desc;
    loc : loc;
    type_ : Module_type.t;
    attributes : Attribute.t list;
  }

  and desc =
    | Ident of Path.t * Longident.t located
    | Structure of Structure.t
    | Functor of Functor_parameter.t * t
    | Apply of t * t
    | Apply_unit of t
    | Constraint of t * Module_type_expr.t option
    | Unpack of Expression.t
end =
  Module_expr

and Functor_parameter : sig
  type t =
    | Unit
    | Named of Ident.t option * string option located * Module_type_expr.t
end =
  Functor_parameter

and Module_type_expr : sig
  type t = {
    desc : desc;
    type_ : Module_type.t;
    loc : loc;
    attributes : Attribute.t list;
  }

  and desc =
    | Ident of Path.t * Longident.t located
    | Signature of Signature.t
    | Functor of Functor_parameter.t * t
    | With of t * constraint_ list
    | Typeof of Module_expr.t
    | Alias of Path.t * Longident.t located

  and constraint_ =
    | Type of Type_declaration.t
    | Type_subst of Type_declaration.t
    | Module of Path.t * Longident.t located
    | Module_subst of Path.t * Longident.t located
    | Module_type of t
    | Module_type_subst of t
end =
  Module_type_expr

and Module_binding : sig
  type t = {
    id : Ident.t option;
    name : string option located;
    expr : Module_expr.t;
    attributes : Attribute.t list;
    loc : loc;
  }
end =
  Module_binding

and Module_declaration : sig
  type t = {
    id : Ident.t option;
    name : string option located;
    type_ : Module_type_expr.t;
    attributes : Attribute.t list;
    loc : loc;
  }
end =
  Module_declaration

and Module_type_declaration : sig
  type t = {
    id : Ident.t;
    name : string located;
    type_ : Module_type_expr.t option;
    attributes : Attribute.t list;
    loc : loc;
  }
end =
  Module_type_declaration

and Open_declaration : sig
  type t = {
    expr : Module_expr.t;
    override : bool;
    loc : loc;
    attributes : Attribute.t list;
  }
end =
  Open_declaration

and Include_declaration : sig
  type t = {
    expr : Module_expr.t;
    signature : Module_type.signature;
    loc : loc;
    attributes : Attribute.t list;
  }
end =
  Include_declaration

and Include_description : sig
  type t = {
    type_ : Module_type_expr.t;
    signature : Module_type.signature;
    loc : loc;
    attributes : Attribute.t list;
  }
end =
  Include_description

and Class_declaration : sig
  type t = {
    name : string located;
    fields : Class_field.t list;
    expressions : Expression.t list;
    loc : loc;
    attributes : Attribute.t list;
  }
end =
  Class_declaration

and Structure : sig
  type t = item list
  and item = { desc : desc; loc : loc }

  and desc =
    | Eval of Expression.t * Attribute.t list
    | Value of rec_flag * Value_binding.t list
    | Primitive of Value_declaration.t
    | Type of rec_flag * Type_declaration.t list
    | Typext of Type_extension.t
    | Exception of Type_exception.t
    | Module of Module_binding.t
    | Recmodule of Module_binding.t list
    | Modtype of Module_type_declaration.t
    | Open of Open_declaration.t
    | Class of Class_declaration.t list
    | Class_type of Class_declaration.t list
    | Include of Include_declaration.t
    | Attribute of Attribute.t
end =
  Structure

and Signature : sig
  type t = item list
  and item = { desc : desc; loc : loc }

  and desc =
    | Value of Value_declaration.t
    | Type of rec_flag * Type_declaration.t list
    | Typesubst of Type_declaration.t list
    | Typext of Type_extension.t
    | Exception of Type_exception.t
    | Module of Module_declaration.t
    | Modsubst of Path.t * string located
    | Recmodule of Module_declaration.t list
    | Modtype of Module_type_declaration.t
    | Modtypesubst of Module_type_declaration.t
    | Open of Open_description.t
    | Include of Include_description.t
    | Class of Class_declaration.t list
    | Class_type of Class_declaration.t list
    | Attribute of Attribute.t
end =
  Signature

type tree = Implementation of Structure.t | Interface of Signature.t
type unit_facts = { source : string; imports : string list; tree : tree }

module Declaration = struct
  type kind =
    | Value
    | Type
    | Module
    | Module_type
    | Class
    | Class_type
    | Constructor
    | Exception
    | Extension
    | Field
    | Method
    | Instance_variable

  type t = {
    name : string;
    kind : kind;
    loc : loc;
    deprecated : bool;
    deriving : string list;
    arg_labels : arg_label list;
    mutable_field : bool;
    children : t list;
  }
end

module Doc = struct
  type t = { text : string; loc : loc; offset : int; declaration : int * int }
end

type parse = { declarations : Declaration.t list; docs : Doc.t list }

module Nested = struct
  type t = { source : string; name : string }
end

type catalogue = { compiled_from : string option; nested : Nested.t list }
type unusable = Absent | Stale | Partial

type answer =
  | Facts of unit_facts
  | Unusable of unusable
  | Signature of Module_type.signature
  | Parsed of parse
  | Imports of string list
  | Catalogue of catalogue
  | Located of string list
  | Failed of string
