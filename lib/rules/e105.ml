open Examples
(** E105: Catch-all Exception Handler *)

module T = Ocaml_typing.Typedtree
module Ident = Ocaml_typing.Ident

(* [catch_all p] is [Some binder] when [p] matches every value: [_] binds
   nothing ([Some None]), a variable or an alias binds its identifier. *)
let rec catch_all (p : T.pattern) =
  match p.pat_desc with
  | Tpat_any -> Some None
  | Tpat_var (id, _, _) -> Some (Some id)
  | Tpat_alias (inner, id, _, _, _) ->
      Option.map (fun _ -> Some id) (catch_all inner)
  | Tpat_or (a, b, _) -> (
      match catch_all a with Some _ as r -> r | None -> catch_all b)
  | _ -> None

let rec catch_all_exception : T.computation T.general_pattern -> _ =
 fun p ->
  match p.pat_desc with
  | Tpat_exception inner -> catch_all inner
  | Tpat_or (a, b, _) -> (
      match catch_all_exception a with
      | Some _ as r -> r
      | None -> catch_all_exception b)
  | _ -> None

(* Each function that raises one of its arguments, with the position of that
   argument among the positional ones. [discontinue k e] raises [e] where the
   effect [k] continues was performed. *)
let raisers =
  [
    ("raise", (0, 1, None));
    ("raise_notrace", (0, 1, None));
    ("Printexc.raise_with_backtrace", (0, 2, None));
    ("Eio.Exn.reraise_with_context", (0, 3, Some 2));
    ("Effect.Deep.discontinue", (1, 2, None));
    ("Effect.Deep.discontinue_with_backtrace", (1, 3, None));
    ("Effect.Shallow.discontinue_with", (1, 3, None));
    ("Effect.Shallow.discontinue_with_backtrace", (1, 4, None));
  ]

let resolved_name path =
  if not (Ident.persistent (Ocaml_typing.Path.head path)) then None
  else
    let name = Ocaml_typing.Path.name path in
    let name =
      match Astring.String.cut ~sep:"Stdlib." name with
      | Some ("", rest) -> rest
      | _ -> name
    in
    Some name

(* Includes and explicit external declarations keep the compiler primitive
   identity even when a value's path no longer names Stdlib. An ordinary
   function with the same name carries no such proof. *)
let raiser path (value : Ocaml_typing.Types.value_description) =
  match value.val_kind with
  | Val_prim primitive
    when primitive.prim_arity = 1
         && List.mem primitive.prim_name
              [ "%raise"; "%reraise"; "%raise_notrace" ] ->
      Some (0, 1, None)
  | Val_prim primitive
    when primitive.prim_arity = 2
         && String.equal primitive.prim_name "%raise_with_backtrace" ->
      Some (0, 2, None)
  | _ ->
      Option.bind (resolved_name path) (fun name -> List.assoc_opt name raisers)

let is_one_of ids (e : T.expression) =
  match e.exp_desc with
  | Texp_ident (Pident id, _, _) -> List.exists (Ident.same id) ids
  | _ -> false

let rec binders (p : T.pattern) =
  match p.pat_desc with
  | Tpat_var (id, _, _) -> [ id ]
  | Tpat_alias (inner, id, _, _, _) -> id :: binders inner
  | Tpat_or (a, b, _) -> binders a @ binders b
  | _ -> []

let rec value_binders : T.computation T.general_pattern -> _ =
 fun p ->
  match p.pat_desc with
  | Tpat_value v -> binders (v :> T.pattern)
  | Tpat_or (a, b, _) -> value_binders a @ value_binders b
  | _ -> []

(* Aliases carry the exception only when their whole right-hand side names
   it. Constructor payloads and rebound variables are different values. *)
let aliases ids bindings =
  List.concat_map
    (fun (binding : T.value_binding) ->
      if is_one_of ids binding.vb_expr then binders binding.vb_pat else [])
    bindings
  @ ids

(* A format6's final parameter is the return type after all format arguments.
   The application's result must be that type node, even when that result is
   itself a function type. Merely checking the result's shape is insufficient. *)
let format_result (format : T.expression) =
  match Ocaml_typing.Types.get_desc format.exp_type with
  | Tconstr (path, parameters, _) -> (
      match (resolved_name path, parameters) with
      | Some "format4", [ _; _; _; result ] -> Some result
      | ( Some ("format6" | "CamlinternalFormatBasics.format6"),
          [ _; _; _; _; _; result ] ) ->
          Some result
      | _ -> None)
  | _ -> None

let format_applied (body : T.expression) positional index =
  match List.nth_opt positional index with
  | None -> false
  | Some format -> (
      match format_result format with
      | Some result ->
          Int.equal
            (Ocaml_typing.Types.get_id result)
            (Ocaml_typing.Types.get_id body.exp_type)
      | None -> false)

let raised_argument ids path value args body =
  match raiser path value with
  | None -> false
  | Some (n, arity, format) -> (
      let positional = Query.Expr.positional_args args in
      List.length positional >= arity
      && (match format with
        | None -> true
        | Some index -> format_applied body positional index)
      &&
      match List.nth_opt positional n with
      | Some raised -> is_one_of ids raised
      | None -> false)

(* A constructor or tuple carries the same exception as typed data. A call
   that consumes it is not evidence that its result still contains it. *)
let rec transports ids (body : T.expression) =
  is_one_of ids body
  ||
  match body.exp_desc with
  | Texp_construct (_, _, args) -> List.exists (transports ids) args
  | Texp_tuple fields -> List.exists (fun (_, e) -> transports ids e) fields
  | _ -> false

(* A formal callback delegates the choice to the caller. Its unique typed
   binder prevents a same-named local fallback from satisfying the contract. *)
let routes callbacks ids callee args =
  is_one_of callbacks callee
  && List.exists (is_one_of ids) (Query.Expr.positional_args args)

(* A returned value can transport the exception; a discarded intermediate
   must raise it. Delayed bodies are not paths through their creator. *)
let rec propagates ~returned callbacks ids (body : T.expression) =
  (returned && transports ids body)
  ||
  match body.exp_desc with
  | Texp_apply (({ exp_desc = Texp_ident (path, _, value); _ } as callee), args)
    ->
      raised_argument ids path value args body
      || (returned && routes callbacks ids callee args)
  | Texp_sequence (first, last) ->
      propagates ~returned:false callbacks ids first
      || propagates ~returned callbacks ids last
  | Texp_let (Nonrecursive, bindings, last) ->
      List.exists
        (fun (b : T.value_binding) ->
          propagates ~returned:false callbacks ids b.vb_expr)
        bindings
      || propagates ~returned callbacks (aliases ids bindings) last
  | Texp_ifthenelse (condition, yes, Some no) ->
      propagates ~returned:false callbacks ids condition
      || propagates ~returned callbacks ids yes
         && propagates ~returned callbacks ids no
  | Texp_match (scrutinee, cases, [], Total) ->
      propagates ~returned:false callbacks ids scrutinee
      || propagating_cases ~returned callbacks ids
           ~same:(is_one_of ids scrutinee) cases
  | Texp_open (_, last) -> propagates ~returned callbacks ids last
  | _ -> false

and propagating_cases ~returned callbacks ids ~same cases =
  cases <> []
  && List.for_all
       (fun (case : T.computation T.case) ->
         (* Matching the exception may handle explicitly named constructors;
            every generic/default path must still propagate it. *)
         let specific =
           match case.c_lhs.pat_desc with
           | Tpat_value p -> Option.is_none (catch_all (p :> T.pattern))
           | _ -> false
         in
         (same && specific)
         ||
         let ids = if same then value_binders case.c_lhs @ ids else ids in
         propagates ~returned callbacks ids case.c_rhs)
       cases

(* An unguarded arm that matches every exception without propagating it. *)
let swallows callbacks binder (case : _ T.case) =
  Option.is_none case.c_guard
  &&
  match binder with
  | None -> false
  | Some None -> true
  | Some (Some id) ->
      not (propagates ~returned:true callbacks [ id ] case.c_rhs)

type state = {
  filename : string;
  issues : unit Issue.t list ref;
  mutable callbacks : Ident.t list;
}

let report state loc =
  state.issues :=
    Issue.v ~loc:(Loc.of_typed ~filename:state.filename loc) ()
    :: !(state.issues)

let visit_expr state (expr : T.expression) =
  match expr.exp_desc with
  | Texp_function (params, _) ->
      List.iter
        (fun (param : T.function_param) ->
          match param.fp_kind with
          | Tparam_pat pattern ->
              state.callbacks <- binders pattern @ state.callbacks
          | Tparam_optional_default _ -> ())
        params
  | Texp_try (_, cases, _) ->
      List.iter
        (fun (case : T.value T.case) ->
          if swallows state.callbacks (catch_all case.c_lhs) case then
            report state case.c_lhs.pat_loc)
        cases
  | Texp_match (_, cases, _, _) ->
      List.iter
        (fun (case : T.computation T.case) ->
          if swallows state.callbacks (catch_all_exception case.c_lhs) case then
            report state case.c_lhs.pat_loc)
        cases
  | _ -> ()

let init ctx =
  { filename = Context.filename ctx; issues = ref []; callbacks = [] }

let finish _ state = List.rev !(state.issues)

let pp ppf () =
  Fmt.pf ppf
    "Catch-all exception handler found. This can hide unexpected errors."

let rule =
  Rule.v ~code:"E105" ~title:"Catch-all Exception Handler"
    ~category:Security_safety
    ~hint:
      "A handler that matches every exception (with _, with e, | exception _, \
       | exception e) and discards it also catches Eio.Cancel.Cancelled and \
       program defects such as Not_found or Invalid_argument: a cancelled \
       fiber carries on with a made-up answer and a bug reads as an ordinary \
       failure. Match the exceptions the call can raise, such as Eio.Io \
       (Eio.Fs.E (Not_found _), _) or Unix.Unix_error (ENOENT, _, _), and let \
       the rest propagate. Clean up with Fun.protect ~finally or \
       Switch.on_release, or re-raise the bound exception with \
       Printexc.raise_with_backtrace. Passing the original exception to a \
       formal handler or returning it as typed data makes the handling choice \
       explicit for the caller."
    ~examples:
      [
        Example.bad E105.broad_ml;
        Example.bad E105.match_bad_ml;
        Example.bad E105.var_bad_ml;
        Example.good E105.specific_ml;
        Example.good E105.named_good_ml;
        Example.good E105.reraise_good_ml;
        Example.good E105.with_logging_ml;
      ]
    ~pp
    (Rule.pass ~init ~expr:visit_expr ~finish ())
