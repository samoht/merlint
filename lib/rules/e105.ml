open Examples
(** E105: Catch-all Exception Handler *)

module T = Ocaml_typing.Typedtree
module Ident = Ocaml_typing.Ident
module Tast_iterator = Ocaml_typing.Tast_iterator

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
    ("raise", 0);
    ("raise_notrace", 0);
    ("raise_with_backtrace", 0);
    ("reraise_with_context", 0);
    ("discontinue", 1);
    ("discontinue_with", 1);
    ("discontinue_with_backtrace", 1);
  ]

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

(* [reraises id body] holds when [body] raises the exception bound to [id],
   directly or through a variable that a match on it binds. *)
let reraises id (body : T.expression) =
  let ids = ref [ id ] in
  let found = ref false in
  let iter =
    {
      Tast_iterator.default_iterator with
      expr =
        (fun this e ->
          (match e.exp_desc with
          | Texp_match (scrutinee, cases, _, _) when is_one_of !ids scrutinee ->
              List.iter
                (fun (c : T.computation T.case) ->
                  ids := value_binders c.c_lhs @ !ids)
                cases
          | Texp_apply ({ exp_desc = Texp_ident (path, _, _); _ }, args) -> (
              match List.assoc_opt (Ocaml_typing.Path.last path) raisers with
              | None -> ()
              | Some n -> (
                  match List.nth_opt (Query.Expr.positional_args args) n with
                  | Some raised when is_one_of !ids raised -> found := true
                  | _ -> ()))
          | _ -> ());
          Tast_iterator.default_iterator.expr this e);
    }
  in
  iter.expr iter body;
  !found

(* An unguarded arm that matches every exception and does not re-raise it. *)
let swallows binder (case : _ T.case) =
  Option.is_none case.c_guard
  &&
  match binder with
  | None -> false
  | Some None -> true
  | Some (Some id) -> not (reraises id case.c_rhs)

type state = { filename : string; issues : unit Issue.t list ref }

let report state loc =
  state.issues :=
    Issue.v ~loc:(Loc.of_typed ~filename:state.filename loc) ()
    :: !(state.issues)

let visit_expr state (expr : T.expression) =
  match expr.exp_desc with
  | Texp_try (_, cases, _) ->
      List.iter
        (fun (case : T.value T.case) ->
          if swallows (catch_all case.c_lhs) case then
            report state case.c_lhs.pat_loc)
        cases
  | Texp_match (_, cases, _, _) ->
      List.iter
        (fun (case : T.computation T.case) ->
          if swallows (catch_all_exception case.c_lhs) case then
            report state case.c_lhs.pat_loc)
        cases
  | _ -> ()

let init ctx = { filename = Context.filename ctx; issues = ref [] }
let finish _ state = List.rev !(state.issues)

let pp ppf () =
  Fmt.pf ppf
    "Catch-all exception handler found. This can hide unexpected errors."

let rule =
  Rule.v ~code:"E105" ~title:"Catch-all Exception Handler"
    ~category:Security_safety
    ~hint:
      "A handler that matches every exception (with _, with e, | exception _, \
       | exception e) and does not re-raise it also catches \
       Eio.Cancel.Cancelled and program defects such as Not_found or \
       Invalid_argument: a cancelled fiber carries on with a made-up answer \
       and a bug reads as an ordinary failure. Match the exceptions the call \
       can raise, such as Eio.Io (Eio.Fs.E (Not_found _), _) or \
       Unix.Unix_error (ENOENT, _, _), and let the rest propagate. Clean up \
       with Fun.protect ~finally or Switch.on_release, or re-raise the bound \
       exception with Printexc.raise_with_backtrace."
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
