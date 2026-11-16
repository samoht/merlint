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

let attributes w = List.iter (w.attribute w)
let opt f = Option.iter f

let label_declaration w (ld : Label_declaration.t) =
  attributes w ld.attributes;
  w.typ w ld.type_

let constructor_arguments w : Constructor_declaration.args -> unit = function
  | Tuple ts -> List.iter (w.typ w) ts
  | Record lds -> List.iter (label_declaration w) lds

let type_declaration w (td : Type_declaration.t) =
  attributes w td.attributes;
  List.iter (w.typ w) td.params;
  (match td.kind with
  | Abstract | Open -> ()
  | Variant cds ->
      List.iter
        (fun (cd : Constructor_declaration.t) ->
          attributes w cd.attributes;
          constructor_arguments w cd.args;
          opt (w.typ w) cd.result)
        cds
  | Record lds -> List.iter (label_declaration w) lds);
  opt (w.typ w) td.manifest

let extension_constructor w (ext : Extension_constructor.t) =
  attributes w ext.attributes;
  match ext.kind with
  | Decl (args, res) ->
      constructor_arguments w args;
      opt (w.typ w) res
  | Rebind _ -> ()

let type_extension w (ext : Type_extension.t) =
  attributes w ext.attributes;
  List.iter (extension_constructor w) ext.constructors

let type_exception w (exn : Type_exception.t) =
  attributes w exn.attributes;
  extension_constructor w exn.constructor

let value_declaration w (vd : Value_declaration.t) =
  attributes w vd.attributes;
  w.typ w vd.type_

let class_declaration w (ci : Class_declaration.t) =
  attributes w ci.attributes;
  List.iter
    (fun (cf : Class_field.t) ->
      attributes w cf.attributes;
      match cf.desc with
      | Variable (_, t) | Method (_, t) -> w.typ w t
      | Other -> ())
    ci.fields;
  List.iter (w.expr w) ci.expressions

let module_binding w (mb : Module_binding.t) =
  attributes w mb.attributes;
  w.module_expr w mb.expr

let module_declaration w (md : Module_declaration.t) =
  attributes w md.attributes;
  w.module_type w md.type_

let module_type_declaration w (mtd : Module_type_declaration.t) =
  attributes w mtd.attributes;
  opt (w.module_type w) mtd.type_

let open_declaration w (od : Open_declaration.t) =
  attributes w od.attributes;
  w.module_expr w od.expr

let functor_parameter w : Functor_parameter.t -> unit = function
  | Unit -> ()
  | Named (_, _, mty) -> w.module_type w mty

let structure_item w (item : Structure.item) =
  match item.desc with
  | Eval (e, attrs) ->
      attributes w attrs;
      w.expr w e
  | Value (_, vbs) -> List.iter (w.value_binding w) vbs
  | Primitive vd -> w.value_declaration w vd
  | Type (_, decls) -> List.iter (w.type_declaration w) decls
  | Typext ext -> w.type_extension w ext
  | Exception exn -> w.type_exception w exn
  | Module mb -> w.module_binding w mb
  | Recmodule mbs -> List.iter (w.module_binding w) mbs
  | Modtype mtd -> module_type_declaration w mtd
  | Open od -> open_declaration w od
  | Class classes | Class_type classes ->
      List.iter (class_declaration w) classes
  | Include incl ->
      attributes w incl.attributes;
      w.module_expr w incl.expr
  | Attribute a -> w.attribute w a

let signature_item w (item : Signature.item) =
  match item.desc with
  | Value vd -> w.value_declaration w vd
  | Type (_, decls) | Typesubst decls -> List.iter (w.type_declaration w) decls
  | Typext ext -> w.type_extension w ext
  | Exception exn -> w.type_exception w exn
  | Module md -> w.module_declaration w md
  | Modsubst _ -> ()
  | Recmodule mds -> List.iter (w.module_declaration w) mds
  | Modtype mtd | Modtypesubst mtd -> module_type_declaration w mtd
  | Open od -> attributes w od.attributes
  | Include incl ->
      attributes w incl.attributes;
      w.module_type w incl.type_
  | Class classes | Class_type classes ->
      List.iter (class_declaration w) classes
  | Attribute a -> w.attribute w a

let value_binding w (vb : Value_binding.t) =
  attributes w vb.attributes;
  w.pat w vb.pattern;
  w.expr w vb.expression

let pat w (p : Pattern.t) =
  attributes w p.attributes;
  List.iter (w.typ w) p.constraints;
  match p.desc with
  | Any | Var _ | Constant _ -> ()
  | Alias (p, _, _) | Lazy p | Value p | Exception p | Variant (_, Some p) ->
      w.pat w p
  | Variant (_, None) -> ()
  | Tuple fields -> List.iter (fun (_, p) -> w.pat w p) fields
  | Construct (_, _, ps) | Array ps | Other ps -> List.iter (w.pat w) ps
  | Record (fields, _) -> List.iter (fun (_, _, p) -> w.pat w p) fields
  | Or (a, b) ->
      w.pat w a;
      w.pat w b

let case w (c : Expression.case) =
  w.pat w c.lhs;
  opt (w.expr w) c.guard;
  w.expr w c.rhs

let binding_op w (b : Binding_op.t) = w.expr w b.expression

let function_param w (fp : Function_param.t) =
  match fp.kind with
  | Pattern p -> w.pat w p
  | Default (p, e) ->
      w.pat w p;
      w.expr w e

let function_body w : Expression.body -> unit = function
  | Body e -> w.expr w e
  | Cases { cases; attributes = attrs; _ } ->
      attributes w attrs;
      List.iter (w.case w) cases

let record_field w : Expression.record_field -> unit = function
  | Kept -> ()
  | Overridden (_, e) -> w.expr w e

let expr w (e : Expression.t) =
  attributes w e.attributes;
  List.iter (w.typ w) e.constraints;
  match e.desc with
  | Ident _ | Constant _ | New _ | Instvar _ | Unreachable
  | Extension_constructor _ ->
      ()
  | Let (_, vbs, body) ->
      List.iter (w.value_binding w) vbs;
      w.expr w body
  | Function (params, body) ->
      List.iter (function_param w) params;
      function_body w body
  | Apply (f, args) ->
      w.expr w f;
      List.iter (fun (_, arg) -> opt (w.expr w) arg) args
  | Match (e, cases, effects, _) | Try (e, cases, effects) ->
      w.expr w e;
      List.iter (w.case w) cases;
      List.iter (w.case w) effects
  | Tuple fields -> List.iter (fun (_, e) -> w.expr w e) fields
  | Construct (_, _, args) | Array args | Object args ->
      List.iter (w.expr w) args
  | Variant (_, arg) -> opt (w.expr w) arg
  | Record { fields; extended } ->
      opt (w.expr w) extended;
      List.iter (fun (_, def) -> record_field w def) fields
  | Field (e, _, _)
  | Atomic_loc (e, _, _)
  | Send (e, _)
  | Setinstvar (_, e)
  | Assert e
  | Lazy e ->
      w.expr w e
  | Setfield (a, _, _, b) | Sequence (a, b) | While (a, b) ->
      w.expr w a;
      w.expr w b
  | If (c, a, b) ->
      w.expr w c;
      w.expr w a;
      opt (w.expr w) b
  | For { low; high; body; _ } ->
      w.expr w low;
      w.expr w high;
      w.expr w body
  | Override fields -> List.iter (fun (_, e) -> w.expr w e) fields
  | Local (item, body) ->
      w.structure_item w item;
      w.expr w body
  | Pack me -> w.module_expr w me
  | Letop { let_; ands; body } ->
      binding_op w let_;
      List.iter (binding_op w) ands;
      w.case w body

let module_expr w (me : Module_expr.t) =
  attributes w me.attributes;
  match me.desc with
  | Ident _ -> ()
  | Structure items -> List.iter (w.structure_item w) items
  | Functor (param, body) ->
      functor_parameter w param;
      w.module_expr w body
  | Apply (f, arg) ->
      w.module_expr w f;
      w.module_expr w arg
  | Apply_unit f -> w.module_expr w f
  | Constraint (me, mty) ->
      w.module_expr w me;
      opt (w.module_type w) mty
  | Unpack e -> w.expr w e

let module_type w (mty : Module_type_expr.t) =
  attributes w mty.attributes;
  match mty.desc with
  | Ident _ | Alias _ -> ()
  | Signature items -> List.iter (w.signature_item w) items
  | Functor (param, res) ->
      functor_parameter w param;
      w.module_type w res
  | With (mty, constraints) ->
      w.module_type w mty;
      List.iter
        (function
          | Module_type_expr.Type d | Type_subst d -> w.type_declaration w d
          | Module _ | Module_subst _ -> ()
          | Module_type m | Module_type_subst m -> w.module_type w m)
        constraints
  | Typeof me -> w.module_expr w me

let typ w (ct : Core_type.t) =
  attributes w ct.attributes;
  match ct.desc with
  | Constr (_, _, args) | Other args -> List.iter (w.typ w) args
  | Arrow (_, a, b) ->
      w.typ w a;
      w.typ w b

let default =
  {
    structure_item;
    signature_item;
    value_binding;
    expr;
    pat;
    case;
    module_expr;
    module_type;
    typ;
    attribute = (fun _ _ -> ());
    type_declaration;
    type_extension;
    type_exception;
    value_declaration;
    module_binding;
    module_declaration;
  }

let tree w = function
  | Implementation items -> List.iter (w.structure_item w) items
  | Interface items -> List.iter (w.signature_item w) items
