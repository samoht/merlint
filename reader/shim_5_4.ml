(* The forms OCaml 5.4's typed trees spell their own way. *)

module F = Fact
module C = Merlint_reader_conv
open Typedtree

let label_name (l : Data_types.label_description) = l.lbl_name
let constructor_name (c : Data_types.constructor_description) = c.cstr_name

let rec longident : Longident.t -> F.Longident.t = function
  | Lident s -> Name s
  | Ldot (l, s) -> Dot (longident l.txt, s.txt)
  | Lapply (a, b) -> Apply (longident a.txt, longident b.txt)

let package_type (c : C.t) (pack : Types.package) =
  F.Type.Package
    ( c.path pack.pack_path,
      List.map (fun (names, t) -> (names, c.type_expr t)) pack.pack_cstrs )

let type_desc (c : C.t) : Types.type_desc -> F.Type.desc option = function
  | Ttuple fields ->
      Some (F.Type.Tuple (List.map (fun (l, t) -> (l, c.type_expr t)) fields))
  | Tpackage pack -> Some (package_type c pack)
  | _ -> None

let payload_tuple :
    Parsetree.expression_desc -> Parsetree.expression list option = function
  | Pexp_tuple fields -> Some (List.map snd fields)
  | _ -> None

let pattern_tuple : Parsetree.pattern_desc -> Parsetree.pattern list option =
  function
  | Ppat_tuple (fields, _) -> Some (List.map snd fields)
  | _ -> None

let apply_arg (c : C.t) (label, (arg : apply_arg)) =
  ( c.arg_label label,
    match arg with Arg e -> Some (c.expression e) | Omitted () -> None )

let local (c : C.t) ~loc desc body =
  F.Expression.Local ({ F.Structure.desc; loc }, c.expression body)

let expression_desc (c : C.t) (e : expression) : F.Expression.desc option =
  match e.exp_desc with
  | Texp_apply (fn, args) ->
      Some (F.Expression.Apply (c.expression fn, List.map (apply_arg c) args))
  | Texp_tuple fields ->
      Some
        (F.Expression.Tuple
           (List.map (fun (l, e) -> (l, c.expression e)) fields))
  | Texp_array (_, items) ->
      Some (F.Expression.Array (List.map c.expression items))
  | Texp_atomic_loc (e, lid, label) ->
      Some
        (F.Expression.Atomic_loc
           (c.expression e, c.longident lid, label_name label))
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
  | Tpat_alias (p, id, name, _, _) ->
      Some (F.Pattern.Alias (c.pattern p, c.ident id, c.string_loc name))
  | Tpat_tuple fields ->
      Some (F.Pattern.Tuple (List.map (fun (l, p) -> (l, c.pattern p)) fields))
  | Tpat_array (_, items) -> Some (F.Pattern.Array (List.map c.pattern items))
  | _ -> None

let core_type_children (c : C.t) : core_type_desc -> F.Core_type.t list option =
  function
  | Ttyp_tuple fields -> Some (List.map (fun (_, t) -> c.core_type t) fields)
  | _ -> None

let class_apply_args (c : C.t) args =
  List.filter_map
    (fun (_, (arg : apply_arg)) ->
      match arg with Arg e -> Some (c.expression e) | Omitted () -> None)
    args

let type_kind (_ : type_kind) : F.Type_declaration.kind option = None
let package_constraints (p : package_type) = p.tpt_cstrs

(* The hash the compiler stamps a unit's source with, of the source's bytes. *)
let source_digest bytes = Digest.string bytes
