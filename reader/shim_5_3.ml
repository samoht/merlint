(* The forms OCaml 5.3's typed trees spell their own way. *)

module F = Fact
module C = Merlint_reader_conv
open Typedtree

let label_name (l : Types.label_description) = l.lbl_name
let constructor_name (c : Types.constructor_description) = c.cstr_name

let rec longident : Longident.t -> F.Longident.t = function
  | Lident s -> Name s
  | Ldot (l, s) -> Dot (longident l, s)
  | Lapply (a, b) -> Apply (longident a, longident b)

let package_type (c : C.t) path constraints =
  F.Type.Package
    ( c.path path,
      List.map
        (fun (lid, t) -> (Longident.flatten lid, c.type_expr t))
        constraints )

let type_desc (c : C.t) : Types.type_desc -> F.Type.desc option = function
  | Ttuple items ->
      Some (F.Type.Tuple (List.map (fun t -> (None, c.type_expr t)) items))
  | Tpackage (path, constraints) -> Some (package_type c path constraints)
  | _ -> None

let payload_tuple :
    Parsetree.expression_desc -> Parsetree.expression list option = function
  | Pexp_tuple items -> Some items
  | _ -> None

let pattern_tuple : Parsetree.pattern_desc -> Parsetree.pattern list option =
  function
  | Ppat_tuple items -> Some items
  | _ -> None

let apply_arg (c : C.t) (label, arg) =
  (c.arg_label label, Option.map c.expression arg)

let local (c : C.t) ~loc desc body =
  F.Expression.Local ({ F.Structure.desc; loc }, c.expression body)

let expression_desc (c : C.t) (e : expression) : F.Expression.desc option =
  match e.exp_desc with
  | Texp_apply (fn, args) ->
      Some (F.Expression.Apply (c.expression fn, List.map (apply_arg c) args))
  | Texp_tuple items ->
      Some
        (F.Expression.Tuple (List.map (fun e -> (None, c.expression e)) items))
  | Texp_array items -> Some (F.Expression.Array (List.map c.expression items))
  | Texp_open (od, body) ->
      Some
        (local c ~loc:(c.loc od.open_loc)
           (F.Structure.Open (c.open_declaration od))
           body)
  | Texp_letmodule (id, name, _, me, body) ->
      let mb_loc = c.loc e.exp_loc in
      Some
        (local c ~loc:mb_loc
           (F.Structure.Module
              {
                id = Option.map c.ident id;
                name = { F.txt = name.txt; loc = c.loc name.loc };
                expr = c.module_expr me;
                attributes = [];
                loc = mb_loc;
              })
           body)
  | Texp_letexception (ext, body) ->
      let constructor = c.extension_constructor ext in
      Some
        (local c ~loc:constructor.loc
           (F.Structure.Exception
              { constructor; loc = constructor.loc; attributes = [] })
           body)
  | _ -> None

let pattern_desc : type k. C.t -> k pattern_desc -> F.Pattern.desc option =
 fun c -> function
  | Tpat_alias (p, id, name, _) ->
      Some (F.Pattern.Alias (c.pattern p, c.ident id, c.string_loc name))
  | Tpat_tuple items ->
      Some (F.Pattern.Tuple (List.map (fun p -> (None, c.pattern p)) items))
  | Tpat_array items -> Some (F.Pattern.Array (List.map c.pattern items))
  | _ -> None

let core_type_children (c : C.t) : core_type_desc -> F.Core_type.t list option =
  function
  | Ttyp_tuple items -> Some (List.map c.core_type items)
  | _ -> None

let class_apply_args (c : C.t) args =
  List.filter_map (fun (_, arg) -> Option.map c.expression arg) args

let type_kind (_ : type_kind) : F.Type_declaration.kind option = None
let package_constraints (p : package_type) = p.pack_fields

(* The hash the compiler stamps a unit's source with, of the source's bytes. *)
let source_digest bytes = Digest.string bytes
