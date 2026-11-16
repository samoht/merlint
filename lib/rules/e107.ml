module F = Fact

type payload = { how : string }

(* The result type, as the compiler spells it: the predefined [result], or
   [Result.t], its alias in the standard library. *)
let is_result (ty : F.Type.t) =
  match ty.desc with
  | Constr (path, _) -> (
      match F.Path.name path with
      | "result" | "Stdlib.result" | "Result.t" | "Stdlib.Result.t" -> true
      | _ -> false)
  | _ -> false

(* [ignore x], with [x]: the type checker turns [x |> ignore] and
   [ignore @@ x] into this application. *)
let ignored (e : F.Expression.t) =
  match e.desc with
  | Apply ({ desc = Ident (path, _, _); _ }, [ (Nolabel, Some x) ])
    when F.Path.name path = "Stdlib.ignore" ->
      Some x
  | _ -> None

(* The binding a pattern makes of a value it discards: [_], or a name the
   underscore marks unused. *)
let discarding (p : F.Pattern.t) =
  match p.desc with
  | Any -> Some "_"
  | Var (id, _) ->
      let name = F.Ident.name id in
      if String.starts_with ~prefix:"_" name then Some name else None
  | _ -> None

let check ctx (unit : F.unit_facts) =
  let filename = Context.filename ctx in
  let found = ref [] in
  let add loc how =
    found := Issue.v ~loc:(Loc.of_fact ~filename loc) { how } :: !found
  in
  let expr w (e : F.Expression.t) =
    (match ignored e with
    | Some x when is_result x.type_ -> add e.loc "ignore"
    | _ -> ());
    Fact_iter.default.expr w e
  in
  let value_binding w (vb : F.Value_binding.t) =
    (match discarding vb.pattern with
    | Some name when is_result vb.expression.type_ ->
        add vb.loc (Fmt.str "let %s =" name)
    | _ -> ());
    Fact_iter.default.value_binding w vb
  in
  Fact_iter.tree { Fact_iter.default with expr; value_binding } unit.tree;
  List.rev !found

let pp ppf { how } =
  Fmt.pf ppf "A result is discarded by %s: its Error is dropped" how

let rule =
  Rule.v ~code:"E107" ~title:"Discarded result" ~category:Security_safety
    ~hint:
      "Discarding a result with ignore or a wildcard binding drops its Error: \
       the failure it reports is lost and the program goes on as if the call \
       had succeeded. Handle the Error, return it, or raise it. Where both \
       outcomes are acceptable, as in a fuzz test that only asks a parser not \
       to raise, say so with a match that names both: [match f x with Ok _ | \
       Error _ -> ()]."
    ~examples:
      [ Example.bad Examples.E107.bad_ml; Example.good Examples.E107.good_ml ]
    ~pp (Rule.Facts check)
