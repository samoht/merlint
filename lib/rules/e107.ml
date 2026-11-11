module T = Ocaml_typing.Typedtree
module Types = Ocaml_typing.Types
module Path = Ocaml_typing.Path

type payload = { how : string }

(* The result type, as the compiler spells it: the predefined [result], or
   [Result.t], its alias in the standard library. *)
let is_result ty =
  match Types.get_desc ty with
  | Types.Tconstr (path, _, _) -> (
      match Path.name path with
      | "result" | "Stdlib.result" | "Result.t" | "Stdlib.Result.t" -> true
      | _ -> false)
  | _ -> false

(* [ignore x], with [x]: the type checker turns [x |> ignore] and
   [ignore @@ x] into this application. *)
let ignored (e : T.expression) =
  match e.exp_desc with
  | Texp_apply ({ exp_desc = Texp_ident (path, _, _); _ }, [ (Nolabel, Arg x) ])
    when Path.name path = "Stdlib.ignore" ->
      Some x
  | _ -> None

(* The binding a pattern makes of a value it discards: [_], or a name the
   underscore marks unused. *)
let discarding (p : T.pattern) =
  match p.pat_desc with
  | Tpat_any -> Some "_"
  | Tpat_var (id, _, _) ->
      let name = Ocaml_typing.Ident.name id in
      if String.starts_with ~prefix:"_" name then Some name else None
  | _ -> None

type state = { filename : string; mutable found : payload Issue.t list }

let add st loc how =
  let loc = Loc.of_typed ~filename:st.filename loc in
  st.found <- Issue.v ~loc { how } :: st.found

let expr st (e : T.expression) =
  match ignored e with
  | Some x when is_result x.exp_type -> add st e.exp_loc "ignore"
  | _ -> ()

let value_binding st (vb : T.value_binding) =
  match discarding vb.vb_pat with
  | Some name when is_result vb.vb_expr.exp_type ->
      add st vb.vb_loc (Fmt.str "let %s =" name)
  | _ -> ()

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
    ~pp
    (Rule.pass ~expr ~value_binding
       ~init:(fun ctx -> { filename = Context.filename ctx; found = [] })
       ~finish:(fun _ st -> List.rev st.found)
       ())
