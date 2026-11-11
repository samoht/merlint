module T = Ocaml_typing.Typedtree

type payload = { suggested : string }

(** Outer applications already covered by a more specific rule with a dedicated
    [Fmt.X] helper. Skip them here so the user sees only the specialized hint,
    not also the generic [Fmt.kstr] one. *)
let handled_by_specialized_rule path =
  match List.rev path with
  | "failwith" :: _ | "invalid_arg" :: _ -> true
  | _ -> path = [ "Alcotest"; "fail" ]

(** [|>] threads a value left-to-right: [x |> Fmt.str "..." args] is a natural
    pipeline, and the [Fmt.kstr g "..." args x] rewrite would reverse the data
    flow. Skip pipe applications. ([@@] is precedence sugar for direct
    application and stays flagged.) *)
let is_pipe_operator path = path = [ "|>" ]

(** [true] when [name] is an OCaml operator identifier -- same first-character
    classification the lexer / [Pprintast.is_infix] use, plus the named infix
    operators ([mod], [land], [lor], [lxor], [lsl], [lsr], [asr], [or]). *)
let is_operator_name name =
  match name with
  | "" -> false
  | "mod" | "land" | "lor" | "lxor" | "lsl" | "lsr" | "asr" | "or" | "&" -> true
  | _ -> (
      match name.[0] with
      | '!' | '$' | '%' | '&' | '*' | '+' | '-' | '.' | '/' | ':' | '<' | '='
      | '>' | '?' | '@' | '^' | '|' | '~' ->
          true
      | _ -> false)

(** Infix operators take their formatted string as the second positional
    argument, not as a continuation. Rewriting [cmd % Fmt.str "..."] as
    [Fmt.kstr (%) "..."] does not typecheck because [(%)] expects its first
    argument before the string, while [Fmt.kstr] only feeds the string. Skip
    operator applications -- the user can still hoist [Fmt.str] into a [let] if
    they want to avoid the allocation.

    The OCaml AST has no explicit "infix" flag; operator-ness is inferred from
    the identifier's character class. Qualified forms ([Bos.Cmd.( % )]) flatten
    to a path whose last segment is the operator, so look at the last component.
*)
let is_operator path =
  match List.rev path with last :: _ -> is_operator_name last | [] -> false

(** The output functions with a dedicated [Fmt] form: the call that takes the
    format, and the suffix the format needs so that the output is flushed where
    the original wrote at once. *)
type output = Buffer | Print of string

let output_helper path =
  let path = match path with "Stdlib" :: rest -> rest | rest -> rest in
  match path with
  | [ "Buffer"; "add_string" ] -> Some (Buffer, "@?")
  | [ "print_endline" ] -> Some (Print "Fmt.pr", "@.")
  | [ "print_string" ] -> Some (Print "Fmt.pr", "")
  | [ "prerr_endline" ] -> Some (Print "Fmt.epr", "@.")
  | [ "prerr_string" ] -> Some (Print "Fmt.epr", "")
  | _ -> None

(** Helper that matches the outer's purpose: [Buffer.add_string] writes into a
    buffer, so the right rewrite uses [Fmt.pf (Fmt.with_buffer buf)];
    [print_endline] writes to [stdout] with a newline, so [Fmt.pr "...@."]; etc.
    Everything else falls back to [Fmt.kstr], which threads the formatted string
    through any continuation. *)
let suggestion_for_apply path =
  match output_helper path with
  | Some (Buffer, _) ->
      "Fmt.pf (Fmt.with_buffer buf) \"...\" (hoist the formatter outside hot \
       loops)"
  | Some (Print call, suffix) -> Fmt.str "%s \"...%s\"" call suffix
  | None -> Fmt.str "Fmt.kstr %s \"...\"" (String.concat "." path)

let suggestion_for_construct path =
  match List.rev path with
  | last :: _ -> Fmt.str "Fmt.kstr (fun s -> %s s) \"...\"" last
  | [] -> "Fmt.kstr (fun s -> _ s) \"...\""

(* A partially applied format is a function passed to a mapper, not a string
   passed to a continuation. [Fmt.str]'s result is a string when the
   application's type is its format's result type, whichever abbreviation
   ([String.t], a local alias) the context gave it, or, for a format that is
   not a literal and so does not tie its arguments to its result, when that type
   is [string] itself. Expanding an abbreviation instead would read interfaces
   through [Load_path], which merlin's compiler refuses outside
   [Local_store.with_store]. *)
let is_formatted_string (expr : T.expression) =
  Query.Expr.calls expr [ "Fmt"; "str" ]
  &&
  match Query.Expr.application expr with
  | _, format :: _ -> (
      Query.Expr.applies_format ~format expr
      ||
      match Ocaml_typing.Types.get_desc expr.exp_type with
      | Tconstr (path, [], _) ->
          Ocaml_typing.Path.same path Ocaml_typing.Predef.path_string
      | _ -> false)
  | _, [] -> false

let is_unary_fmt_str_arg args =
  match args with [ arg ] -> is_formatted_string arg | _ -> false

let is_explicit_output_helper path = Option.is_some (output_helper path)

(** The type-checker lowers [arg |> fn] to [fn arg], but preserves source
    locations: the argument still precedes the callee. *)
let is_piped_into (fn : T.expression) args =
  List.exists
    (fun (arg : T.expression) ->
      arg.exp_loc.loc_start.pos_cnum < fn.exp_loc.loc_start.pos_cnum)
    args

type state = {
  filename : string;
  file : Fpath.t;
  source : string Lazy.t;
  issues : payload Issue.t list ref;
}

let ( let* ) = Option.bind

(* The rewrite is built from the source text the typed tree's locations
   delimit, so a qualified name or a parenthesised argument is kept as written.
*)
let slice source ~start ~stop =
  if start < 0 || stop < start || stop > String.length source then None
  else Some (String.sub source start (stop - start))

let text source (e : T.expression) =
  slice source ~start:e.exp_loc.loc_start.pos_cnum
    ~stop:e.exp_loc.loc_end.pos_cnum

(* [fn args] when every argument is positional and given. *)
let plain_application (e : T.expression) =
  match e.exp_desc with
  | Texp_apply (fn, args) ->
      let given = function
        | Ocaml_parsing.Asttypes.Nolabel, T.Arg (e : T.expression) -> Some e
        | _ -> None
      in
      let exprs = List.filter_map given args in
      if List.length exprs = List.length args then Some (fn, exprs) else None
  | _ -> None

(* [suffix] goes inside a literal format; a format that is not a literal
   cannot take one. *)
let with_suffix suffix format =
  let n = String.length format in
  if suffix = "" then Some format
  else if n >= 2 && format.[0] = '"' && format.[n - 1] = '"' then
    Some (String.sub format 0 (n - 1) ^ suffix ^ "\"")
  else None

(* [call FORMAT ARGS] from [Fmt.str FORMAT ARGS], with [suffix] in the
   format. *)
let format_call source ~call ~suffix (str : T.expression) =
  match plain_application str with
  | Some (_, (format :: _ as args)) ->
      let last = List.nth args (List.length args - 1) in
      let* format_text = text source format in
      let* format_text = with_suffix suffix format_text in
      let* rest =
        slice source ~start:format.exp_loc.loc_end.pos_cnum
          ~stop:last.exp_loc.loc_end.pos_cnum
      in
      Some (call ^ " " ^ format_text ^ rest)
  | _ -> None

(* The edit replacing the source from [start] to the end of [str]. *)
let edit state ~start (str : T.expression) replacement =
  let stop = str.exp_loc.loc_end.pos_cnum in
  match replacement with
  | Some text when start <= stop ->
      [ Edit.v ~file:state.file ~start ~stop text ]
  | _ -> []

let apply_edit state path (expr : T.expression) =
  let source = Lazy.force state.source in
  match plain_application expr with
  | Some (fn, args) -> (
      let replacement =
        match (output_helper path, args) with
        | Some (Buffer, suffix), [ buf; str ] ->
            let* buf = text source buf in
            format_call source
              ~call:(Fmt.str "Fmt.pf (Fmt.with_buffer %s)" buf)
              ~suffix str
        | Some (Print call, suffix), [ str ] ->
            format_call source ~call ~suffix str
        | None, [ str ] ->
            let* fn_text = text source fn in
            format_call source ~call:("Fmt.kstr " ^ fn_text) ~suffix:"" str
        | _ -> None
      in
      match List.rev args with
      | str :: _ ->
          edit state ~start:fn.exp_loc.loc_start.pos_cnum str replacement
      | [] -> [])
  | None -> []

let construct_edit state (lid : _ Ocaml_parsing.Location.loc) str =
  let source = Lazy.force state.source in
  let start = lid.loc.loc_start.pos_cnum in
  edit state ~start str
    (let* constructor = slice source ~start ~stop:lid.loc.loc_end.pos_cnum in
     format_call source
       ~call:(Fmt.str "Fmt.kstr (fun s -> %s s)" constructor)
       ~suffix:"" str)

let visit_expr state (expr : T.expression) =
  let flag ?(edits = []) suggested =
    state.issues :=
      Issue.v
        ~loc:(Loc.of_typed ~filename:state.filename expr.T.exp_loc)
        ~edits { suggested }
      :: !(state.issues)
  in
  match expr.exp_desc with
  | Texp_apply _ -> (
      let fn, args = Query.Expr.application expr in
      match Query.Expr.callee_parts fn with
      | Some path
        when (not (handled_by_specialized_rule path))
             && (not (is_pipe_operator path))
             && not (is_operator path) ->
          let rewriteable =
            if is_explicit_output_helper path then
              match List.rev args with
              | arg :: _ -> is_formatted_string arg
              | [] -> false
            else is_unary_fmt_str_arg args
          in
          if rewriteable && not (is_piped_into fn args) then
            flag ~edits:(apply_edit state path expr) (suggestion_for_apply path)
      | _ -> ())
  | Texp_construct (lid, _, [ arg ])
    when (not lid.loc.loc_ghost) && is_formatted_string arg ->
      flag
        ~edits:(construct_edit state lid arg)
        (suggestion_for_construct (Query.Longident.parts lid.txt))
  | _ -> ()

let init ctx =
  {
    filename = Context.filename ctx;
    file = Project_index.Path.fpath (Context.file_path ctx);
    source = lazy (Context.content ctx);
    issues = ref [];
  }

let finish _ state = List.rev !(state.issues)

let pp ppf { suggested } =
  Fmt.pf ppf "Wrap with [%s] instead of [... (Fmt.str ...)]" suggested

let rule =
  Rule.v ~code:"E217" ~title:"Prefer the matching Fmt helper over (Fmt.str ...)"
    ~category:Style_modernization
    ~hint:
      "Most calls of the shape [<f> (Fmt.str ...)] have a direct [Fmt.X] \
       equivalent that avoids the intermediate [Fmt.str] string allocation and \
       reads better:\n\
      \  - [Buffer.add_string buf (Fmt.str ...)] -> [Fmt.pf (Fmt.with_buffer \
       buf) \"...\"]\n\
      \    (hoist the formatter outside any hot loop to avoid re-allocating);\n\
      \  - [print_endline (Fmt.str ...)] -> [Fmt.pr \"...@.\"];\n\
      \  - [print_string (Fmt.str ...)] -> [Fmt.pr \"...\"];\n\
      \  - [prerr_endline (Fmt.str ...)] -> [Fmt.epr \"...@.\"];\n\
      \  - [prerr_string (Fmt.str ...)] -> [Fmt.epr \"...\"];\n\
      \  - [Error (... formatted with Fmt.str ...)] -> [Fmt.kstr (fun e -> \
       Error e) \"...\"], or a one-shot [error_msgf] helper in the package;\n\
      \  - any other [<f> (Fmt.str ...)] -> [Fmt.kstr <f> \"...\"].\n\
       Specialised cases for [failwith], [invalid_arg], [Alcotest.fail], and \
       bare [fail] are handled by E215, E216, and E616 respectively."
    ~examples:
      [
        {
          is_good = false;
          code =
            {|let parse s =
  if s = "" then Fmt.kstr (fun e -> Error e) "empty input"
  else Ok s

let log_event buf ev =
  Buffer.add_string buf (Fmt.str "[%s] %s\n" ev.kind ev.message)

let trace n = print_endline (Fmt.str "n=%d" n)|};
        };
        {
          is_good = true;
          code =
            {|let parse s =
  if s = "" then Fmt.kstr (fun e -> Error e) "empty input"
  else Ok s

let log_event buf ev =
  Fmt.bprintf buf "[%s] %s\n" ev.kind ev.message

let trace n = Fmt.pr "n=%d@." n|};
        };
      ]
    ~pp
    (Rule.pass ~init ~expr:visit_expr ~finish ())
