let src = Logs.Src.create "merlint.file_view" ~doc:"File view"

module Log = (val Logs.src_log src : Logs.LOG)

exception Analysis_error of string
exception Unreadable of { file : string; error : string }

let fail fmt = Fmt.kstr (fun s -> raise (Analysis_error s)) fmt

(* Names as rules compare them, and the [val] declarations of a signature. *)
module Refs = struct
  type name = { prefix : string list; base : string }
  (* A qualified identifier: [prefix] is its module path, [base] its
     rightmost segment. *)

  type value_sig = {
    name : name;
    location : Loc.t option;
    type_path : name option;
        (* The outermost type constructor of the declared type, when it is
           one. *)
  }

  let string_of_name n =
    match n.prefix with
    | [] -> n.base
    | prefix -> String.concat "." prefix ^ "." ^ n.base
end

let clean_name_part s =
  match String.index_opt s '!' with None -> s | Some i -> String.sub s 0 i

let name_of_parts parts =
  match List.map clean_name_part parts with
  | [] -> { Refs.prefix = []; base = "" }
  | parts ->
      let rev = List.rev parts in
      { Refs.prefix = List.rev (List.tl rev); base = List.hd rev }

let name_of_string_path path =
  path |> String.split_on_char '.'
  |> List.filter (fun s -> s <> "")
  |> name_of_parts

let name_of_path path =
  match Fact.Path.flatten path with
  | Some (head, suffix) ->
      let name = name_of_parts (Fact.Ident.name head :: suffix) in
      if name.Refs.base = "" then name_of_string_path (Fact.Path.name path)
      else name
  | None -> name_of_string_path (Fact.Path.name path)

let name_of_ident ident = name_of_parts [ Fact.Ident.name ident ]
let name_of_longident lid = name_of_parts (Fact.Longident.flatten lid)

(* A source range as a view keeps it once its facts are gone: lines and
   columns, with the file named once by the view rather than by every
   position. *)
type span = { start_line : int; start_col : int; end_line : int; end_col : int }

let span_of_loc (loc : Fact.loc) =
  {
    start_line = loc.start.line;
    start_col = loc.start.col;
    end_line = loc.stop.line;
    end_col = loc.stop.col;
  }

let loc_of_span ~filename s =
  Loc.v ~file:filename ~start_line:s.start_line ~start_col:s.start_col
    ~end_line:s.end_line ~end_col:s.end_col

(* A use site, flat: a whole-tree run holds millions of them to its end, so
   each costs its name, shared through {!site}'s table, and four ints. A ghost
   location is no location. *)
type reference =
  | Unplaced of Refs.name
  | Placed of {
      name : Refs.name;
      file : string;
      start_line : int;
      start_col : int;
      end_line : int;
      end_col : int;
    }

(* One walk's context: the file it names every location with, and the names it
   has already recorded, so a name used a thousand times is held once. *)
type site = { filename : string; names : (Refs.name, Refs.name) Hashtbl.t }

let site filename = { filename; names = Hashtbl.create 256 }

let intern site name =
  match Hashtbl.find_opt site.names name with
  | Some name -> name
  | None ->
      Hashtbl.replace site.names name name;
      name

let elt_of_name ~site name (loc : Fact.loc) =
  let name = intern site name in
  if loc.ghost then Unplaced name
  else
    let s = span_of_loc loc in
    Placed
      {
        name;
        file = site.filename;
        start_line = s.start_line;
        start_col = s.start_col;
        end_line = s.end_line;
        end_col = s.end_col;
      }

let reference_name = function Unplaced name | Placed { name; _ } -> name
let elt_of_path ~site path loc = elt_of_name ~site (name_of_path path) loc
let elt_of_ident ~site ident loc = elt_of_name ~site (name_of_ident ident) loc

let elt_of_longident ~site (lid : Fact.Longident.t Fact.located) =
  elt_of_name ~site (name_of_longident lid.txt) lid.loc

let push r x = r := x :: !r

(* Arrays, not lists: a view holds these to the end of the run, and an array
   costs a word per element where a list costs three. *)
type collected_refs = {
  modules : reference array;
  types : reference array;
  exceptions : reference array;
  variants : reference array;
  identifiers : reference array;
  patterns : reference array;
  values : reference array;
  value_sigs : Refs.value_sig array;
  variant_definitions : reference array;
  module_definitions : reference array;
  type_definitions : reference array;
}

type refs_acc = {
  modules : reference list ref;
  module_definitions : reference list ref;
  types : reference list ref;
  type_definitions : reference list ref;
  exceptions : reference list ref;
  variants : reference list ref;
  variant_definitions : reference list ref;
  identifiers : reference list ref;
  patterns : reference list ref;
  values : reference list ref;
  value_sigs : Refs.value_sig list ref;
}

let refs_acc () =
  {
    modules = ref [];
    module_definitions = ref [];
    types = ref [];
    type_definitions = ref [];
    exceptions = ref [];
    variants = ref [];
    variant_definitions = ref [];
    identifiers = ref [];
    patterns = ref [];
    values = ref [];
    value_sigs = ref [];
  }

let empty_refs : collected_refs =
  {
    modules = [||];
    types = [||];
    exceptions = [||];
    variants = [||];
    identifiers = [||];
    patterns = [||];
    values = [||];
    value_sigs = [||];
    variant_definitions = [||];
    module_definitions = [||];
    type_definitions = [||];
  }

let rev_array l = Array.of_list (List.rev l)

let collected_refs_of_acc (acc : refs_acc) : collected_refs =
  {
    modules = rev_array !(acc.modules);
    types = rev_array !(acc.types);
    exceptions = rev_array !(acc.exceptions);
    variants = rev_array !(acc.variants);
    identifiers = rev_array !(acc.identifiers);
    patterns = rev_array !(acc.patterns);
    values = rev_array !(acc.values);
    value_sigs = rev_array !(acc.value_sigs);
    variant_definitions = rev_array !(acc.variant_definitions);
    module_definitions = rev_array !(acc.module_definitions);
    type_definitions = rev_array !(acc.type_definitions);
  }

let add_definition target definitions elt =
  push target elt;
  push definitions elt

(* The names a binding's pattern binds. A value pattern holds no binding of
   its own. *)
let rec pattern_value_names ~site (pat : Fact.Pattern.t) =
  match pat.desc with
  | Alias (p, ident, name) ->
      elt_of_ident ~site ident name.loc :: pattern_value_names ~site p
  | Tuple fields ->
      List.concat_map (fun (_, p) -> pattern_value_names ~site p) fields
  | Construct (_, _, args) | Array args | Other args ->
      List.concat_map (pattern_value_names ~site) args
  | Variant (_, arg) -> (
      match arg with None -> [] | Some p -> pattern_value_names ~site p)
  | Record (fields, _) ->
      List.concat_map (fun (_, _, p) -> pattern_value_names ~site p) fields
  | Or (lhs, rhs) ->
      pattern_value_names ~site lhs @ pattern_value_names ~site rhs
  | Lazy p | Exception p -> pattern_value_names ~site p
  | Value _ -> []
  | Var (ident, name) -> [ elt_of_ident ~site ident name.loc ]
  | Any | Constant _ -> []

let type_path_of_core_type (ct : Fact.Core_type.t) =
  match ct.desc with
  | Constr (path, _, _) -> Some (name_of_path path)
  | _ -> None

let add_module_ident ~site acc id (loc : Fact.loc) =
  Option.iter
    (fun id ->
      let elt = elt_of_ident ~site id loc in
      add_definition acc.modules acc.module_definitions elt)
    id

let add_value_sig ~site acc (vd : Fact.Value_declaration.t) =
  push acc.value_sigs
    {
      Refs.name = intern site (name_of_ident vd.id);
      location =
        (if vd.loc.ghost then None
         else Some (Loc.of_fact ~filename:site.filename vd.loc));
      type_path = Option.map (intern site) (type_path_of_core_type vd.type_);
    }

type application_arg = { callee : Refs.name option; span : span }

type application_site = {
  callee : Refs.name;
  span : span;
  args : application_arg list;
}

(* The body of a local [open]: the walks read through it to the expression it
   opens a module for. *)
let opened (e : Fact.Expression.t) =
  match e.desc with
  | Local ({ desc = Open _; _ }, body) -> Some body
  | _ -> None

let expr_callee_name ~site (expr : Fact.Expression.t) =
  let rec aux (expr : Fact.Expression.t) =
    match expr.desc with
    | Ident (path, _, _) -> Some (intern site (name_of_path path))
    | Apply (fn, _) -> aux fn
    | Construct (lid, _, _) -> Some (intern site (name_of_longident lid.txt))
    | _ -> Option.bind (opened expr) aux
  in
  aux expr

let application_args ~site args =
  List.filter_map
    (fun (_, arg) ->
      Option.map
        (fun (expr : Fact.Expression.t) ->
          { callee = expr_callee_name ~site expr; span = span_of_loc expr.loc })
        arg)
    args

let push_application ~site calls (expr : Fact.Expression.t) fn args =
  Option.iter
    (fun callee ->
      push calls
        {
          callee;
          span = span_of_loc expr.loc;
          args = application_args ~site args;
        })
    (expr_callee_name ~site fn)

(* A [match] over the protocol message type whose wildcard arm silently
   accepts an unexpected message (the nqsb-tls "Messy State of the Union"
   shape). [loc] is the whole match expression. *)
type message_match = { type_path : Refs.name; span : span }

(* [true] when [pat] is a catch-all wildcard arm: [_] or a plain variable. *)
let rec is_wildcard_pattern (pat : Fact.Pattern.t) =
  match pat.desc with
  | Any | Var _ -> true
  | Value p -> is_wildcard_pattern p
  | _ -> false

(* A catch-all arm SILENTLY ACCEPTS when its result is a normal value -- an [Ok]
   constructor, a tuple, a record, a bare identifier (the state itself), or [()]
   -- so the machine keeps going on a message it should have rejected. Returning
   an [Error] (including via an err-style helper call) or raising is a rejection,
   the correct shape for a catch-all, and is not flagged. Recurse through
   [let]/[open]/sequence/[if]/[match] to the result position(s); every result
   must accept for the arm to count as a silent accept. *)
let rec is_silent_accept (expr : Fact.Expression.t) =
  match expr.desc with
  | Construct (lid, _, _) -> (
      match (name_of_longident lid.txt).base with
      | "Ok" | "()" -> true
      | _ -> false)
  | Tuple _ | Record _ | Ident _ -> true
  | Let (_, _, body) | Sequence (_, body) -> is_silent_accept body
  | If (_, a, Some b) -> is_silent_accept a && is_silent_accept b
  | Match (_, cases, effects, _) ->
      let accepts (case : Fact.Expression.case) = is_silent_accept case.rhs in
      (cases <> [] || effects <> [])
      && List.for_all accepts cases
      && List.for_all accepts effects
  | _ -> Option.fold ~none:false ~some:is_silent_accept (opened expr)

(* Split [s] on the [__] dune-mangling separator (e.g. [Ssh__Message] becomes
   [Ssh; Message]) so the [Message] component is visible whether the path is
   written [Ssh.Message.t] or [Ssh__Message.t]. *)
let split_on_double_underscore s =
  let rec aux acc start i =
    if i + 1 >= String.length s then
      List.rev (String.sub s start (String.length s - start) :: acc)
    else if s.[i] = '_' && s.[i + 1] = '_' then
      aux (String.sub s start (i - start) :: acc) (i + 2) (i + 2)
    else aux acc start (i + 1)
  in
  if s = "" then [ "" ] else aux [] 0 0

(* The scrutinee's type is the protocol message type when it is a type
   constructor whose path has a module component named [Message]
   (e.g. [Ssh.Message.t], [Ssh__Message.t]). *)
let message_type_path (expr : Fact.Expression.t) =
  match expr.type_.desc with
  | Constr (path, _) ->
      let components =
        Fact.Path.name path |> String.split_on_char '.'
        |> List.concat_map split_on_double_underscore
      in
      if List.mem "Message" components then Some (name_of_path path) else None
  | _ -> None

(* A structure-level [let] of a single name, and the span of the whole
   binding, its body included. *)
type binding_site = { name : string; span : span }

let push_bindings bindings (si : Fact.Structure.item) =
  match si.desc with
  | Value (_, vbs) ->
      List.iter
        (fun (vb : Fact.Value_binding.t) ->
          match vb.pattern.desc with
          | Var (_, name) ->
              push bindings { name = name.txt; span = span_of_loc vb.loc }
          | _ -> ())
        vbs
  | _ -> ()

type walk_result = {
  refs : collected_refs;
  applications : application_site array;
  asserts : span array;  (** [assert ...] expression locations. *)
  bindings : binding_site array;  (** Structure-level single-name [let]s. *)
  message_matches : message_match array;
      (** [match] over the message type with a silent-accept catch-all arm. *)
}

(* A [match] over the message type is flagged when a catch-all wildcard arm
   silently accepts the unexpected message (its body returns a normal value
   rather than rejecting it). A catch-all that rejects -- [| _ -> Error _],
   [| s -> Error (`Unexpected s)] -- is the correct shape and is not flagged. *)
let message_match_of ~scrutinee cases =
  match message_type_path scrutinee with
  | None -> None
  | Some type_path ->
      List.find_map
        (fun (case : Fact.Expression.case) ->
          if is_wildcard_pattern case.lhs && is_silent_accept case.rhs then
            Some (type_path, case.lhs.loc)
          else None)
        cases

let push_message_match ~site message_matches ~scrutinee cases =
  match message_match_of ~scrutinee cases with
  | Some (type_path, loc) ->
      push message_matches
        { type_path = intern site type_path; span = span_of_loc loc }
  | None -> ()

let add_type_declaration ~site acc (decl : Fact.Type_declaration.t) =
  let elt = elt_of_ident ~site decl.id decl.name.loc in
  add_definition acc.types acc.type_definitions elt;
  match decl.kind with
  | Variant constructors ->
      List.iter
        (fun (cd : Fact.Constructor_declaration.t) ->
          let elt = elt_of_ident ~site cd.id cd.name.loc in
          add_definition acc.variants acc.variant_definitions elt)
        constructors
  | Abstract | Record _ | Open -> ()

let add_extension_constructors ~site acc constructors =
  List.iter
    (fun (ec : Fact.Extension_constructor.t) ->
      let elt = elt_of_ident ~site ec.id ec.name.loc in
      add_definition acc.variants acc.variant_definitions elt)
    constructors

(* The declarations an expression binds for its body alone, [let module] and
   [let exception], are not the unit's own: the walk names neither. *)
let local_declaration (e : Fact.Expression.t) =
  match e.desc with
  | Local (({ desc = Module _ | Exception _; _ } as item), _) -> Some item
  | _ -> None

(* What one walk of a unit's facts gathers. *)
type walk = {
  site : site;
  acc : refs_acc;
  calls : application_site list ref;
  asserts : span list ref;
  bindings : binding_site list ref;
  message_matches : message_match list ref;
  locals : Fact.Structure.item list ref;
}

let is_local w (item : Fact.Structure.item) =
  List.exists
    (fun (i : Fact.Structure.item) ->
      match (i.desc, item.desc) with
      | Module a, Module b -> a == b
      | Exception a, Exception b -> a == b
      | _ -> false)
    !(w.locals)

let walk_expr w (expr : Fact.Expression.t) =
  let site = w.site and acc = w.acc in
  (match expr.desc with
  | Apply (fn, args) -> push_application ~site w.calls expr fn args
  | Assert _ -> push w.asserts (span_of_loc expr.loc)
  | Match (scrutinee, cases, _, _) ->
      push_message_match ~site w.message_matches ~scrutinee cases
  | Ident (path, _, _) -> push acc.identifiers (elt_of_path ~site path expr.loc)
  | Construct (lid, _, _) -> push acc.variants (elt_of_longident ~site lid)
  | _ -> ());
  Option.iter (push w.locals) (local_declaration expr)

let walk_pat w (pat : Fact.Pattern.t) =
  let site = w.site and acc = w.acc in
  match pat.desc with
  | Var (ident, name) -> push acc.patterns (elt_of_ident ~site ident name.loc)
  | Construct (lid, _, _) -> push acc.variants (elt_of_longident ~site lid)
  | Variant (label, _) ->
      push acc.variants (elt_of_name ~site (name_of_parts [ label ]) pat.loc)
  | _ -> ()

(* The hooks on the nodes that use a name. *)
let use_hooks w (it : Fact_iter.iterator) =
  let default = Fact_iter.default in
  {
    it with
    structure_item =
      (fun i si ->
        push_bindings w.bindings si;
        default.structure_item i si);
    expr =
      (fun i expr ->
        walk_expr w expr;
        default.expr i expr);
    pat =
      (fun i pat ->
        walk_pat w pat;
        default.pat i pat);
    typ =
      (fun i (typ : Fact.Core_type.t) ->
        (match typ.desc with
        | Constr (path, _, _) ->
            push w.acc.types (elt_of_path ~site:w.site path typ.loc)
        | _ -> ());
        default.typ i typ);
    module_expr =
      (fun i (mexpr : Fact.Module_expr.t) ->
        (match mexpr.desc with
        | Ident (path, _) ->
            push w.acc.modules (elt_of_path ~site:w.site path mexpr.loc)
        | _ -> ());
        default.module_expr i mexpr);
  }

(* The hooks on the nodes that declare a name. *)
let declaration_hooks w (it : Fact_iter.iterator) =
  let default = Fact_iter.default and site = w.site and acc = w.acc in
  {
    it with
    module_binding =
      (fun i mb ->
        if not (is_local w { desc = Module mb; loc = mb.loc }) then
          add_module_ident ~site acc mb.id mb.name.loc;
        default.module_binding i mb);
    module_declaration =
      (fun i md ->
        add_module_ident ~site acc md.id md.name.loc;
        default.module_declaration i md);
    type_declaration =
      (fun i decl ->
        add_type_declaration ~site acc decl;
        default.type_declaration i decl);
    type_extension =
      (fun i ext ->
        add_extension_constructors ~site acc ext.constructors;
        default.type_extension i ext);
    type_exception =
      (fun i exn ->
        (if not (is_local w { desc = Exception exn; loc = exn.loc }) then
           let ec = exn.constructor in
           push acc.exceptions (elt_of_ident ~site ec.id ec.name.loc));
        default.type_exception i exn);
    value_binding =
      (fun i vb ->
        List.iter (push acc.values) (pattern_value_names ~site vb.pattern);
        default.value_binding i vb);
    value_declaration =
      (fun i vd ->
        add_value_sig ~site acc vd;
        default.value_declaration i vd);
  }

let collect_walk ~filename (tree : Fact.tree) =
  let w =
    {
      site = site filename;
      acc = refs_acc ();
      calls = ref [];
      asserts = ref [];
      bindings = ref [];
      message_matches = ref [];
      locals = ref [];
    }
  in
  Fact_iter.tree (declaration_hooks w (use_hooks w Fact_iter.default)) tree;
  {
    refs = collected_refs_of_acc w.acc;
    applications = rev_array !(w.calls);
    asserts = rev_array !(w.asserts);
    bindings = rev_array !(w.bindings);
    message_matches = rev_array !(w.message_matches);
  }

type file_item_kind =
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

(* Where a declaration sits: its span, and the byte offsets its doc comment is
   found by. *)
type place = { span : span; start_offset : int; end_offset : int }

let place_of_loc (loc : Fact.loc) =
  {
    span = span_of_loc loc;
    start_offset = loc.start.offset;
    end_offset = loc.stop.offset;
  }

(* A declared type in merlint's own shape: what the rules ask of a type and what
   E333 prints of one, without the ids, paths and declarations of the facts'
   type graph, which a view would otherwise hold for the whole run. A node is
   shared where the facts share it, so a cyclic type stays cyclic. *)
type predef = Unit | Bool | String | List | Option | Not_predef

type shape = { mutable desc : shape_desc }

and shape_desc =
  | Arrow of Fact.arg_label * shape * shape
  | Tuple of (string option * shape) list
  | Constr of Refs.name * predef * shape list
  | Poly of shape * shape list
  | Var of string option
  | Variant of variant
  | Object of (string * shape) list * bool
      (** The methods, and [true] when the object is open. *)
  | Package of Refs.name * (string list * shape) list
  | Unknown  (** A type of a form merlint does not read. *)

(* A polymorphic variant as the compiler prints it: by the name it has, or by
   its tags, each with whether it is a conjunction and its arguments. *)
and variant = {
  name : (Refs.name * shape list) option;
  tags : (string * bool * shape list) list;
  closed : bool;
  present : string list option;
      (** The tags the type must have, when not all of [tags]. *)
}

let predef_of_path (path : Fact.Path.t) =
  match path with
  | Ident { scope = Predef; name = "unit"; _ } -> Unit
  | Ident { scope = Predef; name = "bool"; _ } -> Bool
  | Ident { scope = Predef; name = "string"; _ } -> String
  | Ident { scope = Predef; name = "list"; _ } -> List
  | Ident { scope = Predef; name = "option"; _ } -> Option
  | _ -> Not_predef

(* The methods of an object type, and whether more may follow. *)
let rec object_fields (t : Fact.Type.t) =
  match t.desc with
  | Field (name, ty, rest) ->
      let fields, open_ = object_fields rest in
      ((name, ty) :: fields, open_)
  | Nil -> ([], false)
  | _ -> ([], true)

(* The tags of [row] as the compiler prints them: the absent ones dropped, the
   others in the order of their labels, and the labels of those present when
   some are not. *)
let printed_tags (row : Fact.Type.row) =
  let tags =
    List.filter
      (fun (_, (tag : Fact.Type.tag)) ->
        match tag with Absent -> false | Present _ | Either _ -> true)
      row.tags
    |> List.sort (fun (a, _) (b, _) -> String.compare a b)
  in
  let present =
    List.filter_map
      (fun (label, (tag : Fact.Type.tag)) ->
        match tag with Present _ -> Some label | Either _ | Absent -> None)
      tags
  in
  (tags, if List.length present = List.length tags then None else Some present)

let variant_shape ~node (row : Fact.Type.row) =
  let tags, present = printed_tags row in
  let tag (label, (tag : Fact.Type.tag)) =
    match tag with
    | Present None | Absent -> (label, false, [])
    | Present (Some ty) -> (label, false, [ node ty ])
    | Either (constant, tys) -> (label, constant && tys <> [], List.map node tys)
  in
  {
    name =
      Option.map
        (fun (path, args) -> (name_of_path path, List.map node args))
        row.name;
    tags = List.map tag tags;
    closed = row.closed;
    present;
  }

let shape_of_type ty =
  let seen = Hashtbl.create 16 in
  let rec node (ty : Fact.Type.t) =
    match Hashtbl.find_opt seen ty.id with
    | Some shape -> shape
    | None ->
        let shape = { desc = Var None } in
        Hashtbl.add seen ty.id shape;
        shape.desc <- desc ty;
        shape
  and desc (ty : Fact.Type.t) =
    match ty.desc with
    | Arrow (label, dom, ret) -> Arrow (label, node dom, node ret)
    | Tuple fields ->
        Tuple (List.map (fun (label, ty) -> (label, node ty)) fields)
    | Constr (path, args) ->
        Constr (name_of_path path, predef_of_path path, List.map node args)
    | Poly (body, vars) -> Poly (node body, List.map node vars)
    | Var name | Univar name -> Var name
    | Variant row -> Variant (variant_shape ~node row)
    | Object fields ->
        let fields, open_ = object_fields fields in
        Object (List.map (fun (name, ty) -> (name, node ty)) fields, open_)
    | Package (path, constraints) ->
        Package
          ( name_of_path path,
            List.map (fun (names, ty) -> (names, node ty)) constraints )
    | Field _ | Nil | Other _ -> Unknown
  in
  node ty

type file_item = {
  name : string;
  kind : file_item_kind;
  place : place;
  deprecated : bool;
  deriving : string list;
  type_ : shape option;
  arg_labels : Fact.arg_label list;
      (** The argument labels of the declaration's type, outermost first, and
          [[]] when it takes none. A parsed item has them from the type written
          in the source; a typed item keeps [[]] here and reads them off its
          [type_], so both tiers answer for a labelled argument. *)
  children : file_item list;
  mutable_field : bool;  (** [true] for a [mutable] record field. *)
}

(* The facts of the file's unit, held from their first use until {!release}; a
   use after that asks for them again. What a rule derives from them is kept
   apart, so a released view answers every question already asked of it
   without them. An answer the reader failed to give raises the same again
   rather than ask twice. Whether the facts were found outlives the release,
   so asking it again asks nothing. *)
type tree = {
  load : (unit -> Fact.answer) option;
  mutable held : (Fact.unit_facts option, exn) result option;
  mutable found : bool option;
  mutable unusable : Fact.unusable option;
}

type t = {
  filename : string;
  lock : Eio.Mutex.t;
  parsed : (Doc_comments.t * file_item list) Lazy.t;
      (** What one parse of the source yields: the file's doc comments and its
          outline. Both are in the parsetree, so reading them needs neither an
          artefact nor a typechecker, and the rules that read one answer for the
          file on disk. The tree itself is dropped once these are out of it. *)
  tree : tree;
  signature : Fpath.t -> Fact.answer;
  values : Function_metrics.value list Lazy.t;
  reference_outline : collected_refs Lazy.t;
  typed_items : file_item list Lazy.t;
  resolved : collected_refs option Lazy.t;
  module_names : string list Lazy.t;
  applications : application_site array Lazy.t;
  asserts : span array Lazy.t;
  bindings : binding_site array Lazy.t;
      (** Cache of every typed application site whose head is a path identifier.
          One walk of the facts per file regardless of how many rules call
          {!iter_applications}. *)
  message_matches : message_match array Lazy.t;
      (** Cache of every message-type [match] with a silent-accept wildcard arm.
      *)
}

let with_lock t f =
  Eio.Mutex.lock t.lock;
  Fun.protect ~finally:(fun () -> Eio.Mutex.unlock t.lock) f

let force t lazy_value = with_lock t (fun () -> Lazy.force lazy_value)

let answered ~filename = function
  | Fact.Facts unit -> (Some unit, None)
  | Unusable reason -> (None, Some reason)
  | Signature _ -> fail "reading the facts of %s: a signature" filename
  | Parsed _ -> fail "reading the facts of %s: a parse" filename
  | Imports _ | Catalogue _ | Located _ ->
      fail "reading the facts of %s: an answer that is no facts" filename
  | Failed reason -> fail "reading the facts of %s: %s" filename reason

let loaded ~filename tree =
  match tree.held with
  | Some (Ok loaded) -> loaded
  | Some (Error exn) -> raise exn
  | None -> (
      match tree.load with
      | None ->
          tree.found <- Some false;
          None
      | Some load -> (
          match answered ~filename (load ()) with
          | facts, unusable ->
              tree.held <- Some (Ok facts);
              tree.found <- Some (Option.is_some facts);
              tree.unusable <- unusable;
              facts
          | exception (Analysis_error _ as exn) ->
              tree.held <- Some (Error exn);
              raise exn))

let tree_of ~filename tree =
  Option.map (fun (unit : Fact.unit_facts) -> unit.tree) (loaded ~filename tree)

let lazy_walk ~filename tree =
  lazy (Option.map (collect_walk ~filename) (tree_of ~filename tree))

let lazy_reference_outline walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.refs
    | None -> empty_refs)

let lazy_resolved walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> Some walk.refs
    | None -> None)

let lazy_applications walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.applications
    | None -> [||])

let lazy_asserts walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.asserts
    | None -> [||])

let lazy_bindings walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.bindings
    | None -> [||])

let lazy_message_matches walk =
  lazy
    (match Lazy.force walk with
    | Some (walk : walk_result) -> walk.message_matches
    | None -> [||])

let has_deprecated attrs =
  List.exists
    (fun (attr : Fact.Attribute.t) ->
      attr.name.txt = "deprecated" || attr.name.txt = "ocaml.deprecated")
    attrs

(* The names a [[@@deriving ...]] lists: each one a plain name. *)
let deriving_names attrs =
  List.concat_map
    (fun (attr : Fact.Attribute.t) ->
      match (attr.name.txt, attr.payload) with
      | "deriving", Idents names ->
          List.filter_map (function [ name ] -> Some name | _ -> None) names
      | _ -> [])
    attrs

let typed_item ~name ~kind ?type_ ?(children = []) ?(deriving = [])
    ?(deprecated = false) ?(mutable_field = false) loc =
  {
    name;
    kind;
    place = place_of_loc loc;
    deprecated;
    deriving;
    type_ = Option.map shape_of_type type_;
    arg_labels = [];
    children;
    mutable_field;
  }

let rec typed_pattern_items ?loc (pat : Fact.Pattern.t) =
  let loc = Option.value loc ~default:pat.loc in
  match pat.desc with
  | Var (_, name) ->
      [ typed_item ~name:name.txt ~kind:Value ~type_:pat.type_ loc ]
  | Alias (p, _, name) ->
      typed_item ~name:name.txt ~kind:Value ~type_:pat.type_ loc
      :: typed_pattern_items ~loc p
  | Tuple fields ->
      List.concat_map (fun (_, p) -> typed_pattern_items ~loc p) fields
  | Construct (_, _, args) | Array args | Other args ->
      List.concat_map (typed_pattern_items ~loc) args
  | Variant (_, arg) -> (
      match arg with None -> [] | Some p -> typed_pattern_items ~loc p)
  | Record (fields, _) ->
      List.concat_map (fun (_, _, p) -> typed_pattern_items ~loc p) fields
  | Or (lhs, rhs) -> typed_pattern_items ~loc lhs @ typed_pattern_items ~loc rhs
  | Lazy p | Value p | Exception p -> typed_pattern_items ~loc p
  | Any | Constant _ -> []

let typed_field_item (ld : Fact.Label_declaration.t) =
  typed_item ~name:ld.name.txt ~kind:Field ~type_:ld.type_.type_
    ~deprecated:(has_deprecated ld.attributes)
    ~mutable_field:ld.mutable_ ld.loc

(* A constructor declared with an inline record owns those fields: they belong
   to it, not to the enclosing type, and no other declaration can reach them.
   Leaving them off made a constructor's own field read as a reference to a
   same-named field of some other record. *)
let typed_constructor_children (cd : Fact.Constructor_declaration.t) =
  match cd.args with
  | Record labels -> List.map typed_field_item labels
  | Tuple _ -> []

let typed_type_children (decl : Fact.Type_declaration.t) =
  match decl.kind with
  | Record labels -> List.map typed_field_item labels
  | Variant constructors ->
      List.map
        (fun (cd : Fact.Constructor_declaration.t) ->
          typed_item ~name:cd.name.txt ~kind:Constructor
            ~deprecated:(has_deprecated cd.attributes)
            ~children:(typed_constructor_children cd)
            cd.loc)
        constructors
  | Abstract | Open -> []

let typed_type_item (decl : Fact.Type_declaration.t) =
  typed_item ~name:decl.name.txt ~kind:Type
    ?type_:(Option.map (fun (ct : Fact.Core_type.t) -> ct.type_) decl.manifest)
    ~deriving:(deriving_names decl.attributes)
    ~children:(typed_type_children decl)
    ~deprecated:(has_deprecated decl.attributes)
    decl.loc

let typed_extension_item (ext : Fact.Extension_constructor.t) =
  typed_item ~name:ext.name.txt ~kind:Extension
    ~deprecated:(has_deprecated ext.attributes)
    ext.loc

let typed_exception_item (exn : Fact.Type_exception.t) =
  let ext = exn.constructor in
  typed_item ~name:ext.name.txt ~kind:Exception
    ~deprecated:(has_deprecated ext.attributes)
    ext.loc

let typed_class_field_item (field : Fact.Class_field.t) =
  match field.desc with
  | Variable (name, typ) ->
      Some
        (typed_item ~name ~kind:Instance_variable ~type_:typ.type_
           ~deprecated:(has_deprecated field.attributes)
           field.loc)
  | Method (name, typ) ->
      Some
        (typed_item ~name ~kind:Method ~type_:typ.type_
           ~deprecated:(has_deprecated field.attributes)
           field.loc)
  | Other -> None

let typed_class_item ~kind ~children (cd : Fact.Class_declaration.t) =
  typed_item ~name:cd.name.txt ~kind
    ~children:
      (if children then List.filter_map typed_class_field_item cd.fields else [])
    ~deprecated:(has_deprecated cd.attributes)
    cd.loc

let typed_value_item (vd : Fact.Value_declaration.t) =
  typed_item ~name:vd.name.txt ~kind:Value ~type_:vd.type_.type_
    ~deprecated:(has_deprecated vd.attributes)
    vd.loc

let signature_of (mty : Fact.Module_type_expr.t option) =
  match mty with Some { desc = Signature s; _ } -> Some s | _ -> None

let rec typed_structure_items items = List.concat_map typed_structure_item items

and typed_module_expr_items (mexpr : Fact.Module_expr.t) =
  (* Descend through functor abstractions and signature constraints so the
     house-style [module Make (B : S) = struct ... end] machine body is
     visible to outline-based rules. The functor parameter contributes no
     value items; the structure inside the body (possibly behind a [: S]
     constraint) does. A module path or an application has no inline
     structure. *)
  match mexpr.desc with
  | Structure s -> typed_structure_items s
  | Functor (_, body) | Constraint (body, _) -> typed_module_expr_items body
  | Ident _ | Apply _ | Apply_unit _ | Unpack _ -> []

and typed_module_binding_item (mb : Fact.Module_binding.t) =
  Option.map
    (fun name ->
      typed_item ~name ~kind:Module
        ~children:(typed_module_expr_items mb.expr)
        ~deprecated:(has_deprecated mb.attributes)
        mb.loc)
    mb.name.txt

and typed_module_type_item (mtd : Fact.Module_type_declaration.t) =
  typed_item ~name:mtd.name.txt ~kind:Module_type
    ~children:
      (Option.fold ~none:[] ~some:typed_signature_items (signature_of mtd.type_))
    ~deprecated:(has_deprecated mtd.attributes)
    mtd.loc

and typed_structure_item (item : Fact.Structure.item) =
  match item.desc with
  | Value (_, bindings) ->
      List.concat_map
        (fun (vb : Fact.Value_binding.t) ->
          typed_pattern_items ~loc:vb.loc vb.pattern)
        bindings
  | Primitive vd -> [ typed_value_item vd ]
  | Type (_, decls) -> List.map typed_type_item decls
  | Module mb -> Option.to_list (typed_module_binding_item mb)
  | Recmodule mods -> List.filter_map typed_module_binding_item mods
  | Modtype mtd -> [ typed_module_type_item mtd ]
  | Exception exn -> [ typed_exception_item exn ]
  | Typext te -> List.map typed_extension_item te.constructors
  | Class classes ->
      List.map (typed_class_item ~kind:Class ~children:false) classes
  | Class_type classes ->
      List.map (typed_class_item ~kind:Class_type ~children:true) classes
  | Eval _ | Open _ | Include _ | Attribute _ -> []

and typed_signature_items items = List.concat_map typed_signature_item items

and typed_module_declaration_item (md : Fact.Module_declaration.t) =
  Option.map
    (fun name ->
      typed_item ~name ~kind:Module
        ~children:
          (Option.fold ~none:[] ~some:typed_signature_items
             (signature_of (Some md.type_)))
        ~deprecated:(has_deprecated md.attributes)
        md.loc)
    md.name.txt

and typed_signature_item (item : Fact.Signature.item) =
  match item.desc with
  | Value vd -> [ typed_value_item vd ]
  | Type (_, decls) | Typesubst decls -> List.map typed_type_item decls
  | Module md -> Option.to_list (typed_module_declaration_item md)
  | Recmodule mods -> List.filter_map typed_module_declaration_item mods
  | Modtype mtd -> [ typed_module_type_item mtd ]
  | Exception exn -> [ typed_exception_item exn ]
  | Typext te -> List.map typed_extension_item te.constructors
  | Class classes ->
      List.map (typed_class_item ~kind:Class ~children:true) classes
  | Class_type classes ->
      List.map (typed_class_item ~kind:Class_type ~children:true) classes
  | Open _ | Include _ | Attribute _ | Modsubst _ | Modtypesubst _ -> []

(* The items of one file name the same few types over and over: each name is
   held once, and so is each type with no variable and no cycle in it, which
   can stand for any other equal to it. A variable is never shared: a type is
   printed by telling its variables apart. *)
let share_shapes items =
  let site = site "" in
  let closed = Hashtbl.create 64 in
  let share (t : shape) =
    match Hashtbl.find_opt closed t.desc with
    | Some shared -> (shared, true)
    | None ->
        Hashtbl.replace closed t.desc t;
        (t, true)
  in
  let rec shape visiting (t : shape) =
    if List.memq t visiting then (t, false)
    else
      let visiting = t :: visiting in
      let all = List.for_all Fun.id in
      match t.desc with
      | Constr (name, predef, args) ->
          let args = List.map (shape visiting) args in
          t.desc <- Constr (intern site name, predef, List.map fst args);
          if all (List.map snd args) then share t else (t, false)
      | Arrow (label, dom, ret) ->
          let dom, d = shape visiting dom and ret, r = shape visiting ret in
          t.desc <- Arrow (label, dom, ret);
          if d && r then share t else (t, false)
      | Tuple fields ->
          let fields = List.map (fun (l, f) -> (l, shape visiting f)) fields in
          t.desc <- Tuple (List.map (fun (l, (f, _)) -> (l, f)) fields);
          if all (List.map (fun (_, (_, c)) -> c) fields) then share t
          else (t, false)
      | Poly (body, vars) ->
          t.desc <- Poly (fst (shape visiting body), vars);
          (t, false)
      | Unknown -> share t
      | Var _ | Variant _ | Object _ | Package _ -> (t, false)
  in
  let rec item i =
    {
      i with
      type_ = Option.map (fun t -> fst (shape [] t)) i.type_;
      children = List.map item i.children;
    }
  in
  List.map item items

let lazy_typed_items ~filename tree =
  lazy
    (share_shapes
       (match tree_of ~filename tree with
       | Some (Implementation structure) -> typed_structure_items structure
       | Some (Interface signature) -> typed_signature_items signature
       | None -> []))

(* {2 The outline the parse gives} *)

let source_kind : Fact.Declaration.kind -> file_item_kind = function
  | Value -> Value
  | Type -> Type
  | Module -> Module
  | Module_type -> Module_type
  | Class -> Class
  | Class_type -> Class_type
  | Constructor -> Constructor
  | Exception -> Exception
  | Extension -> Extension
  | Field -> Field
  | Method -> Method
  | Instance_variable -> Instance_variable

(* A parsed declaration carries no type: an interface writes one for every
   value, but an implementation infers most of them, and only the facts know
   what it inferred. What the source does write -- the labels of an arrow --
   comes through. *)
let rec source_item (d : Fact.Declaration.t) =
  {
    name = d.name;
    kind = source_kind d.kind;
    place = place_of_loc d.loc;
    deprecated = d.deprecated;
    deriving = d.deriving;
    type_ = None;
    arg_labels = d.arg_labels;
    children = List.map source_item d.children;
    mutable_field = d.mutable_field;
  }

let lazy_values ~filename tree =
  lazy
    (match tree_of ~filename tree with
    | Some (Implementation structure) -> Function_metrics.of_structure structure
    | Some (Interface _) | None -> [])

let is_module_name name =
  String.length name > 0
  && Char.uppercase_ascii name.[0] = name.[0]
  && Char.lowercase_ascii name.[0] <> name.[0]

let add_module_name acc name = if is_module_name name then name :: acc else acc

let module_names_of_name (name : Refs.name) acc =
  List.fold_left add_module_name (add_module_name acc name.base) name.prefix

let module_names_of_ref acc r = module_names_of_name (reference_name r) acc

let lazy_module_names reference_outline =
  lazy
    (let refs : collected_refs = Lazy.force reference_outline in
     let names = [] in
     let names = Array.fold_left module_names_of_ref names refs.modules in
     let names = Array.fold_left module_names_of_ref names refs.types in
     let names = Array.fold_left module_names_of_ref names refs.exceptions in
     let names = Array.fold_left module_names_of_ref names refs.variants in
     let names = Array.fold_left module_names_of_ref names refs.identifiers in
     let names = Array.fold_left module_names_of_ref names refs.patterns in
     let names = Array.fold_left module_names_of_ref names refs.values in
     List.sort_uniq String.compare names)

let no_signature _ = Fact.Unusable Absent

let v ?profiling ~filename ~content ?parse ?facts ?(signature = no_signature) ()
    =
  let parse () =
    match parse with
    | None -> (Doc_comments.v ~filename [], [])
    | Some parse -> (
        match Lazy.force content with
        | exception Analysis_error msg ->
            Log.warn (fun m ->
                m "Failed to read %s for its declarations: %s" filename msg);
            (Doc_comments.v ~filename [], [])
        | content -> (
            match parse content with
            | Fact.Parsed p ->
                ( Doc_comments.v ~filename p.docs,
                  List.map source_item p.declarations )
            | Failed reason -> fail "parsing %s: %s" filename reason
            | Facts _ | Unusable _ | Signature _ | Imports _ | Catalogue _
            | Located _ ->
                fail "parsing %s: an answer that is no parse" filename))
  in
  let parsed =
    lazy
      (match profiling with
      | Some prof -> Profiling.parse prof ~file:filename parse
      | None -> parse ())
  in
  let tree = { load = facts; held = None; found = None; unusable = None } in
  let walk = lazy_walk ~filename tree in
  let reference_outline = lazy_reference_outline walk in
  {
    filename;
    lock = Eio.Mutex.create ();
    parsed;
    tree;
    signature;
    values = lazy_values ~filename tree;
    reference_outline;
    typed_items = lazy_typed_items ~filename tree;
    resolved = lazy_resolved walk;
    module_names = lazy_module_names reference_outline;
    applications = lazy_applications walk;
    asserts = lazy_asserts walk;
    bindings = lazy_bindings walk;
    message_matches = lazy_message_matches walk;
  }

let filename t = t.filename
let pp ppf t = Fmt.string ppf t.filename
let values t = force t t.values
let facts t = with_lock t (fun () -> loaded ~filename:t.filename t.tree)

let signature t artefact =
  match t.signature artefact with
  | Fact.Signature s -> Some s
  | Unusable _ -> None
  | Facts _ -> fail "reading the signature of %a: facts" Fpath.pp artefact
  | Parsed _ -> fail "reading the signature of %a: a parse" Fpath.pp artefact
  | Imports _ | Catalogue _ | Located _ ->
      fail "reading the signature of %a: an answer that is no signature"
        Fpath.pp artefact
  | Failed reason ->
      fail "reading the signature of %a: %s" Fpath.pp artefact reason

let unusable_facts t = with_lock t (fun () -> t.tree.unusable)

let is_resolved t =
  with_lock t (fun () ->
      match t.tree.found with
      | Some found -> found
      | None -> Option.is_some (loaded ~filename:t.filename t.tree))

let release t =
  with_lock t (fun () ->
      match t.tree.held with
      | Some (Ok (Some _)) -> t.tree.held <- None
      | Some (Ok None | Error _) | None -> ())

let holds_tree t =
  with_lock t (fun () ->
      match t.tree.held with
      | Some (Ok (Some _)) -> true
      | Some (Ok None | Error _) | None -> false)

(* {2 Name} *)

module Name = struct
  type t = Refs.name

  let to_string = Refs.string_of_name
  let base (n : t) = n.base
  let prefix (n : t) = n.prefix

  let equals_path (n : t) path =
    let rec walk pre rem =
      match (pre, rem) with
      | [], [ b ] -> b = n.base
      | p :: ps, r :: rs when p = r -> walk ps rs
      | _ -> false
    in
    walk n.prefix path

  let pp ppf t = Fmt.string ppf (to_string t)
end

(* {2 Type_view} *)

module Type_view = struct
  type t = shape

  (* Every walk carries the nodes it has open and stops on reaching one again:
     a type is a graph, and only a cycle is cut. *)
  let enter visiting (t : t) ~cycle f =
    if List.memq t visiting then cycle else f (t :: visiting)

  let arrow (t : t) =
    match t.desc with
    | Arrow (label, dom, ret) -> Some (label, dom, ret)
    | _ -> None

  let is_function (t : t) = Option.is_some (arrow t)
  let is_variable (t : t) = match t.desc with Var _ -> true | _ -> false

  let tuple (t : t) =
    match t.desc with Tuple fields -> Some (List.map snd fields) | _ -> None

  let constr (t : t) =
    match t.desc with Constr (name, _, args) -> Some (name, args) | _ -> None

  let constrs t =
    let rec walk visiting t =
      enter visiting t ~cycle:[] (fun visiting ->
          match t.desc with
          | Constr (name, _, args) ->
              name :: List.concat_map (walk visiting) args
          | Tuple fields ->
              List.concat_map (fun (_, t) -> walk visiting t) fields
          | Arrow (_, dom, ret) -> walk visiting dom @ walk visiting ret
          | Poly (body, vars) ->
              walk visiting body @ List.concat_map (walk visiting) vars
          | Variant { name = Some (name, args); _ } ->
              name :: List.concat_map (walk visiting) args
          | Variant { name = None; _ } | Object _ | Package _ | Var _ | Unknown
            ->
              [])
    in
    walk [] t

  let is_constr t ~path =
    match constr t with
    | Some (name, _) -> Name.equals_path name path
    | None -> false

  let is_predef (t : t) predef =
    match t.desc with Constr (_, p, _) -> p = predef | _ -> false

  let is_unit t = is_predef t Unit || is_constr t ~path:[ "Stdlib"; "unit" ]
  let is_bool t = is_predef t Bool || is_constr t ~path:[ "Stdlib"; "bool" ]

  let is_string t =
    is_predef t String || is_constr t ~path:[ "Stdlib"; "string" ]

  let is_list (t : t) ~elem =
    match t.desc with
    | Constr (_, List, [ arg ]) -> elem arg
    | Constr (name, _, [ arg ]) ->
        Name.equals_path name [ "Stdlib"; "list" ] && elem arg
    | _ -> false

  (* A cyclic arrow is its own return type, and that is what [~cycle] answers:
     the walk stops at the node it re-entered and hands that node back. *)
  let return_type (t : t) : t option =
    let rec walk visiting t =
      enter visiting t ~cycle:(Some t) (fun visiting ->
          match t.desc with
          | Arrow (_, _, ret) -> walk visiting ret
          | _ -> Some t)
    in
    walk [] t

  let returns_option (t : t) =
    let rec walk visiting t =
      enter visiting t ~cycle:false (fun visiting ->
          match t.desc with
          | Arrow (_, _, ret) -> walk visiting ret
          | Constr (name, predef, _) ->
              predef = Option || Name.equals_path name [ "Stdlib"; "option" ]
          | _ -> false)
    in
    walk [] t

  let count_unlabelled (t : t) ~match_ =
    let rec aux visiting acc (t : t) =
      enter visiting t ~cycle:acc (fun visiting ->
          match t.desc with
          | Arrow (Nolabel, dom, rest) ->
              let acc = if match_ dom then acc + 1 else acc in
              aux visiting acc rest
          | Arrow (_, _, rest) -> aux visiting acc rest
          | _ -> acc)
    in
    aux [] 0 t

  (* The printer prints these shapes as the compiler's own printer prints the
     types they were made from: the same parentheses, separators and boxes, so
     the text and its line breaks are the compiler's. An anonymous variable is
     named by occurrence, skipping the names written in the source. *)
  module Out = struct
    type t =
      | Var of string
      | Arrow of Fact.arg_label * t * t
      | Tuple of (string option * t) list
      | Constr of string * t list
      | Poly of string list * t
      | Variant of row * bool * string list option
      | Object of (string * t) list * bool
      | Package of string * (string * t) list
      | Stuff of string

    and row = Tags of (string * bool * t list) list | Named of t
  end

  let letter_of_int n =
    let letter = String.make 1 (Char.chr (Char.code 'a' + (n mod 26))) in
    if n / 26 = 0 then letter else letter ^ Int.to_string (n / 26)

  let children (t : t) =
    match t.desc with
    | Var _ | Unknown -> []
    | Arrow (_, dom, ret) -> [ dom; ret ]
    | Tuple fields -> List.map snd fields
    | Constr (_, _, args) -> args
    | Poly (body, vars) -> body :: vars
    | Variant { name; tags; _ } ->
        Option.fold ~none:[] ~some:snd name
        @ List.concat_map (fun (_, _, args) -> args) tags
    | Object (fields, _) -> List.map snd fields
    | Package (_, constraints) -> List.map snd constraints

  let named_vars t =
    let rec walk visiting acc t =
      enter visiting t ~cycle:acc (fun visiting ->
          match t.desc with
          | Var (Some name) when name <> "_" -> name :: acc
          | _ -> List.fold_left (walk visiting) acc (children t))
    in
    walk [] [] t

  (* The compiler prints [Stdlib.M.t] as [M.t]. *)
  let ident (n : Name.t) =
    let prefix =
      match n.prefix with "Stdlib" :: prefix -> prefix | prefix -> prefix
    in
    String.concat "." (prefix @ [ n.base ])

  (* A row the compiler names by the type it abbreviates: one whose undecided
     tags each take a single argument, or none when constant. *)
  let nameable (row : variant) =
    row.closed
    && List.for_all
         (fun (_, conjunction, args) ->
           (not conjunction) || List.length args <= 1)
         row.tags

  let out_type t =
    let reserved = named_vars t in
    let names = ref [] in
    let counter = ref 0 in
    let used name =
      List.mem name reserved || List.exists (fun (_, n) -> n = name) !names
    in
    let rec fresh () =
      let name = letter_of_int !counter in
      incr counter;
      if used name then fresh () else name
    in
    let name_of (t : t) =
      match List.assq_opt t !names with
      | Some name -> name
      | None ->
          let name =
            match t.desc with
            | Var (Some name) ->
                let available name =
                  List.for_all (fun (_, n) -> n <> name) !names
                in
                if available name then name
                else
                  let rec suffixed i =
                    let n = name ^ Int.to_string i in
                    if available n then n else suffixed (i + 1)
                  in
                  suffixed 0
            | _ -> fresh ()
          in
          if name <> "_" then names := (t, name) :: !names;
          name
    in
    let rec tree visiting (t : t) =
      if List.memq t visiting then Out.Var (name_of t)
      else
        let visiting = t :: visiting in
        match t.desc with
        | Var _ -> Out.Var (name_of t)
        | Arrow (label, dom, ret) ->
            let dom =
              match label with
              | Optional _ -> (
                  match dom.desc with
                  | Constr (_, Option, [ arg ]) -> tree visiting arg
                  | _ -> Out.Stuff "<hidden>")
              | Nolabel | Labelled _ -> tree visiting dom
            in
            Out.Arrow (label, dom, tree visiting ret)
        | Tuple fields ->
            Out.Tuple
              (List.map (fun (label, t) -> (label, tree visiting t)) fields)
        | Constr (name, _, args) ->
            Out.Constr (ident name, List.map (tree visiting) args)
        | Poly (body, []) -> tree visiting body
        | Poly (body, vars) ->
            let vars = List.map name_of vars in
            Out.Poly (vars, tree visiting body)
        | Variant row -> (
            let all_present = Option.is_none row.present in
            match row.name with
            | Some (name, args) when nameable row ->
                let named =
                  Out.Constr (ident name, List.map (tree visiting) args)
                in
                if row.closed && all_present then named
                else Out.Variant (Out.Named named, row.closed, row.present)
            | _ ->
                let tag (label, conjunction, args) =
                  (label, conjunction, List.map (tree visiting) args)
                in
                Out.Variant
                  (Out.Tags (List.map tag row.tags), row.closed, row.present))
        | Object (fields, open_) ->
            let fields =
              List.sort (fun (a, _) (b, _) -> String.compare a b) fields
            in
            Out.Object
              (List.map (fun (name, t) -> (name, tree visiting t)) fields, open_)
        | Package (name, constraints) ->
            Out.Package
              ( ident name,
                List.map
                  (fun (names, t) -> (String.concat "." names, tree visiting t))
                  constraints )
        | Unknown -> Out.Stuff "_"
    in
    tree [] t

  let var ppf s =
    if String.length s > 0 && s.[0] = '\'' then Fmt.pf ppf "' %s" s
    else Fmt.pf ppf "'%s" s

  let label ppf : Fact.arg_label -> unit = function
    | Nolabel -> ()
    | Labelled s -> Fmt.pf ppf "%s:" s
    | Optional s -> Fmt.pf ppf "?%s:" s

  let rec list pr sep ppf = function
    | [] -> ()
    | [ a ] -> pr ppf a
    | a :: l ->
        pr ppf a;
        sep ppf;
        list pr sep ppf l

  let typlist pr sep ppf l =
    list pr
      (fun ppf ->
        Format.pp_print_string ppf sep;
        Format.pp_print_space ppf ())
      ppf l

  let rec out ppf = function
    | Out.Poly (vars, t) ->
        Fmt.pf ppf "@[<hov 2>%a.@ %a@]"
          (list var (fun ppf -> Fmt.pf ppf "@ "))
          vars out t
    | t -> out_arrow ppf t

  and out_arrow ppf = function
    | Out.Arrow (l, dom, ret) ->
        Format.pp_open_box ppf 0;
        label ppf l;
        out_tuple ~arg:true ppf dom;
        Format.pp_print_string ppf " ->";
        Format.pp_print_space ppf ();
        out_arrow ppf ret;
        Format.pp_close_box ppf ()
    | t -> out_tuple ~arg:false ppf t

  and out_tuple ~arg ppf = function
    | Out.Tuple fields ->
        let parens = match fields with (Some _, _) :: _ -> arg | _ -> false in
        if parens then Format.pp_print_char ppf '(';
        let elem ppf (l, t) =
          Format.pp_open_box ppf 0;
          Option.iter (Fmt.pf ppf "%s:") l;
          simple ppf t;
          Format.pp_close_box ppf ()
        in
        Fmt.pf ppf "@[<0>%a@]" (typlist elem " *") fields;
        if parens then Format.pp_print_char ppf ')'
    | t -> simple ppf t

  and simple ppf = function
    | Out.Constr (id, args) ->
        Format.pp_open_box ppf 0;
        typargs ppf args;
        Format.pp_print_string ppf id;
        Format.pp_close_box ppf ()
    | Out.Object (fields, open_) ->
        Fmt.pf ppf "@[<2>< %a >@]" (methods open_) fields
    | Out.Stuff s -> Format.pp_print_string ppf s
    | Out.Var s -> var ppf s
    | Out.Variant (row, closed, present) ->
        let pp_present ppf = function
          | None | Some [] -> ()
          | Some l ->
              Fmt.pf ppf "@;<1 -2>> @[<hov>%a@]"
                (list
                   (fun ppf s -> Fmt.pf ppf "`%s" s)
                   (fun ppf -> Fmt.pf ppf "@ "))
                l
        in
        let fields ppf = function
          | Out.Tags tags ->
              list tag (fun ppf -> Fmt.pf ppf "@;<1 -2>| ") ppf tags
          | Out.Named t -> simple ppf t
        in
        Fmt.pf ppf "@[<hov>[%s@[<hv>@[<hv>%a@]%a@]@ ]@]"
          (if closed then if Option.is_none present then " " else "< "
           else if Option.is_none present then "> "
           else "? ")
          fields row pp_present present
    | (Out.Poly _ | Out.Arrow _ | Out.Tuple _) as t ->
        Format.pp_open_box ppf 1;
        Format.pp_print_char ppf '(';
        out ppf t;
        Format.pp_print_char ppf ')';
        Format.pp_close_box ppf ()
    | Out.Package (id, constraints) ->
        let first = ref true in
        let constraint_ ppf (name, t) =
          let sep =
            if !first then (
              first := false;
              "with")
            else "and"
          in
          Fmt.pf ppf " %s type %s = %a" sep name out t
        in
        Fmt.pf ppf "@[<1>(module %s%a)@]" id
          (fun ppf -> List.iter (constraint_ ppf))
          constraints

  and methods open_ ppf = function
    | [] -> if open_ then Fmt.pf ppf ".."
    | [ (s, t) ] ->
        Fmt.pf ppf "%s : %a" s out t;
        if open_ then Fmt.pf ppf ";@ ";
        methods open_ ppf []
    | (s, t) :: l -> Fmt.pf ppf "%s : %a;@ %a" s out t (methods open_) l

  and tag ppf (l, conjunction, args) =
    let of_ ppf =
      if conjunction then Fmt.pf ppf " of@ &@ "
      else if args <> [] then Fmt.pf ppf " of@ "
    in
    Fmt.pf ppf "@[<hv 2>`%s%t%a@]" l of_ (typlist out " &") args

  and typargs ppf = function
    | [] -> ()
    | [ t ] ->
        simple ppf t;
        Format.pp_print_space ppf ()
    | l ->
        Format.pp_open_box ppf 1;
        Format.pp_print_char ppf '(';
        typlist out "," ppf l;
        Format.pp_print_char ppf ')';
        Format.pp_close_box ppf ();
        Format.pp_print_space ppf ()

  let pp ppf t = out ppf (out_type t)
end

(* {2 Item} *)

module Doc = struct
  type t = Doc_comments.comment

  let text (t : t) = t.text
  let loc (t : t) = t.loc
  let offset (t : t) = t.offset
end

module Item = struct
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

  (* The doc comments come from a parse of the source, which a rule that reads
     no doc comment does not pay for. *)
  type t = {
    item : file_item;
    filename : string;
    docstrings : unit -> Doc_comments.t;
  }

  let kind_of_item : file_item_kind -> kind = function
    | Value -> Value
    | Type -> Type
    | Module -> Module
    | Module_type -> Module_type
    | Class -> Class
    | Class_type -> Class_type
    | Constructor -> Constructor
    | Exception -> Exception
    | Extension -> Extension
    | Field -> Field
    | Method -> Method
    | Instance_variable -> Instance_variable

  let name (t : t) = t.item.name
  let kind (t : t) = kind_of_item t.item.kind
  let equal_kind (a : kind) (b : kind) = a = b
  let deprecated (t : t) = t.item.deprecated
  let loc (t : t) = loc_of_span ~filename:t.filename t.item.place.span

  (* The declaration's own byte range is the key: the parse and the facts come
     from the same bytes, so the parser and the typechecker record the same
     span for it. *)
  let doc (t : t) =
    Doc_comments.find (t.docstrings ()) ~start:t.item.place.start_offset
      ~stop:t.item.place.end_offset

  let derives (t : t) name = List.mem name t.item.deriving
  let type_sig (t : t) = t.item.type_

  (* A typed item reads its labels off its type rather than keep them twice. *)
  let arg_labels (t : t) =
    match t.item.type_ with
    | None -> t.item.arg_labels
    | Some ty ->
        let rec walk visiting (ty : shape) =
          if List.memq ty visiting then []
          else
            match ty.desc with
            | Arrow (label, _, rest) -> label :: walk (ty :: visiting) rest
            | _ -> []
        in
        walk [] ty

  let is_mutable_field (t : t) = t.item.mutable_field

  let children (t : t) =
    List.map
      (fun item -> { item; filename = t.filename; docstrings = t.docstrings })
      t.item.children
end

(* {2 Reference} *)

module Reference = struct
  type t = reference

  let name = reference_name

  let loc = function
    | Unplaced _ -> None
    | Placed { file; start_line; start_col; end_line; end_col; _ } ->
        Some (Loc.v ~file ~start_line ~start_col ~end_line ~end_col)

  let base e = Name.base (name e)
  let prefix e = Name.prefix (name e)
  let matches_path e path = Name.equals_path (name e) path
end

(* {2 Value_sig} *)

module Value_sig = struct
  type t = Refs.value_sig

  let name (v : t) = v.name
  let loc (v : t) = v.location
  let type_path (v : t) = v.type_path
end

(* {2 Call} *)

module Call = struct
  type arg = { callee : Refs.name option; span : span; filename : string }
  type t = { callee : Refs.name; args : arg list; loc : Loc.t }

  let callee t = t.callee
  let args t = t.args
  let loc t = t.loc

  module Arg = struct
    let loc a = loc_of_span ~filename:a.filename a.span

    let is_call (a : arg) ~path =
      match a.callee with
      | None -> false
      | Some name -> Name.equals_path name path
  end
end

(* {2 Message_match} *)

module Binding = struct
  type t = { name : string; loc : Loc.t }

  let name t = t.name
  let loc t = t.loc
end

module Message_match = struct
  type t = { type_path : Refs.name; loc : Loc.t }

  let type_path t = t.type_path
  let loc t = t.loc
end

(* {2 Top-level accessors} *)

let view_items t items =
  let docstrings () = fst (force t t.parsed) in
  List.map (fun item -> { Item.item; filename = t.filename; docstrings }) items

let items t = view_items t (snd (force t t.parsed))
let typed_items t = view_items t (force t t.typed_items)

let rec flatten_items items =
  List.concat_map (fun item -> item :: flatten_items (Item.children item)) items

let all_items t = flatten_items (items t)
let typed_all_items t = flatten_items (typed_items t)

let value_items t =
  List.filter (fun item -> Item.kind item = Item.Value) (all_items t)

let outline_refs t = force t t.reference_outline
let outline_identifiers t = Array.to_list (outline_refs t).identifiers
let outline_patterns t = Array.to_list (outline_refs t).patterns
let outline_variants t = Array.to_list (outline_refs t).variants

let outline_variant_definitions t =
  Array.to_list (force t t.reference_outline).variant_definitions

let outline_modules t = Array.to_list (outline_refs t).modules

let outline_module_definitions t =
  Array.to_list (force t t.reference_outline).module_definitions

let outline_types t = Array.to_list (outline_refs t).types

let outline_type_definitions t =
  Array.to_list (force t t.reference_outline).type_definitions

let outline_exceptions t = Array.to_list (outline_refs t).exceptions
let outline_values t = Array.to_list (outline_refs t).values

let resolved_identifiers t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.identifiers)
    (force t t.resolved)

let resolved_patterns t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.patterns)
    (force t t.resolved)

let resolved_variants t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.variants)
    (force t t.resolved)

let resolved_modules t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.modules)
    (force t t.resolved)

let resolved_types t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.types)
    (force t t.resolved)

let resolved_exceptions t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.exceptions)
    (force t t.resolved)

let resolved_values t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.values)
    (force t t.resolved)

let resolved_signatures t =
  Option.map
    (fun (d : collected_refs) -> Array.to_list d.value_sigs)
    (force t t.resolved)

let referenced_module_names t = force t t.module_names

let iter_applications t f =
  force t t.applications
  |> Array.iter (fun { callee; span; args } ->
      let loc = loc_of_span ~filename:t.filename span in
      let args =
        let arg (arg : application_arg) : Call.arg =
          { callee = arg.callee; span = arg.span; filename = t.filename }
        in
        List.map arg args
      in
      let call = { Call.callee; args; loc } in
      f call)

let iter_asserts t f =
  force t t.asserts
  |> Array.iter (fun span -> f (loc_of_span ~filename:t.filename span))

let iter_bindings t f =
  force t t.bindings
  |> Array.iter (fun ({ name; span } : binding_site) ->
      f { Binding.name; loc = loc_of_span ~filename:t.filename span })

let iter_message_matches t f =
  force t t.message_matches
  |> Array.iter (fun { type_path; span } ->
      f { Message_match.type_path; loc = loc_of_span ~filename:t.filename span })

let calls_path t path =
  let found = ref false in
  iter_applications t (fun call ->
      if Name.equals_path (Call.callee call) path then found := true);
  !found

let references_path t path =
  match resolved_identifiers t with
  | None -> false
  | Some refs -> List.exists (fun r -> Reference.matches_path r path) refs

let ends_with ~suffix path =
  let rec drop n xs =
    if n <= 0 then xs else match xs with [] -> [] | _ :: xs -> drop (n - 1) xs
  in
  let len = List.length path in
  let suffix_len = List.length suffix in
  len >= suffix_len && drop (len - suffix_len) path = suffix

let references_suffix t suffix =
  match resolved_identifiers t with
  | None -> false
  | Some refs ->
      List.exists
        (fun r ->
          let name = Reference.name r in
          ends_with ~suffix (Name.prefix name @ [ Name.base name ]))
        refs
