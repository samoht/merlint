module F = Fact

type payload = { error_message : string; suggested_function : string }
(** Payload for error pattern issues *)

let issue ~loc error_message =
  Issue.v ~loc { error_message; suggested_function = "err_*" }

let is_fmt_str_call expr = Query.Expr.calls expr [ "Fmt"; "str" ]

let error_payload_message (arg : F.Expression.t) =
  if is_fmt_str_call arg then Some "Error applied to Fmt.str"
  else
    match arg.desc with
    | Variant ("Msg", Some msg) when is_fmt_str_call msg ->
        Some "Error (`Msg ...) applied to Fmt.str"
    | _ -> None

let error_constructor lid = Query.Longident.ends_with lid [ "Error" ]

let helper_range (vb : F.Value_binding.t) =
  match Query.Pattern.var_name vb.pattern with
  | Some name when String.starts_with ~prefix:"err_" name -> Some vb.loc
  | _ -> None

let loc_contains_line (loc : F.loc) line_num =
  line_num >= loc.start.line && line_num <= loc.stop.line

type state = {
  filename : string;
  error_helpers : F.loc list ref;
  issues : payload Issue.t list ref;
}

let visit_value_binding state vb =
  Option.iter
    (fun loc -> state.error_helpers := loc :: !(state.error_helpers))
    (helper_range vb)

let visit_expr state (expr : F.Expression.t) =
  let is_inside_error_helper line_num =
    List.exists
      (fun loc -> loc_contains_line loc line_num)
      !(state.error_helpers)
  in
  match expr.desc with
  | Construct (lid, _, [ arg ]) ->
      let line_num = expr.loc.start.line in
      if error_constructor lid.txt && not (is_inside_error_helper line_num) then
        Option.iter
          (fun error_message ->
            state.issues :=
              issue
                ~loc:(Loc.of_fact ~filename:state.filename expr.loc)
                error_message
              :: !(state.issues))
          (error_payload_message arg)
  | _ -> ()

let init ctx =
  { filename = Context.filename ctx; error_helpers = ref []; issues = ref [] }

let finish _ state = List.rev !(state.issues)

let pp ppf { error_message; suggested_function } =
  Fmt.pf ppf
    "Found '%s' pattern - consider using '%s' helper functions for consistent \
     error handling"
    error_message suggested_function

let rule =
  Rule.v ~code:"E340" ~title:"Error Pattern Detection"
    ~category:Style_modernization
    ~hint:
      "Using raw Error constructors with Fmt.str (including polymorphic \
       variants like `Msg) can lead to inconsistent error messages. Consider \
       creating error helper functions (prefixed with 'err_') that encapsulate \
       common error patterns and provide consistent formatting. Place these \
       error helpers at the top of the file to make it easier to see all the \
       different error cases in one place."
    ~examples:
      [ Example.bad Examples.E340.bad_ml; Example.good Examples.E340.good_ml ]
    ~pp
    (Rule.pass ~init ~value_binding:visit_value_binding ~expr:visit_expr ~finish
       ())
