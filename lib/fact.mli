(** The facts merlint reads from a compilation unit.

    A compilation unit's typed tree, as merlint's rules read it: the nodes they
    walk and the fields they consult, with the types those nodes carry. The
    merlint reader writes it. The reader is compiled by the compiler that built
    the tree it reads, so the facts of every compiler the reader compiles on
    have this one form, and merlint reads this form and no compiler's.

    The definitions keep what merlint reads of the compiler's typed tree and
    nothing else: a node with no field a rule consults keeps its children only,
    under a constructor that says what it is. A difference between compilers
    (labelled tuples, the local [open], [let module] and [let exception] forms,
    the arguments of an application) is resolved by the reader, so these
    definitions name no compiler release.

    Each kind of node is a module, whose type [t] is the node and whose
    constructors and fields are named for what they are: [Expression.Apply],
    [Pattern.Tuple], [e.desc], [e.loc].

    This module depends on the standard library alone: the reader's source
    carries it verbatim, and merlint and the reader compile the same
    definitions, the reader with no library but [compiler-libs]. *)

(** {1:locations Locations} *)

type position = {
  line : int;  (** The line, from 1. *)
  col : int;  (** The column, in bytes from the start of the line, from 0. *)
  offset : int;  (** The offset, in bytes from the start of the file. *)
}
(** The type for positions in a source file. *)

type loc = {
  start : position;  (** The first byte. *)
  stop : position;  (** The position after the last byte. *)
  ghost : bool;
      (** [true] when the compiler made the node up and no source names it. *)
}
(** The type for source ranges. *)

type 'a located = { txt : 'a; loc : loc }
(** The type for a value with the source range that wrote it. *)

(** {1:names Identifiers and paths} *)

(** Identifiers, as the typechecker binds them. *)
module Ident : sig
  (** The type for where an identifier is bound. *)
  type scope =
    | Local  (** Bound in the unit, or in a signature it reads. *)
    | Persistent  (** A compilation unit. *)
    | Predef  (** Predefined by the compiler: [int], [exn], [Not_found]. *)

  type t = { name : string; stamp : int; scope : scope }
  (** The type for identifiers. [stamp] tells apart two local bindings of one
      name. *)

  val name : t -> string
  (** [name t] is [t.name]. *)

  val persistent : t -> bool
  (** [persistent t] is [true] when [t] names a compilation unit. *)

  val same : t -> t -> bool
  (** [same a b] is [true] when [a] and [b] are one binding: one name and one
      stamp for a local identifier, one name otherwise. *)

  val pp : Format.formatter -> t -> unit
  (** [pp] prints the identifier's name. *)
end

(** Paths to a value, a type or a module, as the typechecker resolved them. *)
module Path : sig
  type t =
    | Ident of Ident.t  (** An identifier. *)
    | Dot of t * string  (** [M.x]. *)
    | Apply of t * t  (** [F(X)]. *)
    | Derived of t * string option
        (** A type the compiler derives from another: the record of an inline
            record constructor, named, or of an extension constructor. *)

  val name : t -> string
  (** [name p] is [p] as the compiler prints it: ["Stdlib.List.map"],
      ["F(X).t"]. *)

  val head : t -> Ident.t
  (** [head p] is the identifier [p] starts with. *)

  val last : t -> string
  (** [last p] is the last component of [p]. *)

  val flatten : t -> (Ident.t * string list) option
  (** [flatten p] is [p]'s head and the components after it, or [None] when [p]
      holds an application. *)

  val same : t -> t -> bool
  (** [same a b] is [true] when [a] and [b] are one path. *)

  val predef : string -> t
  (** [predef name] is the path of the predefined type [name], such as ["int"].
  *)

  val pp : Format.formatter -> t -> unit
  (** [pp] prints {!name}. *)
end

(** Long identifiers, as the source wrote them. *)
module Longident : sig
  type t =
    | Name of string  (** [x]. *)
    | Dot of t * string  (** [M.x]. *)
    | Apply of t * t  (** [F(X)]. *)

  val flatten : t -> string list
  (** [flatten l] is the components of [l], an application's dropped. *)

  val last : t -> string
  (** [last l] is the last component of [l]. *)
end

(** {1:types Types, as the compiler records them} *)

(** The type for argument labels. *)
type arg_label =
  | Nolabel  (** [x]. *)
  | Labelled of string  (** [~l:x]. *)
  | Optional of string  (** [?l:x]. *)

(** Type expressions. *)
module Type : sig
  type t = private { id : int; mutable desc : desc }
  (** The type for type expressions. A type is a graph: its nodes are shared and
      may form cycles, as the compiler's are; [id] identifies a node within one
      unit's facts. Read [desc]; only {!v} and {!set} write it. *)

  (** The type for what a type node is. *)
  and desc =
    | Var of string option  (** A type variable, named or not. *)
    | Univar of string option  (** A universally quantified variable. *)
    | Arrow of arg_label * t * t  (** A function type. *)
    | Tuple of (string option * t) list
        (** A tuple, each component with its label if it has one. *)
    | Constr of Path.t * t list  (** A type constructor applied. *)
    | Object of t  (** An object type: its fields. *)
    | Field of string * t * t
        (** A method of an object type and the rest of its fields. *)
    | Nil  (** The end of an object type's fields. *)
    | Variant of row  (** A polymorphic variant type. *)
    | Poly of t * t list  (** A polymorphic type and its universal variables. *)
    | Package of Path.t * (string list * t) list
        (** A first-class module type and its type constraints. *)
    | Other of t list
        (** A type of no form above, with the types it contains. *)

  and row = {
    tags : (string * tag) list;  (** The tags, in order. *)
    more : t;  (** The row variable. *)
    closed : bool;  (** [true] when no tag can be added. *)
    name : (Path.t * t list) option;
        (** The type the compiler names the row by, applied, as for [#t] or a
            row a declaration abbreviates. *)
  }
  (** The type for polymorphic variant rows. *)

  (** The type for one tag of a row. *)
  and tag =
    | Present of t option  (** A tag the type has. *)
    | Either of bool * t list
        (** A tag the type may have: constant or not, its argument types. *)
    | Absent  (** A tag the type does not have. *)

  val v : int -> desc -> t
  (** [v id desc] is a node [id] of description [desc]. The reader makes each
      node once. *)

  val set : t -> desc -> unit
  (** [set t desc] makes [desc] the description of [t]: the reader ties a cycle
      with it, and nothing else writes it. *)

  val equal : t -> t -> bool
  (** [equal a b] is [true] when [a] and [b] are one node. *)
end

(** Values, as an identifier's use resolves them. *)
module Value : sig
  (** The type for kinds of values. *)
  type kind =
    | Plain  (** A value. *)
    | Primitive of { name : string; arity : int }
        (** A primitive, as [external] declares it. *)
    | Other  (** A method, an instance variable or another kind. *)

  type t = { type_ : Type.t; kind : kind }
  (** The type for a value's declaration. *)
end

(** Record fields, as a type's declaration records them. *)
module Field : sig
  type t = { name : string; mutable_ : bool; type_ : Type.t }
  (** The type for a record field's declaration. *)
end

(** Variant constructors, as a type's declaration records them. *)
module Constructor : sig
  type t = {
    name : string;
    args : args;
    result : Type.t option;  (** The result type of a GADT constructor. *)
  }
  (** The type for a variant constructor's declaration. *)

  (** The type for a constructor's arguments. *)
  and args = Tuple of Type.t list | Record of Field.t list
end

(** Type declarations, as a signature records them. *)
module Type_decl : sig
  type t = {
    params : Type.t list;  (** The parameters. *)
    kind : kind;  (** The representation. *)
    manifest : Type.t option;  (** The type it equals, if any. *)
    private_ : bool;  (** [true] for a private type. *)
  }
  (** The type for a type's declaration. *)

  (** The type for a type's representation. *)
  and kind =
    | Abstract  (** No representation. *)
    | Record of Field.t list  (** A record. *)
    | Variant of Constructor.t list  (** A variant. *)
    | Open  (** An extensible variant. *)
end

(** Module types, as the compiler records them. *)
module Module_type : sig
  (** The type for module types. *)
  type t =
    | Ident of Path.t  (** A named module type. *)
    | Signature of signature  (** A signature. *)
    | Functor of t option * t
        (** A functor: its parameter's type, [None] for [()], and its result. *)
    | Alias of Path.t  (** An alias of a module. *)

  and signature = item list
  (** The type for signatures. *)

  (** The type for a signature's items. *)
  and item =
    | Value of Ident.t * Value.t
    | Type of Ident.t * Type_decl.t
    | Module of Ident.t * t
    | Module_type of Ident.t * t option
    | Other  (** An exception, an extension, a class or a class type. *)
end

(** {1:trees Typed trees} *)

(** Attributes, doc comments among them. *)
module Attribute : sig
  type t = {
    name : string located;  (** [deprecated], [ocaml.doc], [warning]. *)
    payload : payload;
    loc : loc;
  }
  (** The type for attributes. *)

  (** The type for an attribute's payload, as far as merlint reads one: a single
      expression, reduced to its strings and names. *)
  and payload =
    | String of string * loc
        (** A string literal: a doc comment's text, a warning specification. *)
    | Idents of string list list
        (** Identifiers, or a tuple of them: [[@@deriving show, eq]] is
            [[["show"]; ["eq"]]]. *)
    | Other  (** Anything else. *)
end

(** Literal constants. *)
module Constant : sig
  (** The type for literal constants. *)
  type t =
    | Int of string  (** An integer of any width, as written. *)
    | Char of char
    | String of string * loc * string option
        (** A string, where it is, and the delimiter of a quoted string. *)
    | Float of string
end

(** The type for [let] and [let rec]. *)
type rec_flag = Nonrecursive | Recursive

(** The type for a match's exhaustiveness. *)
type partial = Partial | Total

(** Type expressions as the source wrote them. *)
module Core_type : sig
  type t = {
    desc : desc;
    type_ : Type.t;  (** The type it denotes. *)
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for written type expressions. *)

  (** The type for the forms of a written type. *)
  and desc =
    | Constr of Path.t * Longident.t located * t list
        (** A type constructor, as resolved and as written, applied. *)
    | Arrow of arg_label * t * t
    | Other of t list
        (** Any other form, with the type expressions it contains. *)
end

(** Patterns. A case of a [match] holds value patterns and exception patterns in
    one tree. *)
module Pattern : sig
  type t = {
    desc : desc;
    loc : loc;
    type_ : Type.t;
    attributes : Attribute.t list;
    constraints : Core_type.t list;
        (** The types the source writes on the pattern: [(p : t)]. *)
  }
  (** The type for patterns. *)

  (** The type for the forms of a pattern. *)
  and desc =
    | Any
    | Var of Ident.t * string located
    | Alias of t * Ident.t * string located
    | Constant of Constant.t
    | Tuple of (string option * t) list
    | Construct of Longident.t located * string * t list
        (** A constructor as written, its name, its arguments. *)
    | Variant of string * t option
    | Record of (Longident.t located * string * t) list * bool
        (** Fields as written with their label names; [true] when closed. *)
    | Array of t list
    | Lazy of t
    | Or of t * t
    | Value of t  (** A value pattern in a [match] case. *)
    | Exception of t  (** [exception p] in a [match] case. *)
    | Other of t list  (** Any other form, with its sub-patterns. *)
end

(** Record fields as the source declares them. *)
module Label_declaration : sig
  type t = {
    id : Ident.t;
    name : string located;
    mutable_ : bool;
    type_ : Core_type.t;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for a declared record field. *)
end

(** Variant constructors as the source declares them. *)
module Constructor_declaration : sig
  type t = {
    id : Ident.t;
    name : string located;
    args : args;
    result : Core_type.t option;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for a declared variant constructor. *)

  (** The type for a constructor's arguments as the source wrote them. *)
  and args = Tuple of Core_type.t list | Record of Label_declaration.t list
end

(** Type declarations as the source wrote them. *)
module Type_declaration : sig
  type t = {
    id : Ident.t;
    name : string located;
    params : Core_type.t list;
    decl : Type_decl.t;  (** The declaration the compiler recorded. *)
    kind : kind;
    private_ : bool;
    manifest : Core_type.t option;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for written type declarations. *)

  (** The type for a type's representation as the source wrote it. *)
  and kind =
    | Abstract
    | Variant of Constructor_declaration.t list
    | Record of Label_declaration.t list
    | Open
end

(** Constructors an extension or an exception declares. *)
module Extension_constructor : sig
  type t = {
    id : Ident.t;
    name : string located;
    kind : kind;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for extension constructors. *)

  (** The type for what an extension constructor is. *)
  and kind =
    | Decl of Constructor_declaration.args * Core_type.t option
        (** A new constructor, its arguments and its result type. *)
    | Rebind of Path.t * Longident.t located
        (** Another name for an existing constructor. *)
end

(** [type t += ...]. *)
module Type_extension : sig
  type t = {
    path : Path.t;
    written : Longident.t located;
    constructors : Extension_constructor.t list;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for type extensions. *)
end

(** [exception E]. *)
module Type_exception : sig
  type t = {
    constructor : Extension_constructor.t;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for exception declarations. *)
end

(** [val] and [external] declarations. *)
module Value_declaration : sig
  type t = {
    id : Ident.t;
    name : string located;
    type_ : Core_type.t;
    prim : string list;  (** An [external]'s primitive names. *)
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for value declarations. *)
end

(** [open] in an interface. *)
module Open_description : sig
  type t = {
    path : Path.t;
    written : Longident.t located;
    override : bool;  (** [true] for [open!]. *)
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for open descriptions. *)
end

(** The fields of a class type. *)
module Class_field : sig
  type t = { desc : desc; loc : loc; attributes : Attribute.t list }
  (** The type for a field of a class type. *)

  (** The type for the forms of a class type's field. *)
  and desc =
    | Variable of string * Core_type.t  (** An instance variable. *)
    | Method of string * Core_type.t  (** A method. *)
    | Other  (** An [inherit], a [constraint] or an attribute. *)
end

(** Expressions. *)
module rec Expression : sig
  type t = {
    desc : desc;
    loc : loc;
    type_ : Type.t;
    attributes : Attribute.t list;
    constraints : Core_type.t list;
        (** The types the source writes on the expression, in the order the
            compiler records them: [(e : t)], [(e : t :> u)], [(e :> u)]. *)
  }
  (** The type for expressions. *)

  (** The type for the forms of an expression. *)
  and desc =
    | Ident of Path.t * Longident.t located * Value.t
    | Constant of Constant.t
    | Let of rec_flag * Value_binding.t list * t
    | Function of Function_param.t list * body
    | Apply of t * (arg_label * t option) list
        (** An application; an argument left out is [None]. *)
    | Match of t * case list * case list * partial
        (** A match, its cases (value and exception patterns), its effect cases,
            its exhaustiveness. *)
    | Try of t * case list * case list
        (** A [try], its handlers, its effect handlers. *)
    | Tuple of (string option * t) list
    | Construct of Longident.t located * string * t list
        (** A constructor as written, its name, its arguments. *)
    | Variant of string * t option
    | Record of {
        fields : (string * record_field) list;
            (** Each label of the record type and how this expression gives it.
            *)
        extended : t option;  (** [{ e with ... }]. *)
      }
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
        (** [let open M in e], [let module M = ... in e],
            [let exception E in e], as the item it binds and its body. *)
    | Assert of t
    | Lazy of t
    | Object of t list  (** An object, with the expressions of its fields. *)
    | Pack of Module_expr.t
    | Letop of { let_ : Binding_op.t; ands : Binding_op.t list; body : case }
    | Unreachable
    | Extension_constructor of Longident.t located * Path.t
    | Atomic_loc of t * Longident.t located * string

  (** The type for how a record expression gives one label. *)
  and record_field =
    | Kept  (** From the extended expression. *)
    | Overridden of Longident.t located * t

  (** The type for a function's body. *)
  and body =
    | Body of t
    | Cases of {
        cases : case list;
        partial : partial;
        loc : loc;
        attributes : Attribute.t list;
      }  (** [function] cases, the last parameter's. *)

  and case = { lhs : Pattern.t; guard : t option; rhs : t }
  (** The type for a case of a [match], a [try] or a [function]. *)
end

(** [let*] and [and*] bindings. *)
and Binding_op : sig
  type t = {
    op : Path.t;  (** The operator, such as [Let_syntax.( let* )]. *)
    name : string located;
    expression : Expression.t;
    loc : loc;
  }
  (** The type for binding operators. *)
end

(** A function's parameters. *)
and Function_param : sig
  type t = { label : arg_label; param : Ident.t; kind : kind; loc : loc }
  (** The type for one parameter of a function. *)

  (** The type for how a parameter binds its argument. *)
  and kind =
    | Pattern of Pattern.t
    | Default of Pattern.t * Expression.t
        (** An optional parameter with its default value. *)
end

(** [let] bindings. *)
and Value_binding : sig
  type t = {
    pattern : Pattern.t;
    expression : Expression.t;
    attributes : Attribute.t list;
    loc : loc;
  }
  (** The type for value bindings. *)
end

(** Module expressions. *)
and Module_expr : sig
  type t = {
    desc : desc;
    loc : loc;
    type_ : Module_type.t;
    attributes : Attribute.t list;
  }
  (** The type for module expressions. *)

  (** The type for the forms of a module expression. *)
  and desc =
    | Ident of Path.t * Longident.t located
    | Structure of Structure.t
    | Functor of Functor_parameter.t * t
    | Apply of t * t
    | Apply_unit of t
    | Constraint of t * Module_type_expr.t option
        (** A module and the module type the source constrains it to. *)
    | Unpack of Expression.t
end

(** A functor's parameter. *)
and Functor_parameter : sig
  (** The type for functor parameters. *)
  type t =
    | Unit
    | Named of Ident.t option * string option located * Module_type_expr.t
end

(** Module types as the source wrote them. *)
and Module_type_expr : sig
  type t = {
    desc : desc;
    type_ : Module_type.t;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for written module types. *)

  (** The type for the forms of a written module type. *)
  and desc =
    | Ident of Path.t * Longident.t located
    | Signature of Signature.t
    | Functor of Functor_parameter.t * t
    | With of t * constraint_ list
        (** A module type and the constraints [with] puts on it. *)
    | Typeof of Module_expr.t
    | Alias of Path.t * Longident.t located

  (** The type for one constraint of a [with]. *)
  and constraint_ =
    | Type of Type_declaration.t  (** [with type t = u]. *)
    | Type_subst of Type_declaration.t  (** [with type t := u]. *)
    | Module of Path.t * Longident.t located
        (** [with module M = N]: the module [N], resolved and as written. *)
    | Module_subst of Path.t * Longident.t located  (** [with module M := N]. *)
    | Module_type of t  (** [with module type S = T]. *)
    | Module_type_subst of t  (** [with module type S := T]. *)
end

(** [module M = ...]. *)
and Module_binding : sig
  type t = {
    id : Ident.t option;
    name : string option located;
    expr : Module_expr.t;
    attributes : Attribute.t list;
    loc : loc;
  }
  (** The type for module bindings. *)
end

(** [module M : ...]. *)
and Module_declaration : sig
  type t = {
    id : Ident.t option;
    name : string option located;
    type_ : Module_type_expr.t;
    attributes : Attribute.t list;
    loc : loc;
  }
  (** The type for module declarations. *)
end

(** [module type S = ...]. *)
and Module_type_declaration : sig
  type t = {
    id : Ident.t;
    name : string located;
    type_ : Module_type_expr.t option;
    attributes : Attribute.t list;
    loc : loc;
  }
  (** The type for module type declarations. *)
end

(** [open] in an implementation. *)
and Open_declaration : sig
  type t = {
    expr : Module_expr.t;
    override : bool;  (** [true] for [open!]. *)
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for open declarations. *)
end

(** [include] in an implementation. *)
and Include_declaration : sig
  type t = {
    expr : Module_expr.t;
    signature : Module_type.signature;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for included modules. *)
end

(** [include] in an interface. *)
and Include_description : sig
  type t = {
    type_ : Module_type_expr.t;
    signature : Module_type.signature;
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for included module types. *)
end

(** Classes and class types. *)
and Class_declaration : sig
  type t = {
    name : string located;
    fields : Class_field.t list;
        (** What a class type declares: its methods and instance variables. *)
    expressions : Expression.t list;  (** The expressions of a class's body. *)
    loc : loc;
    attributes : Attribute.t list;
  }
  (** The type for a class, or for a class type when [expressions] is empty. *)
end

(** Implementations. *)
and Structure : sig
  type t = item list
  (** The type for an implementation's items. *)

  and item = { desc : desc; loc : loc }
  (** The type for implementation items. *)

  (** The type for the forms of an implementation item. *)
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
end

(** Interfaces. *)
and Signature : sig
  type t = item list
  (** The type for an interface's items. *)

  and item = { desc : desc; loc : loc }
  (** The type for interface items. *)

  (** The type for the forms of an interface item. *)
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
end

(** {1:units Units} *)

(** The type for a unit's tree. *)
type tree = Implementation of Structure.t | Interface of Signature.t

type unit_facts = {
  source : string;
      (** The source file the compiler recorded, as it recorded it. *)
  imports : string list;
      (** The compilation units the unit imported, as the linker names them
          ([Spy__Wire]). *)
  tree : tree;
}
(** The type for the facts of a compilation unit. *)

(** {1:parses What a source declares} *)

(** The declarations a source writes, as a parse of it gives them: a rule that
    needs nothing else reads them for a source no build has compiled. *)
module Declaration : sig
  (** The type for a declaration's syntactic kind. *)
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
    name : string;  (** The unqualified name. *)
    kind : kind;
    loc : loc;
        (** The declaration's own range, by which its doc comment is found. *)
    deprecated : bool;  (** [true] when it carries [[@deprecated]]. *)
    deriving : string list;  (** The names its [[@@deriving ...]] lists. *)
    arg_labels : arg_label list;
        (** The labels of the arrow written on it, outermost first, and [[]]
            when it writes no arrow. *)
    mutable_field : bool;  (** [true] for a record field declared [mutable]. *)
    children : t list;
        (** The declarations nested in it: a module's members, a variant's
            constructors, a record's fields. *)
  }
  (** The type for one declaration. *)
end

(** Doc comments. *)
module Doc : sig
  type t = {
    text : string;  (** The comment's body, trimmed. *)
    loc : loc;  (** The comment's own range. *)
    offset : int;  (** The offset in the file at which {!field-text} starts. *)
    declaration : int * int;
        (** The offsets of the first byte of the declaration the comment
            documents and of the byte after its last. *)
  }
  (** The type for a doc comment attached to a declaration. A floating comment,
      between declarations, documents none and is not one. *)
end

type parse = {
  declarations : Declaration.t list;  (** In source order. *)
  docs : Doc.t list;  (** In source order. *)
}
(** The type for what a parse of a source gives. A source that does not parse
    declares and documents nothing. *)

(** Sources a catalogue compiles. *)
module Nested : sig
  type t = {
    source : string;
        (** The file the line directive before the module's first item names, as
            written. *)
    name : string;  (** The module's name. *)
  }
  (** The type for one source a unit compiles as a module of its own, behind the
      line directive that names it. *)
end

type catalogue = {
  compiled_from : string option;
      (** The source the unit records it was compiled from. *)
  nested : Nested.t list;
      (** In structure order, for each module the unit binds: the source its
          structure's first item is located in, then the source of the signature
          it is constrained by, when written. [[]] for a unit that is not a
          complete implementation. *)
}
(** The type for what a unit says of the sources it compiles as modules. *)

(** {1:answers The reader's answers} *)

(** The type for why a unit's typed tree cannot answer for its source. *)
type unusable =
  | Absent  (** No typed tree, or one that is not a typed tree. *)
  | Stale  (** A typed tree of other source. *)
  | Partial  (** The tree the compiler saved when the source did not compile. *)

(** The type for one answer of the reader. *)
type answer =
  | Facts of unit_facts  (** The facts of the unit asked for. *)
  | Unusable of unusable  (** The unit's typed tree cannot answer. *)
  | Signature of Module_type.signature
      (** The signature a compiled unit exports, as its [.cmti] records it, or
          its [.cmt] for a unit with no interface. *)
  | Parsed of parse  (** The parse of the source asked for. *)
  | Imports of string list
      (** The object names a unit imported, as the compiler recorded them. *)
  | Catalogue of catalogue  (** The sources a unit compiles as modules. *)
  | Located of string list
      (** The files the locations of a source's tokens are in, as its line
          directives name them, in the order first met. *)
  | Failed of string  (** The reader failed, saying why. *)
