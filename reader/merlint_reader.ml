(* merlint's reader: reads the typed trees one compiler wrote and answers with
   their facts. Compiled by that compiler against its compiler-libs, it reads
   that compiler's [.cmt] and [.cmti] files, and writes {!Fact}
   answers, which every merlint reads. What the compilers spell differently is
   in [Shim]. *)

module F = Fact
open Typedtree

(* Stamps are the reader's own, one per binding the unit names: the compiler's
   are not exported, and two bindings of one name are told apart by
   [Ident.same], which the table's keys use. *)
module Stamps = Ident.Tbl

(* [base] is the offset in the compiled file of the first byte of the source
   the answer is about: a catalogue compiles its sources at an offset of their
   own, and every other unit at none. *)
type state = {
  stamps : int Stamps.t;
  types : (int, F.Type.t) Hashtbl.t;
  base : int;
}

let state ?(base = 0) () =
  { stamps = Stamps.create 256; types = Hashtbl.create 1024; base }

let current = ref (state ())

(* {1 Locations and names} *)

let position (p : Lexing.position) : F.position =
  {
    line = p.pos_lnum;
    col = p.pos_cnum - p.pos_bol;
    offset = p.pos_cnum - !current.base;
  }

let loc (l : Location.t) : F.loc =
  {
    start = position l.loc_start;
    stop = position l.loc_end;
    ghost = l.loc_ghost;
  }

let located f (x : _ Location.loc) : _ F.located =
  { txt = f x.txt; loc = loc x.loc }

let string_loc x = located Fun.id x
let longident x = located Shim.longident x

let ident id : F.Ident.t =
  let scope : F.Ident.scope =
    if Ident.persistent id then Persistent
    else if Ident.is_predef id then Predef
    else Local
  in
  let stamp =
    match scope with
    | Persistent | Predef -> 0
    | Local -> (
        let stamps = !current.stamps in
        match Stamps.find_opt stamps id with
        | Some n -> n
        | None ->
            let n = Stamps.length stamps + 1 in
            Stamps.add stamps id n;
            n)
  in
  { name = Ident.name id; stamp; scope }

let rec path : Path.t -> F.Path.t = function
  | Pident id -> Ident (ident id)
  | Pdot (p, s) -> Dot (path p, s)
  | Papply (a, b) -> Apply (path a, path b)
  | Pextra_ty (p, Pcstr_ty s) -> Derived (path p, Some s)
  | Pextra_ty (p, Pext_ty) -> Derived (path p, None)

let arg_label : Asttypes.arg_label -> F.arg_label = function
  | Nolabel -> Nolabel
  | Labelled s -> Labelled s
  | Optional s -> Optional s

(* {1 Types} *)

let rec type_expr (t : Types.type_expr) =
  let id = Types.get_id t in
  let types = !current.types in
  match Hashtbl.find_opt types id with
  | Some node -> node
  | None ->
      let node = F.Type.v id (Other []) in
      Hashtbl.add types id node;
      F.Type.set node (type_desc t);
      node

and type_desc t : F.Type.desc =
  match Types.get_desc t with
  | Tvar name -> Var name
  | Tunivar name -> Univar name
  | Tarrow (l, a, b, _) -> Arrow (arg_label l, type_expr a, type_expr b)
  | Tconstr (p, args, _) -> Constr (path p, List.map type_expr args)
  | Tobject (fields, _) -> Object (type_expr fields)
  | Tfield (name, _, t, rest) -> Field (name, type_expr t, type_expr rest)
  | Tnil -> Nil
  | Tlink t | Tsubst (t, _) -> type_desc t
  | Tvariant row ->
      Variant
        {
          tags =
            List.map (fun (tag, f) -> (tag, row_tag f)) (Types.row_fields row);
          more = type_expr (Types.row_more row);
          closed = Types.row_closed row;
          name =
            Option.map
              (fun (p, args) -> (path p, List.map type_expr args))
              (Types.row_name row);
        }
  | Tpoly (t, vars) -> Poly (type_expr t, List.map type_expr vars)
  | desc -> (
      match Shim.type_desc conv desc with Some d -> d | None -> Other [])

and row_tag f : F.Type.tag =
  match Types.row_field_repr f with
  | Rpresent t -> Present (Option.map type_expr t)
  | Reither (constant, ts, _) -> Either (constant, List.map type_expr ts)
  | Rabsent -> Absent

and value_description (vd : Types.value_description) : F.Value.t =
  {
    type_ = type_expr vd.val_type;
    kind =
      (match vd.val_kind with
      | Val_reg -> Plain
      | Val_prim prim ->
          Primitive { name = prim.prim_name; arity = prim.prim_arity }
      | _ -> Other);
  }

and field_declaration (ld : Types.label_declaration) : F.Field.t =
  {
    name = Ident.name ld.ld_id;
    mutable_ = ld.ld_mutable = Mutable;
    type_ = type_expr ld.ld_type;
  }

and constructor_declaration (cd : Types.constructor_declaration) :
    F.Constructor.t =
  {
    name = Ident.name cd.cd_id;
    args =
      (match cd.cd_args with
      | Cstr_tuple ts -> Tuple (List.map type_expr ts)
      | Cstr_record lds -> Record (List.map field_declaration lds));
    result = Option.map type_expr cd.cd_res;
  }

and type_declaration (td : Types.type_declaration) : F.Type_decl.t =
  {
    params = List.map type_expr td.type_params;
    kind =
      (match[@warning "-11"] td.type_kind with
      | Type_abstract _ -> Abstract
      | Type_record (lds, _) -> Record (List.map field_declaration lds)
      | Type_variant (cds, _) -> Variant (List.map constructor_declaration cds)
      | Type_open -> Open
      | _ -> Abstract);
    manifest = Option.map type_expr td.type_manifest;
    private_ = td.type_private = Private;
  }

and module_type : Types.module_type -> F.Module_type.t = function
  | Mty_ident p -> Ident (path p)
  | Mty_signature sg -> Signature (signature sg)
  | Mty_functor (Unit, res) -> Functor (None, module_type res)
  | Mty_functor (Named (_, arg), res) ->
      Functor (Some (module_type arg), module_type res)
  | Mty_alias p -> Alias (path p)

and signature sg = List.map signature_item sg

and signature_item : Types.signature_item -> F.Module_type.item = function
  | Sig_value (id, vd, _) -> Value (ident id, value_description vd)
  | Sig_type (id, td, _, _) -> Type (ident id, type_declaration td)
  | Sig_module (id, _, md, _, _) -> Module (ident id, module_type md.md_type)
  | Sig_modtype (id, mtd, _) ->
      Module_type (ident id, Option.map module_type mtd.mtd_type)
  | Sig_typext _ | Sig_class _ | Sig_class_type _ -> Other

(* {1 Attributes} *)

and attribute (a : Parsetree.attribute) : F.Attribute.t =
  {
    name = string_loc a.attr_name;
    payload = payload a.attr_payload;
    loc = loc a.attr_loc;
  }

and attributes l = List.map attribute l

and payload : Parsetree.payload -> F.Attribute.payload = function
  | PStr [ { pstr_desc = Pstr_eval (e, _); _ } ] -> payload_expression e
  | _ -> Other

and payload_expression (e : Parsetree.expression) : F.Attribute.payload =
  match e.pexp_desc with
  | Pexp_constant { pconst_desc = Pconst_string (s, l, _); _ } ->
      String (s, loc l)
  | Pexp_ident { txt; _ } -> Idents [ Longident.flatten txt ]
  | desc -> (
      match Shim.payload_tuple desc with
      | Some items ->
          let names =
            List.filter_map
              (fun (e : Parsetree.expression) ->
                match e.pexp_desc with
                | Pexp_ident { txt; _ } -> Some (Longident.flatten txt)
                | _ -> None)
              items
          in
          if List.length names = List.length items then Idents names else Other
      | None -> Other)

(* {1 Typed trees} *)

and constant : Asttypes.constant -> F.Constant.t = function
  | Const_int n -> Int (string_of_int n)
  | Const_char c -> Char c
  | Const_string (s, l, delim) -> String (s, loc l, delim)
  | Const_float f -> Float f
  | Const_int32 n -> Int (Int32.to_string n ^ "l")
  | Const_int64 n -> Int (Int64.to_string n ^ "L")
  | Const_nativeint n -> Int (Nativeint.to_string n ^ "n")

and rec_flag : Asttypes.rec_flag -> F.rec_flag = function
  | Nonrecursive -> Nonrecursive
  | Recursive -> Recursive

and partial : Typedtree.partial -> F.partial = function
  | Partial -> Partial
  | Total -> Total

and core_type (ct : core_type) : F.Core_type.t =
  {
    desc = core_type_desc ct.ctyp_desc;
    type_ = type_expr ct.ctyp_type;
    loc = loc ct.ctyp_loc;
    attributes = attributes ct.ctyp_attributes;
  }

and core_type_desc : core_type_desc -> F.Core_type.desc = function
  | Ttyp_constr (p, lid, args) ->
      Constr (path p, longident lid, List.map core_type args)
  | Ttyp_arrow (l, a, b) -> Arrow (arg_label l, core_type a, core_type b)
  | Ttyp_any | Ttyp_var _ -> Other []
  | Ttyp_object (fields, _) ->
      Other
        (List.map
           (fun (f : object_field) ->
             match f.of_desc with OTtag (_, t) | OTinherit t -> core_type t)
           fields)
  | Ttyp_class (_, _, args) -> Other (List.map core_type args)
  | Ttyp_alias (t, _) -> Other [ core_type t ]
  | Ttyp_variant (fields, _, _) ->
      Other
        (List.concat_map
           (fun (f : row_field) ->
             match f.rf_desc with
             | Ttag (_, _, ts) -> List.map core_type ts
             | Tinherit t -> [ core_type t ])
           fields)
  | Ttyp_poly (_, t) -> Other [ core_type t ]
  | Ttyp_package pack ->
      Other
        (List.map (fun (_, t) -> core_type t) (Shim.package_constraints pack))
  | Ttyp_open (_, _, t) -> Other [ core_type t ]
  | desc -> (
      match Shim.core_type_children conv desc with
      | Some ts -> Other ts
      | None -> Other [])

and pattern : type k. k general_pattern -> F.Pattern.t =
 fun p ->
  {
    desc = pattern_desc p.pat_desc;
    loc = loc p.pat_loc;
    type_ = type_expr p.pat_type;
    attributes = attributes p.pat_attributes;
    constraints =
      List.filter_map
        (fun (extra, _, _) ->
          match extra with Tpat_constraint t -> Some (core_type t) | _ -> None)
        p.pat_extra;
  }

and pattern_desc : type k. k pattern_desc -> F.Pattern.desc =
 fun desc ->
  match desc with
  | Tpat_any -> Any
  | Tpat_var (id, name, _) -> Var (ident id, string_loc name)
  | Tpat_constant c -> Constant (constant c)
  | Tpat_construct (lid, cstr, args, _) ->
      Construct
        (longident lid, Shim.constructor_name cstr, List.map pattern args)
  | Tpat_variant (tag, arg, _) -> Variant (tag, Option.map pattern arg)
  | Tpat_record (fields, closed) ->
      Record
        ( List.map
            (fun (lid, label, p) ->
              (longident lid, Shim.label_name label, pattern p))
            fields,
          closed = Closed )
  | Tpat_lazy p -> Lazy (pattern p)
  | Tpat_or (a, b, _) -> Or (pattern a, pattern b)
  | Tpat_value v -> Value (pattern (v :> pattern))
  | Tpat_exception p -> Exception (pattern p)
  | desc -> (
      match Shim.pattern_desc conv desc with Some d -> d | None -> Other [])

and value_case (c : value case) = case c
and computation_case (c : computation case) = case c

and case : type k. k case -> F.Expression.case =
 fun c ->
  {
    lhs = pattern c.c_lhs;
    guard = Option.map expression c.c_guard;
    rhs = expression c.c_rhs;
  }

and value_binding (vb : value_binding) : F.Value_binding.t =
  {
    pattern = pattern vb.vb_pat;
    expression = expression vb.vb_expr;
    attributes = attributes vb.vb_attributes;
    loc = loc vb.vb_loc;
  }

and expression (e : expression) : F.Expression.t =
  {
    desc = expression_desc e;
    loc = loc e.exp_loc;
    type_ = type_expr e.exp_type;
    attributes = attributes e.exp_attributes;
    constraints =
      List.concat_map
        (fun (extra, _, _) ->
          match extra with
          | Texp_constraint t -> [ core_type t ]
          | Texp_coerce (t, u) ->
              Option.to_list (Option.map core_type t) @ [ core_type u ]
          | Texp_poly t -> Option.to_list (Option.map core_type t)
          | Texp_newtype _ -> [])
        e.exp_extra;
  }

and expression_desc (e : expression) : F.Expression.desc =
  match e.exp_desc with
  | Texp_ident (p, lid, vd) ->
      Ident (path p, longident lid, value_description vd)
  | Texp_constant c -> Constant (constant c)
  | Texp_let (r, vbs, body) ->
      Let (rec_flag r, List.map value_binding vbs, expression body)
  | Texp_function (params, body) ->
      Function (List.map function_param params, function_body body)
  | Texp_match (e, cases, effects, p) ->
      Match
        ( expression e,
          List.map computation_case cases,
          List.map value_case effects,
          partial p )
  | Texp_try (e, cases, effects) ->
      Try (expression e, List.map value_case cases, List.map value_case effects)
  | Texp_construct (lid, cstr, args) ->
      Construct
        (longident lid, Shim.constructor_name cstr, List.map expression args)
  | Texp_variant (tag, arg) -> Variant (tag, Option.map expression arg)
  | Texp_record { fields; extended_expression; _ } ->
      Record
        {
          fields =
            Array.to_list
              (Array.map
                 (fun (label, def) -> (Shim.label_name label, record_field def))
                 fields);
          extended = Option.map expression extended_expression;
        }
  | Texp_field (e, lid, label) ->
      Field (expression e, longident lid, Shim.label_name label)
  | Texp_setfield (e, lid, label, v) ->
      Setfield (expression e, longident lid, Shim.label_name label, expression v)
  | Texp_ifthenelse (c, a, b) ->
      If (expression c, expression a, Option.map expression b)
  | Texp_sequence (a, b) -> Sequence (expression a, expression b)
  | Texp_while (c, body) -> While (expression c, expression body)
  | Texp_for (id, _, low, high, _, body) ->
      For
        {
          index = ident id;
          low = expression low;
          high = expression high;
          body = expression body;
        }
  | Texp_send (e, meth) ->
      Send
        ( expression e,
          match meth with
          | Tmeth_name s -> s
          | Tmeth_val id | Tmeth_ancestor (id, _) -> Ident.name id )
  | Texp_new (p, _, _) -> New (path p)
  | Texp_instvar (_, p, _) -> Instvar (path p)
  | Texp_setinstvar (_, p, _, e) -> Setinstvar (path p, expression e)
  | Texp_override (_, fields) ->
      Override
        (List.map (fun (_, name, e) -> (string_loc name, expression e)) fields)
  | Texp_assert (e, _) -> Assert (expression e)
  | Texp_lazy e -> Lazy (expression e)
  | Texp_object (cs, _) -> Object (class_structure_expressions cs)
  | Texp_pack me -> Pack (module_expr me)
  | Texp_letop { let_; ands; body; _ } ->
      Letop
        {
          let_ = binding_op let_;
          ands = List.map binding_op ands;
          body = value_case body;
        }
  | Texp_unreachable -> Unreachable
  | Texp_extension_constructor (lid, p) ->
      Extension_constructor (longident lid, path p)
  | _ -> (
      match Shim.expression_desc conv e with
      | Some d -> d
      | None -> failwith "merlint reader: an expression form it does not know")

and record_field : _ -> F.Expression.record_field = function
  | Kept _ -> Kept
  | Overridden (lid, e) -> Overridden (longident lid, expression e)

and binding_op (b : binding_op) : F.Binding_op.t =
  {
    op = path b.bop_op_path;
    name = string_loc b.bop_op_name;
    expression = expression b.bop_exp;
    loc = loc b.bop_loc;
  }

and function_param (fp : function_param) : F.Function_param.t =
  {
    label = arg_label fp.fp_arg_label;
    param = ident fp.fp_param;
    kind =
      (match fp.fp_kind with
      | Tparam_pat p -> Pattern (pattern p)
      | Tparam_optional_default (p, e) -> Default (pattern p, expression e));
    loc = loc fp.fp_loc;
  }

and function_body : function_body -> F.Expression.body = function
  | Tfunction_body e -> Body (expression e)
  | Tfunction_cases { cases; partial = p; loc = l; attributes = a; _ } ->
      Cases
        {
          cases = List.map value_case cases;
          partial = partial p;
          loc = loc l;
          attributes = attributes a;
        }

(* A class body's expressions, in the order the compiler's iterator meets
   them. *)
and class_structure_expressions (cs : class_structure) =
  List.concat_map
    (fun (cf : class_field) ->
      match cf.cf_desc with
      | Tcf_inherit (_, ce, _, _, _) -> class_expr_expressions ce
      | Tcf_val (_, _, _, Tcfk_concrete (_, e), _)
      | Tcf_method (_, _, Tcfk_concrete (_, e))
      | Tcf_initializer e ->
          [ expression e ]
      | Tcf_val (_, _, _, Tcfk_virtual _, _)
      | Tcf_method (_, _, Tcfk_virtual _)
      | Tcf_constraint _ | Tcf_attribute _ ->
          [])
    cs.cstr_fields

and class_expr_expressions (ce : class_expr) =
  match ce.cl_desc with
  | Tcl_ident _ -> []
  | Tcl_structure cs -> class_structure_expressions cs
  | Tcl_fun (_, _, defaults, body, _) ->
      List.map (fun (_, e) -> expression e) defaults
      @ class_expr_expressions body
  | Tcl_apply (f, args) ->
      class_expr_expressions f @ Shim.class_apply_args conv args
  | Tcl_let (_, vbs, defaults, body) ->
      List.map (fun (vb : value_binding) -> expression vb.vb_expr) vbs
      @ List.map (fun (_, e) -> expression e) defaults
      @ class_expr_expressions body
  | Tcl_constraint (ce, _, _, _, _) -> class_expr_expressions ce
  | Tcl_open (_, ce) -> class_expr_expressions ce

and module_expr (me : module_expr) : F.Module_expr.t =
  {
    desc = module_expr_desc me.mod_desc;
    loc = loc me.mod_loc;
    type_ = module_type me.mod_type;
    attributes = attributes me.mod_attributes;
  }

and module_expr_desc : module_expr_desc -> F.Module_expr.desc = function
  | Tmod_ident (p, lid) -> Ident (path p, longident lid)
  | Tmod_structure str -> Structure (structure str)
  | Tmod_functor (param, body) ->
      Functor (functor_parameter param, module_expr body)
  | Tmod_apply (f, arg, _) -> Apply (module_expr f, module_expr arg)
  | Tmod_apply_unit f -> Apply_unit (module_expr f)
  | Tmod_constraint (me, _, Tmodtype_implicit, _) ->
      Constraint (module_expr me, None)
  | Tmod_constraint (me, _, Tmodtype_explicit mty, _) ->
      Constraint (module_expr me, Some (module_type_expr mty))
  | Tmod_unpack (e, _) -> Unpack (expression e)

and functor_parameter : functor_parameter -> F.Functor_parameter.t = function
  | Unit -> Unit
  | Named (id, name, mty) ->
      Named (Option.map ident id, string_loc name, module_type_expr mty)

and module_type_expr (mty : module_type) : F.Module_type_expr.t =
  {
    desc = module_type_expr_desc mty.mty_desc;
    type_ = module_type mty.mty_type;
    loc = loc mty.mty_loc;
    attributes = attributes mty.mty_attributes;
  }

and module_type_expr_desc : module_type_desc -> F.Module_type_expr.desc =
  function
  | Tmty_ident (p, lid) -> Ident (path p, longident lid)
  | Tmty_signature sg -> Signature (signature_tree sg)
  | Tmty_functor (param, res) ->
      Functor (functor_parameter param, module_type_expr res)
  | Tmty_with (mty, constraints) ->
      With
        ( module_type_expr mty,
          List.map (fun (_, _, c) -> with_constraint c) constraints )
  | Tmty_typeof me -> Typeof (module_expr me)
  | Tmty_alias (p, lid) -> Alias (path p, longident lid)

and with_constraint : with_constraint -> F.Module_type_expr.constraint_ =
  function
  | Twith_type d -> Type (type_declaration_tree d)
  | Twith_typesubst d -> Type_subst (type_declaration_tree d)
  | Twith_module (p, l) -> Module (path p, longident l)
  | Twith_modsubst (p, l) -> Module_subst (path p, longident l)
  | Twith_modtype m -> Module_type (module_type_expr m)
  | Twith_modtypesubst m -> Module_type_subst (module_type_expr m)

and structure (str : structure) = List.map structure_item str.str_items

and structure_item (item : structure_item) : F.Structure.item =
  { desc = structure_item_desc item.str_desc; loc = loc item.str_loc }

and structure_item_desc : structure_item_desc -> F.Structure.desc = function
  | Tstr_eval (e, attrs) -> Eval (expression e, attributes attrs)
  | Tstr_value (r, vbs) -> Value (rec_flag r, List.map value_binding vbs)
  | Tstr_primitive vd -> Primitive (value_declaration vd)
  | Tstr_type (r, decls) ->
      Type (rec_flag r, List.map type_declaration_tree decls)
  | Tstr_typext ext -> Typext (type_extension ext)
  | Tstr_exception exn -> Exception (type_exception exn)
  | Tstr_module mb -> Module (module_binding mb)
  | Tstr_recmodule mbs -> Recmodule (List.map module_binding mbs)
  | Tstr_modtype mtd -> Modtype (module_type_declaration mtd)
  | Tstr_open od -> Open (open_declaration od)
  | Tstr_class classes ->
      Class
        (List.map
           (fun ((ci : class_declaration), _) ->
             class_infos ci ~fields:[]
               ~expressions:(class_expr_expressions ci.ci_expr))
           classes)
  | Tstr_class_type classes ->
      Class_type
        (List.map (fun (_, _, ci) -> class_type_declaration ci) classes)
  | Tstr_include incl ->
      Include
        {
          expr = module_expr incl.incl_mod;
          signature = signature incl.incl_type;
          loc = loc incl.incl_loc;
          attributes = attributes incl.incl_attributes;
        }
  | Tstr_attribute a -> Attribute (attribute a)

and class_infos : type a.
    a class_infos ->
    fields:F.Class_field.t list ->
    expressions:F.Expression.t list ->
    F.Class_declaration.t =
 fun ci ~fields ~expressions ->
  {
    name = string_loc ci.ci_id_name;
    fields;
    expressions;
    loc = loc ci.ci_loc;
    attributes = attributes ci.ci_attributes;
  }

and class_type_declaration (ci : class_type class_infos) =
  class_infos ci ~fields:(class_type_fields ci.ci_expr) ~expressions:[]

and class_type_fields (ct : class_type) =
  match ct.cltyp_desc with
  | Tcty_constr _ -> []
  | Tcty_signature cs -> List.map class_type_field cs.csig_fields
  | Tcty_arrow (_, _, ct) | Tcty_open (_, ct) -> class_type_fields ct

and class_type_field (f : class_type_field) : F.Class_field.t =
  {
    desc =
      (match f.ctf_desc with
      | Tctf_val (name, _, _, t) -> Variable (name, core_type t)
      | Tctf_method (name, _, _, t) -> Method (name, core_type t)
      | Tctf_inherit _ | Tctf_constraint _ | Tctf_attribute _ -> Other);
    loc = loc f.ctf_loc;
    attributes = attributes f.ctf_attributes;
  }

and value_declaration (vd : value_description) : F.Value_declaration.t =
  {
    id = ident vd.val_id;
    name = string_loc vd.val_name;
    type_ = core_type vd.val_desc;
    prim = vd.val_prim;
    loc = loc vd.val_loc;
    attributes = attributes vd.val_attributes;
  }

and type_declaration_tree (td : type_declaration) : F.Type_declaration.t =
  {
    id = ident td.typ_id;
    name = string_loc td.typ_name;
    params = List.map (fun (t, _) -> core_type t) td.typ_params;
    decl = type_declaration td.typ_type;
    kind =
      (match[@warning "-11"] td.typ_kind with
      | Ttype_abstract -> Abstract
      | Ttype_variant cds -> Variant (List.map constructor_declaration_tree cds)
      | Ttype_record lds -> Record (List.map label_declaration_tree lds)
      | Ttype_open -> Open
      | kind -> (
          match Shim.type_kind kind with Some k -> k | None -> Abstract));
    private_ = td.typ_private = Private;
    manifest = Option.map core_type td.typ_manifest;
    loc = loc td.typ_loc;
    attributes = attributes td.typ_attributes;
  }

and label_declaration_tree (ld : label_declaration) : F.Label_declaration.t =
  {
    id = ident ld.ld_id;
    name = string_loc ld.ld_name;
    mutable_ = ld.ld_mutable = Mutable;
    type_ = core_type ld.ld_type;
    loc = loc ld.ld_loc;
    attributes = attributes ld.ld_attributes;
  }

and constructor_arguments_tree :
    constructor_arguments -> F.Constructor_declaration.args = function
  | Cstr_tuple ts -> Tuple (List.map core_type ts)
  | Cstr_record lds -> Record (List.map label_declaration_tree lds)

and constructor_declaration_tree (cd : constructor_declaration) :
    F.Constructor_declaration.t =
  {
    id = ident cd.cd_id;
    name = string_loc cd.cd_name;
    args = constructor_arguments_tree cd.cd_args;
    result = Option.map core_type cd.cd_res;
    loc = loc cd.cd_loc;
    attributes = attributes cd.cd_attributes;
  }

and type_extension (ext : type_extension) : F.Type_extension.t =
  {
    path = path ext.tyext_path;
    written = longident ext.tyext_txt;
    constructors = List.map extension_constructor ext.tyext_constructors;
    loc = loc ext.tyext_loc;
    attributes = attributes ext.tyext_attributes;
  }

and extension_constructor (ext : extension_constructor) :
    F.Extension_constructor.t =
  {
    id = ident ext.ext_id;
    name = string_loc ext.ext_name;
    kind =
      (match ext.ext_kind with
      | Text_decl (_, args, res) ->
          Decl (constructor_arguments_tree args, Option.map core_type res)
      | Text_rebind (p, lid) -> Rebind (path p, longident lid));
    loc = loc ext.ext_loc;
    attributes = attributes ext.ext_attributes;
  }

and type_exception (exn : type_exception) : F.Type_exception.t =
  {
    constructor = extension_constructor exn.tyexn_constructor;
    loc = loc exn.tyexn_loc;
    attributes = attributes exn.tyexn_attributes;
  }

and module_binding (mb : module_binding) : F.Module_binding.t =
  {
    id = Option.map ident mb.mb_id;
    name = string_loc mb.mb_name;
    expr = module_expr mb.mb_expr;
    attributes = attributes mb.mb_attributes;
    loc = loc mb.mb_loc;
  }

and module_declaration (md : module_declaration) : F.Module_declaration.t =
  {
    id = Option.map ident md.md_id;
    name = string_loc md.md_name;
    type_ = module_type_expr md.md_type;
    attributes = attributes md.md_attributes;
    loc = loc md.md_loc;
  }

and module_type_declaration (mtd : module_type_declaration) :
    F.Module_type_declaration.t =
  {
    id = ident mtd.mtd_id;
    name = string_loc mtd.mtd_name;
    type_ = Option.map module_type_expr mtd.mtd_type;
    attributes = attributes mtd.mtd_attributes;
    loc = loc mtd.mtd_loc;
  }

and open_declaration (od : open_declaration) : F.Open_declaration.t =
  {
    expr = module_expr od.open_expr;
    override = od.open_override = Override;
    loc = loc od.open_loc;
    attributes = attributes od.open_attributes;
  }

and open_description (od : open_description) : F.Open_description.t =
  let p, lid = od.open_expr in
  {
    path = path p;
    written = longident lid;
    override = od.open_override = Override;
    loc = loc od.open_loc;
    attributes = attributes od.open_attributes;
  }

and signature_tree (sg : signature) = List.map signature_tree_item sg.sig_items

and signature_tree_item (item : signature_item) : F.Signature.item =
  { desc = signature_item_desc item.sig_desc; loc = loc item.sig_loc }

and signature_item_desc : signature_item_desc -> F.Signature.desc = function
  | Tsig_value vd -> Value (value_declaration vd)
  | Tsig_type (r, decls) ->
      Type (rec_flag r, List.map type_declaration_tree decls)
  | Tsig_typesubst decls -> Typesubst (List.map type_declaration_tree decls)
  | Tsig_typext ext -> Typext (type_extension ext)
  | Tsig_exception exn -> Exception (type_exception exn)
  | Tsig_module md -> Module (module_declaration md)
  | Tsig_modsubst ms -> Modsubst (path ms.ms_manifest, string_loc ms.ms_name)
  | Tsig_recmodule mds -> Recmodule (List.map module_declaration mds)
  | Tsig_modtype mtd -> Modtype (module_type_declaration mtd)
  | Tsig_modtypesubst mtd -> Modtypesubst (module_type_declaration mtd)
  | Tsig_open od -> Open (open_description od)
  | Tsig_include incl ->
      Include
        {
          type_ = module_type_expr incl.incl_mod;
          signature = signature incl.incl_type;
          loc = loc incl.incl_loc;
          attributes = attributes incl.incl_attributes;
        }
  | Tsig_class classes -> Class (List.map class_type_declaration classes)
  | Tsig_class_type classes ->
      Class_type (List.map class_type_declaration classes)
  | Tsig_attribute a -> Attribute (attribute a)

and conv =
  {
    Merlint_reader_conv.loc;
    string_loc;
    longident;
    path;
    ident;
    arg_label;
    type_expr;
    attributes;
    expression;
    pattern = (fun p -> pattern p);
    core_type;
    module_expr;
    structure_item;
    open_declaration;
    extension_constructor;
    value_case;
    computation_case;
    module_type;
  }

(* {1 Units} *)

(* A path as it is, made absolute against [root] and with its [.] and [..]
   segments resolved, for comparing the source a unit records with the one
   asked about. *)
let normalize ~root p =
  let p = if Filename.is_relative p then Filename.concat root p else p in
  let segs = String.split_on_char '/' p in
  let rec go acc = function
    | [] -> List.rev acc
    | ("" | ".") :: rest -> go acc rest
    | ".." :: rest -> go (match acc with [] -> [] | _ :: acc -> acc) rest
    | seg :: rest -> go (seg :: acc) rest
  in
  "/" ^ String.concat "/" (go [] segs)

(* The compiler records a path relative to Dune's workspace, which may be an
   ancestor of the project root: each ancestor is tried as the anchor. *)
let names ~root ~source recorded =
  if not (Filename.is_relative recorded) then
    normalize ~root recorded = normalize ~root source
  else
    let source = normalize ~root source in
    let rec from anchor =
      normalize ~root:anchor recorded = source
      ||
      let parent = Filename.dirname anchor in
      parent <> anchor && from parent
    in
    from (normalize ~root:(Sys.getcwd ()) root)

let names_source ~root ~source (cmt : Cmt_format.cmt_infos) =
  match cmt.cmt_sourcefile with
  | None -> true
  | Some recorded -> names ~root ~source recorded

(* The digest the compiler stamps on a unit is the evidence that it describes
   [bytes]; a unit of other content is stale whatever its timestamp says.
   Which hash the compiler stamps is its own: the shim's. *)
let matches_digest bytes (cmt : Cmt_format.cmt_infos) =
  match cmt.cmt_source_digest with
  | None -> false
  | Some digest -> String.equal digest (Shim.source_digest bytes)

(* The directive a copy Dune made with [copy#] starts with, naming the file it
   copied, as the line the compiler read before the copied bytes. *)
let leading_directive file =
  match In_channel.with_open_bin file In_channel.input_line with
  | Some line when String.starts_with ~prefix:"# 1 " line -> Some (line ^ "\n")
  | Some _ | None -> None
  | exception Sys_error _ -> None

(* [Some base] when the unit was compiled from [contents], the bytes merlint
   reads for [source], at offset [base] of what the compiler read: [contents]
   itself, or [contents] behind the directive of a copy of it. *)
let compiled_from ~source ~contents cmt =
  if matches_digest contents cmt then Some 0
  else
    match leading_directive source with
    | Some line when matches_digest (line ^ contents) cmt ->
        Some (String.length line)
    | Some _ | None -> None

let facts ~root ~artefact ~source ~contents : F.answer =
  match Cmt_format.read_cmt artefact with
  | exception _ -> Unusable Absent
  | cmt -> (
      match
        if names_source ~root ~source cmt then
          compiled_from ~source ~contents cmt
        else None
      with
      | None -> Unusable Stale
      | Some base -> (
          current := state ~base ();
          let unit tree : F.answer =
            Facts
              {
                source = Option.value cmt.cmt_sourcefile ~default:source;
                imports = List.map fst cmt.cmt_imports;
                tree;
              }
          in
          match cmt.cmt_annots with
          | Implementation str -> unit (Implementation (structure str))
          | Interface sg -> unit (Interface (signature_tree sg))
          | Partial_implementation _ | Partial_interface _ -> Unusable Partial
          | Packed _ -> Unusable Absent))

(* {1 Imports} *)

let complete (cmt : Cmt_format.cmt_infos) =
  match cmt.cmt_annots with
  | Partial_implementation _ | Partial_interface _ -> false
  | Implementation _ | Interface _ | Packed _ -> true

let imports_of (cmt : Cmt_format.cmt_infos) : F.answer =
  Imports (List.map fst cmt.cmt_imports)

(* The imports of [artefact] when it is the unit of [source] compiled from
   [contents], the bytes merlint reads for it, to the end: its import list is
   then the complete record of what the source reads. *)
let imports ~root ~artefact ~source ~contents : F.answer =
  match Cmt_format.read_cmt artefact with
  | exception _ -> Unusable Absent
  | cmt ->
      if
        not
          (names_source ~root ~source cmt
          && Option.is_some (compiled_from ~source ~contents cmt))
      then Unusable Stale
      else if not (complete cmt) then Unusable Partial
      else imports_of cmt

(* The imports of [artefact], a unit of an object directory of the build
   context [context], when it describes the source it records as that source
   is now: in the source tree when the tree has it, and in [context]
   otherwise, as a copy or a rule's target is. *)
let unit_imports ~root ~context ~artefact : F.answer =
  match Cmt_format.read_cmt artefact with
  | exception _ -> Unusable Absent
  | cmt -> (
      match cmt.cmt_sourcefile with
      | None -> Unusable Absent
      | Some recorded -> (
          let in_tree = normalize ~root recorded in
          let file =
            if Sys.file_exists in_tree then in_tree
            else normalize ~root:context recorded
          in
          match In_channel.with_open_bin file In_channel.input_all with
          | exception Sys_error _ -> Unusable Stale
          | bytes ->
              if not (matches_digest bytes cmt) then Unusable Stale
              else if not (complete cmt) then Unusable Partial
              else imports_of cmt))

(* {1 Line directives} *)

(* The files the tokens of [contents], the bytes of [source], are located in:
   [source] until a line directive names another. A directive's spelling in a
   string or a comment is no directive, which only the lexer tells apart. *)
let located ~source ~contents : F.answer =
  let lexbuf = Lexing.from_string contents in
  Lexing.set_filename lexbuf source;
  Lexer.init ();
  let rec tokens seen =
    match Lexer.token lexbuf with
    | Parser.EOF -> List.rev seen
    | _ ->
        let named = lexbuf.lex_start_p.pos_fname in
        tokens (if List.mem named seen then seen else named :: seen)
  in
  Located (tokens [ source ])

(* {1 Catalogues} *)

(* A catalogue compiles several sources into one unit, each the body of a
   nested module behind a [# 1 "path"] directive naming it, relative to the
   directory of the catalogue's own source. The first directive naming
   [source] is the one that opened its module: anything naming it later is
   code the generator emitted after it. [Some (path, base)] is the directive's
   path and the offset of the first byte after its line. *)
let directive ~root ~recorded ~source text =
  let dir = Filename.dirname recorded in
  let rec from start =
    if start >= String.length text then None
    else
      let stop =
        Option.value
          (String.index_from_opt text start '\n')
          ~default:(String.length text)
      in
      let line = String.sub text start (stop - start) in
      match Scanf.sscanf_opt line "# 1 %S%!" Fun.id with
      | Some path
        when names ~root ~source
               (if Filename.is_relative path then Filename.concat dir path
                else path) ->
          Some (path, stop + 1)
      | Some _ | None -> from (stop + 1)
  in
  from 0

let rec module_structure (me : module_expr) =
  match me.mod_desc with
  | Tmod_structure str -> Some str
  | Tmod_constraint (inner, _, _, _) -> module_structure inner
  | _ -> None

let nested_module name (str : structure) =
  List.find_map
    (fun item ->
      match item.str_desc with
      | Tstr_module { mb_name = { txt = Some n; _ }; mb_expr; _ }
        when String.equal n name ->
          module_structure mb_expr
      | _ -> None)
    str.str_items

let read_file file = In_channel.with_open_bin file In_channel.input_all

(* The facts of [source], whose bytes merlint reads as [contents], compiled as
   the module [name] of the catalogue [artefact] compiled from [catalogue]:
   when [artefact] describes [catalogue] as it is now, and [catalogue] embeds
   [contents]. Their locations are [source]'s own: its lines count from its
   directive, and its offsets from the byte after it. *)
let nested ~root ~artefact ~catalogue ~source ~name ~contents : F.answer =
  match Cmt_format.read_cmt artefact with
  | exception _ -> Unusable Absent
  | cmt -> (
      match (cmt.cmt_annots, cmt.cmt_sourcefile) with
      | (Partial_implementation _ | Partial_interface _), _ -> Unusable Partial
      | Implementation str, Some recorded -> (
          let text = read_file catalogue in
          if not (matches_digest text cmt) then Unusable Stale
          else
            match
              (directive ~root ~recorded ~source text, nested_module name str)
            with
            | None, _ | _, None -> Unusable Absent
            | Some (path, base), Some str ->
                let length = String.length contents in
                if
                  base + length <= String.length text
                  && String.equal (String.sub text base length) contents
                then begin
                  current := state ~base ();
                  Facts
                    {
                      source = path;
                      imports = List.map fst cmt.cmt_imports;
                      tree = Implementation (structure str);
                    }
                end
                else Unusable Stale)
      | (Implementation _ | Interface _ | Packed _), _ -> Unusable Absent)

(* The file the first item of a structure or a signature is located in, which
   a line directive in front of it names: strictly the first, as a module
   whose first item is located nowhere has no provenance to read. The
   binding's own location is not it: a generator writes no directive after a
   module's [end], so the binding of the module after it carries the previous
   module's file. *)
let located_in (loc : Location.t) =
  match loc.loc_start.pos_fname with "" | "_none_" -> None | file -> Some file

let first_structure_file (str : structure) =
  match str.str_items with
  | item :: _ -> located_in item.str_loc
  | [] -> None

let first_signature_file (mty : module_type) =
  match mty.mty_desc with
  | Tmty_signature { sig_items = item :: _; _ } -> located_in item.sig_loc
  | _ -> None

let rec module_files (me : module_expr) =
  match me.mod_desc with
  | Tmod_structure str -> (first_structure_file str, None)
  | Tmod_constraint (inner, _, Tmodtype_explicit mty, _) ->
      (fst (module_files inner), first_signature_file mty)
  | Tmod_constraint (inner, _, Tmodtype_implicit, _) -> module_files inner
  | _ -> (None, None)

let nested_files (item : structure_item) =
  match item.str_desc with
  | Tstr_module { mb_name = { txt = Some name; _ }; mb_expr; _ } ->
      let impl, intf = module_files mb_expr in
      List.filter_map
        (Option.map (fun source -> { F.Nested.source; name }))
        [ impl; intf ]
  | _ -> []

(* The sources the unit [artefact] compiles as its modules. *)
let catalogue ~artefact : F.answer =
  match Cmt_format.read_cmt artefact with
  | exception _ -> Unusable Absent
  | cmt ->
      let nested =
        match cmt.cmt_annots with
        | Implementation str -> List.concat_map nested_files str.str_items
        | Partial_implementation _ | Partial_interface _ | Interface _
        | Packed _ ->
            []
      in
      Catalogue { compiled_from = cmt.cmt_sourcefile; nested }

(* The signature the unit of [artefact] exports, for a unit that names a type
   or a value of it. *)
let signature_of ~artefact : F.answer =
  match Cmt_format.read_cmt artefact with
  | exception _ -> Unusable Absent
  | cmt -> (
      current := state ();
      match cmt.cmt_annots with
      | Interface sg -> Signature (signature sg.sig_type)
      | Implementation str -> Signature (signature str.str_type)
      | Partial_implementation _ | Partial_interface _ -> Unusable Partial
      | Packed _ -> Unusable Absent)

(* {1 The parse of a source} *)

(* What a source declares and the doc comments attached to it, from the
   compiler's own parser: [Lexer] and [Docstrings] are reset before each
   parse, and a source that does not parse declares nothing. *)
module Parse_source = struct
  module D = F.Declaration

  let declaration ~name ~kind ?(children = []) ?(deriving = [])
      ?(deprecated = false) ?(arg_labels = []) ?(mutable_field = false) l : D.t
      =
    {
      name;
      kind;
      loc = loc l;
      deprecated;
      deriving;
      arg_labels;
      mutable_field;
      children;
    }

  let has_deprecated attrs =
    List.exists
      (fun (attr : Parsetree.attribute) ->
        attr.attr_name.txt = "deprecated"
        || attr.attr_name.txt = "ocaml.deprecated")
      attrs

  let rec deriving_names_expr (expr : Parsetree.expression) =
    match expr.pexp_desc with
    | Pexp_ident { txt = Longident.Lident name; _ } -> [ name ]
    | desc -> (
        match Shim.payload_tuple desc with
        | Some items -> List.concat_map deriving_names_expr items
        | None -> [])

  let deriving_names attrs =
    List.concat_map
      (fun (attr : Parsetree.attribute) ->
        match (attr.attr_name.txt, attr.attr_payload) with
        | "deriving", PStr [ { pstr_desc = Pstr_eval (expr, _); _ } ] ->
            deriving_names_expr expr
        | _ -> [])
      attrs

  let arg_label : Asttypes.arg_label -> F.arg_label = function
    | Nolabel -> Nolabel
    | Labelled l -> Labelled l
    | Optional l -> Optional l

  (* The labels of a written arrow, outermost first, looking through an alias
     and an explicit polymorphic annotation. *)
  let rec arg_labels_of (typ : Parsetree.core_type) =
    match typ.ptyp_desc with
    | Ptyp_arrow (label, _, rest) -> arg_label label :: arg_labels_of rest
    | Ptyp_alias (typ, _) | Ptyp_poly (_, typ) -> arg_labels_of typ
    | _ -> []

  let arg_labels_of_opt = function None -> [] | Some t -> arg_labels_of t

  (* The variables a binding's pattern names, each at the binding's range. A
     constraint, an [M.(...)] opening and an [exception] pattern are looked
     through, as the typechecker erases them. *)
  let rec pattern_declarations l (pat : Parsetree.pattern) =
    match pat.ppat_desc with
    | Ppat_var name -> [ declaration ~name:name.txt ~kind:Value l ]
    | Ppat_alias (p, name) ->
        declaration ~name:name.txt ~kind:Value l :: pattern_declarations l p
    | Ppat_construct (_, Some (_, p)) | Ppat_variant (_, Some p) ->
        pattern_declarations l p
    | Ppat_record (fields, _) ->
        List.concat_map (fun (_, p) -> pattern_declarations l p) fields
    | Ppat_array pats -> List.concat_map (pattern_declarations l) pats
    | Ppat_or (a, b) -> pattern_declarations l a @ pattern_declarations l b
    | Ppat_lazy p | Ppat_constraint (p, _) | Ppat_open (_, p) | Ppat_exception p
      ->
        pattern_declarations l p
    | desc -> (
        match Shim.pattern_tuple desc with
        | Some items -> List.concat_map (pattern_declarations l) items
        | None -> [])

  let field (ld : Parsetree.label_declaration) =
    declaration ~name:ld.pld_name.txt ~kind:Field
      ~arg_labels:(arg_labels_of ld.pld_type)
      ~deprecated:(has_deprecated ld.pld_attributes)
      ~mutable_field:
        (match ld.pld_mutable with Mutable -> true | Immutable -> false)
      ld.pld_loc

  (* A constructor with an inline record owns its fields. *)
  let constructor (cd : Parsetree.constructor_declaration) =
    declaration ~name:cd.pcd_name.txt ~kind:Constructor
      ~deprecated:(has_deprecated cd.pcd_attributes)
      ~children:
        (match cd.pcd_args with
        | Pcstr_record labels -> List.map field labels
        | Pcstr_tuple _ -> [])
      cd.pcd_loc

  let type_ (decl : Parsetree.type_declaration) =
    declaration ~name:decl.ptype_name.txt ~kind:Type
      ~arg_labels:(arg_labels_of_opt decl.ptype_manifest)
      ~deriving:(deriving_names decl.ptype_attributes)
      ~children:
        (match decl.ptype_kind with
        | Ptype_record labels -> List.map field labels
        | Ptype_variant constructors -> List.map constructor constructors
        | Ptype_abstract | Ptype_open -> [])
      ~deprecated:(has_deprecated decl.ptype_attributes)
      decl.ptype_loc

  let extension ~kind (ext : Parsetree.extension_constructor) =
    declaration ~name:ext.pext_name.txt ~kind
      ~deprecated:(has_deprecated ext.pext_attributes)
      ext.pext_loc

  let class_type_field (field : Parsetree.class_type_field) =
    match field.pctf_desc with
    | Pctf_val (name, _, _, typ) ->
        Some
          (declaration ~name:name.txt ~kind:Instance_variable
             ~arg_labels:(arg_labels_of typ)
             ~deprecated:(has_deprecated field.pctf_attributes)
             field.pctf_loc)
    | Pctf_method (name, _, _, typ) ->
        Some
          (declaration ~name:name.txt ~kind:Method
             ~arg_labels:(arg_labels_of typ)
             ~deprecated:(has_deprecated field.pctf_attributes)
             field.pctf_loc)
    | Pctf_inherit _ | Pctf_constraint _ | Pctf_attribute _ | Pctf_extension _
      ->
        None

  let rec class_type_children (typ : Parsetree.class_type) =
    match typ.pcty_desc with
    | Pcty_signature s -> List.filter_map class_type_field s.pcsig_fields
    | Pcty_arrow (_, _, typ) | Pcty_open (_, typ) -> class_type_children typ
    | Pcty_constr _ | Pcty_extension _ -> []

  let value (vd : Parsetree.value_description) =
    declaration ~name:vd.pval_name.txt ~kind:Value
      ~arg_labels:(arg_labels_of vd.pval_type)
      ~deprecated:(has_deprecated vd.pval_attributes)
      vd.pval_loc

  let class_ ~kind (decl : _ Parsetree.class_infos) ~children =
    declaration ~name:decl.pci_name.txt ~kind ~children
      ~deprecated:(has_deprecated decl.pci_attributes)
      decl.pci_loc

  let rec structure (items : Parsetree.structure) =
    List.concat_map structure_item items

  (* A functor's body and a constrained module's structure are walked, so
     the declarations of [module Make (B : S) = struct ... end] are seen. *)
  and module_expr (me : Parsetree.module_expr) =
    match me.pmod_desc with
    | Pmod_structure s -> structure s
    | Pmod_functor (_, body) -> module_expr body
    | Pmod_constraint (me, _) -> module_expr me
    | _ -> []

  and module_binding (mb : Parsetree.module_binding) =
    Option.map
      (fun name ->
        declaration ~name ~kind:Module ~children:(module_expr mb.pmb_expr)
          ~deprecated:(has_deprecated mb.pmb_attributes)
          mb.pmb_loc)
      mb.pmb_name.txt

  and module_type_children (mty : Parsetree.module_type) =
    match mty.pmty_desc with Pmty_signature s -> signature s | _ -> []

  and module_type (mtd : Parsetree.module_type_declaration) =
    declaration ~name:mtd.pmtd_name.txt ~kind:Module_type
      ~children:
        (match mtd.pmtd_type with
        | Some mty -> module_type_children mty
        | None -> [])
      ~deprecated:(has_deprecated mtd.pmtd_attributes)
      mtd.pmtd_loc

  and module_declaration (md : Parsetree.module_declaration) =
    Option.map
      (fun name ->
        declaration ~name ~kind:Module
          ~children:(module_type_children md.pmd_type)
          ~deprecated:(has_deprecated md.pmd_attributes)
          md.pmd_loc)
      md.pmd_name.txt

  and structure_item (item : Parsetree.structure_item) =
    match item.pstr_desc with
    | Pstr_value (_, bindings) ->
        List.concat_map
          (fun (vb : Parsetree.value_binding) ->
            pattern_declarations vb.pvb_loc vb.pvb_pat)
          bindings
    | Pstr_primitive vd -> [ value vd ]
    | Pstr_type (_, decls) -> List.map type_ decls
    | Pstr_module mb -> Option.to_list (module_binding mb)
    | Pstr_recmodule mbs -> List.filter_map module_binding mbs
    | Pstr_modtype mtd -> [ module_type mtd ]
    | Pstr_exception exn -> [ extension ~kind:Exception exn.ptyexn_constructor ]
    | Pstr_typext te ->
        List.map (extension ~kind:Extension) te.ptyext_constructors
    | Pstr_class classes -> List.map (class_ ~kind:Class ~children:[]) classes
    | Pstr_class_type classes ->
        List.map
          (fun (cd : Parsetree.class_type_declaration) ->
            class_ ~kind:Class_type cd
              ~children:(class_type_children cd.pci_expr))
          classes
    | Pstr_eval _ | Pstr_open _ | Pstr_include _ | Pstr_attribute _
    | Pstr_extension _ ->
        []

  and signature (items : Parsetree.signature) =
    List.concat_map signature_item items

  and signature_item (item : Parsetree.signature_item) =
    match item.psig_desc with
    | Psig_value vd -> [ value vd ]
    | Psig_type (_, decls) | Psig_typesubst decls -> List.map type_ decls
    | Psig_module md -> Option.to_list (module_declaration md)
    | Psig_recmodule mds -> List.filter_map module_declaration mds
    | Psig_modtype mtd -> [ module_type mtd ]
    | Psig_exception exn -> [ extension ~kind:Exception exn.ptyexn_constructor ]
    | Psig_typext te ->
        List.map (extension ~kind:Extension) te.ptyext_constructors
    | Psig_class classes ->
        List.map
          (fun (cd : Parsetree.class_description) ->
            class_ ~kind:Class cd ~children:(class_type_children cd.pci_expr))
          classes
    | Psig_class_type classes ->
        List.map
          (fun (cd : Parsetree.class_type_declaration) ->
            class_ ~kind:Class_type cd
              ~children:(class_type_children cd.pci_expr))
          classes
    | Psig_open _ | Psig_include _ | Psig_attribute _ | Psig_extension _
    | Psig_modsubst _ | Psig_modtypesubst _ ->
        []

  (* {2 Doc comments} *)

  let doc_text (payload : Parsetree.payload) =
    match payload with
    | PStr
        [
          {
            pstr_desc =
              Pstr_eval
                ( {
                    pexp_desc =
                      Pexp_constant
                        { pconst_desc = Pconst_string (doc, _, _); _ };
                    _;
                  },
                  _ );
            _;
          };
        ] ->
        Some doc
    | _ -> None

  (* [ocaml.text] is a floating comment, a section header between
     declarations: only [ocaml.doc] documents one. The payload is the bytes
     between the comment's [(**] and its [*)], so its text starts three bytes
     past the comment, plus the blanks trimmed off it. *)
  let doc ~(declaration : Location.t) attrs =
    List.find_map
      (fun (attr : Parsetree.attribute) ->
        if attr.attr_name.txt <> "ocaml.doc" then None
        else
          let body = Option.value ~default:"" (doc_text attr.attr_payload) in
          let text = String.trim body in
          let rec leading i =
            if
              i < String.length body
              && String.length body - i >= String.length text
              && String.sub body i (String.length text) = text
            then i
            else if i < String.length body then leading (i + 1)
            else 0
          in
          Some
            ({
               text;
               loc = loc attr.attr_loc;
               offset = attr.attr_loc.loc_start.pos_cnum + 3 + leading 0;
               declaration =
                 (declaration.loc_start.pos_cnum, declaration.loc_end.pos_cnum);
             }
              : F.Doc.t))
      attrs

  (* Every declaration that can carry a doc comment; the default iterator
     walks the nesting. *)
  let docs walk =
    let found = ref [] in
    let note l attrs =
      Option.iter (fun d -> found := d :: !found) (doc ~declaration:l attrs)
    in
    let open Ast_iterator in
    let it =
      {
        default_iterator with
        value_description =
          (fun this vd ->
            note vd.pval_loc vd.pval_attributes;
            default_iterator.value_description this vd);
        type_declaration =
          (fun this td ->
            note td.ptype_loc td.ptype_attributes;
            default_iterator.type_declaration this td);
        constructor_declaration =
          (fun this cd ->
            note cd.pcd_loc cd.pcd_attributes;
            default_iterator.constructor_declaration this cd);
        label_declaration =
          (fun this ld ->
            note ld.pld_loc ld.pld_attributes;
            default_iterator.label_declaration this ld);
        module_declaration =
          (fun this md ->
            note md.pmd_loc md.pmd_attributes;
            default_iterator.module_declaration this md);
        module_type_declaration =
          (fun this mtd ->
            note mtd.pmtd_loc mtd.pmtd_attributes;
            default_iterator.module_type_declaration this mtd);
        extension_constructor =
          (fun this ec ->
            note ec.pext_loc ec.pext_attributes;
            default_iterator.extension_constructor this ec);
        value_binding =
          (fun this vb ->
            note vb.pvb_loc vb.pvb_attributes;
            default_iterator.value_binding this vb);
        module_binding =
          (fun this mb ->
            note mb.pmb_loc mb.pmb_attributes;
            default_iterator.module_binding this mb);
      }
    in
    walk it;
    List.sort
      (fun (a : F.Doc.t) (b : F.Doc.t) ->
        compare a.loc.start.offset b.loc.start.offset)
      !found

  let v ~source ~contents : F.answer =
    current := state ();
    let lexbuf = Lexing.from_string contents in
    Location.init lexbuf source;
    Lexer.init ();
    Docstrings.init ();
    let empty : F.parse = { declarations = []; docs = [] } in
    F.Parsed
      (try
         if Filename.check_suffix source ".mli" then
           let s = Parse.interface lexbuf in
           {
             declarations = signature s;
             docs = docs (fun it -> it.signature it s);
           }
         else
           let s = Parse.implementation lexbuf in
           {
             declarations = structure s;
             docs = docs (fun it -> it.structure it s);
           }
       with Syntaxerr.Error _ | Lexer.Error _ -> empty)
end

(* {1 The protocol} *)

(* A request is a line of fields separated by tabs: [identify],
   [signature ARTEFACT], [catalogue ARTEFACT],
   [unit-imports ROOT CONTEXT ARTEFACT], or [parse SOURCE LENGTH],
   [located SOURCE LENGTH], [unit ROOT ARTEFACT SOURCE LENGTH],
   [imports ROOT ARTEFACT SOURCE LENGTH] and
   [nested ROOT ARTEFACT CATALOGUE SOURCE MODULE LENGTH], each followed by the
   LENGTH bytes merlint reads for SOURCE. The answer to [identify] is the
   reader's key on a line, to any other one {!Fact_codec.encode}d answer. *)
let contents length =
  match int_of_string_opt length with
  | Some n when n >= 0 -> really_input_string stdin n
  | Some _ | None -> invalid_arg ("not a length: " ^ length)

let answer f =
  let answer = try f () with e -> F.Failed (Printexc.to_string e) in
  print_string (Fact_codec.encode answer)

let serve () =
  set_binary_mode_in stdin true;
  set_binary_mode_out stdout true;
  let rec loop () =
    match In_channel.input_line stdin with
    | None -> ()
    | Some line ->
        (match String.split_on_char '\t' line with
        | [ "identify" ] -> print_endline Merlint_reader_identity.key
        | [ "unit"; root; artefact; source; length ] ->
            let contents = contents length in
            answer (fun () -> facts ~root ~artefact ~source ~contents)
        | [ "nested"; root; artefact; catalogue; source; name; length ] ->
            let contents = contents length in
            answer (fun () ->
                nested ~root ~artefact ~catalogue ~source ~name ~contents)
        | [ "signature"; artefact ] -> answer (fun () -> signature_of ~artefact)
        | [ "imports"; root; artefact; source; length ] ->
            let contents = contents length in
            answer (fun () -> imports ~root ~artefact ~source ~contents)
        | [ "unit-imports"; root; context; artefact ] ->
            answer (fun () -> unit_imports ~root ~context ~artefact)
        | [ "catalogue"; artefact ] -> answer (fun () -> catalogue ~artefact)
        | [ "located"; source; length ] ->
            let contents = contents length in
            answer (fun () -> located ~source ~contents)
        | [ "parse"; source; length ] ->
            let contents = contents length in
            answer (fun () -> Parse_source.v ~source ~contents)
        | _ -> answer (fun () -> F.Failed ("unknown request: " ^ line)));
        flush stdout;
        loop ()
  in
  loop ()

let () =
  match Sys.argv with
  | [| _; "identify" |] -> print_endline Merlint_reader_identity.key
  | [| _ |] -> serve ()
  | _ ->
      prerr_endline "usage: merlint-reader [identify]";
      exit 2
