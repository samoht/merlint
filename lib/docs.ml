(** Documentation style analysis and validation *)

type style_issue =
  | Missing_period
  | Bad_function_format
  | Bad_value_format
  | Bad_operator_format
  | Wrong_arg_count of { min : int; max : int; found : int }
  | Redundant_phrase of string

let is_top_level_arrow signature i depth =
  depth = 0
  && i + 1 < String.length signature
  && signature.[i] = '-'
  && signature.[i + 1] = '>'

let is_optional_arg arg =
  match String.trim arg with "" -> false | s -> s.[0] = '?'

let count_signature_args signature =
  let len = String.length signature in
  let rec scan args depth start i =
    if i >= len then List.rev args
    else if is_top_level_arrow signature i depth then
      let arg = String.sub signature start (i - start) in
      scan (arg :: args) depth (i + 2) (i + 2)
    else
      match signature.[i] with
      | '(' -> scan args (depth + 1) start (i + 1)
      | ')' -> scan args (max 0 (depth - 1)) start (i + 1)
      | _ -> scan args depth start (i + 1)
  in
  let args = scan [] 0 0 0 in
  let max = List.length args in
  let optional = List.filter is_optional_arg args |> List.length in
  (max - optional, max)

(* Split bracket content into top-level tokens, treating a string literal or
   any parenthesised, bracketed, or braced group as a single token. A doc's
   leading [name a b c] lists the function name followed by one token per
   argument, so spaces inside "a b", (x, y), or [a; b] must not split a
   token. *)
let top_level_tokens content =
  let len = String.length content in
  let buf = Buffer.create 16 in
  let tokens = ref [] in
  let flush () =
    if Buffer.length buf > 0 then begin
      tokens := Buffer.contents buf :: !tokens;
      Buffer.clear buf
    end
  in
  let rec walk i depth in_string =
    if i >= len then flush ()
    else
      let c = content.[i] in
      if in_string then begin
        Buffer.add_char buf c;
        if c = '\\' && i + 1 < len then begin
          Buffer.add_char buf content.[i + 1];
          walk (i + 2) depth true
        end
        else walk (i + 1) depth (c <> '"')
      end
      else
        match c with
        | '"' ->
            Buffer.add_char buf c;
            walk (i + 1) depth true
        | '(' | '[' | '{' ->
            Buffer.add_char buf c;
            walk (i + 1) (depth + 1) false
        | ')' | ']' | '}' ->
            Buffer.add_char buf c;
            walk (i + 1) (max 0 (depth - 1)) false
        | ' ' when depth = 0 ->
            flush ();
            walk (i + 1) depth false
        | _ ->
            Buffer.add_char buf c;
            walk (i + 1) depth false
  in
  walk 0 0 false;
  List.rev !tokens

let initial_bracket_content doc =
  let doc = String.trim doc in
  let len = String.length doc in
  if len = 0 || doc.[0] <> '[' then None
  else
    (* Find the ']' that closes the leading '[', honouring nested brackets and
       string literals rather than stopping at the first ']'. *)
    let rec find i depth in_string =
      if i >= len then None
      else
        let c = doc.[i] in
        if in_string then
          if c = '\\' then find (i + 2) depth in_string
          else find (i + 1) depth (c <> '"')
        else
          match c with
          | '"' -> find (i + 1) depth true
          | '[' -> find (i + 1) (depth + 1) false
          | ']' ->
              if depth <= 1 then Some (String.sub doc 1 (i - 1))
              else find (i + 1) (depth - 1) false
          | _ -> find (i + 1) depth false
    in
    find 0 0 false

let is_value_name s =
  let is_ident_char = function
    | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true
    | _ -> false
  in
  String.length s > 0
  &&
  match s.[0] with
  | 'a' .. 'z' | '_' -> String.for_all is_ident_char s
  | _ -> false

let check_operator_bracket ~name ~doc issues =
  let op_prefix =
    if String.length name > 0 && name.[0] = '.' then
      let stop =
        match String.index_opt name '{' with
        | Some i -> i
        | None -> String.length name
      in
      String.sub name 0 stop
    else name
  in
  let infix_pattern =
    Re.compile
      (Re.seq [ Re.str "["; Re.rep1 Re.alnum; Re.space; Re.str op_prefix ])
  in
  if not (Re.execp infix_pattern doc) then
    issues := Bad_operator_format :: !issues

let check_function_bracket ~name ~signature ~bracket_content issues =
  let parts = top_level_tokens bracket_content in
  let doc_name, found_args =
    match parts with [] -> ("", 0) | hd :: args -> (hd, List.length args)
  in
  if doc_name <> name then issues := Bad_function_format :: !issues;
  if found_args > 0 then
    let min_args, max_args = count_signature_args signature in
    if found_args < min_args || found_args > max_args then
      issues :=
        Wrong_arg_count { min = min_args; max = max_args; found = found_args }
        :: !issues

let check_bracket_format ~name ~signature ~is_operator ~doc issues =
  match initial_bracket_content doc with
  | Some bracket_content ->
      if is_operator then check_operator_bracket ~name ~doc issues
      else check_function_bracket ~name ~signature ~bracket_content issues
  | None -> ()

(* Odoc elements that carry their own punctuation: a code block, a verbatim
   block, raw markup, a list or a table. A doc whose last element is one of
   these closes on its delimiter and the sentence period sits inside it. An
   inline element ({b ...}, {e ...}, {!ref}) is part of the prose and the
   period is still due after it. *)
let is_block_tag = function
  | "[" | "v" | "%" | "ul" | "ol" | "table" | "math" -> true
  | _ -> false

let is_tag_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' -> true
  | _ -> false

let tag_at doc i =
  let len = String.length doc in
  let rec last j = if j < len && is_tag_char doc.[j] then last (j + 1) else j in
  String.sub doc i (last i - i)

let past doc start pattern =
  let len = String.length doc and plen = String.length pattern in
  let rec loop i =
    if i + plen > len then len
    else if String.sub doc i plen = pattern then i + plen
    else loop (i + 1)
  in
  loop start

(* [i] indexes the opening '['. Braces inside a code span are literal text. *)
let past_code_span doc i =
  let len = String.length doc in
  let rec loop j depth =
    if j >= len then len
    else
      match doc.[j] with
      | '\\' -> loop (j + 2) depth
      | '[' -> loop (j + 1) (depth + 1)
      | ']' -> if depth <= 1 then j + 1 else loop (j + 1) (depth - 1)
      | _ -> loop (j + 1) depth
  in
  loop i 0

type step =
  | Whole of string * int  (** an element read in one go, and what follows it *)
  | Enter of string * int
  | Leave of int
  | Plain of int

let step doc i =
  let len = String.length doc in
  if doc.[i] = '\\' then Plain (i + 2)
  else if doc.[i] = '[' then Plain (past_code_span doc i)
  else if doc.[i] = '}' then Leave (i + 1)
  else if doc.[i] <> '{' || i + 1 >= len then Plain (i + 1)
  else
    match doc.[i + 1] with
    | '[' | '@' -> Whole ("[", past doc (i + 2) "]}")
    | 'v' -> Whole ("v", past doc (i + 2) "v}")
    | '%' -> Whole ("%", past doc (i + 2) "%}")
    | _ ->
        let tag = tag_at doc (i + 1) in
        Enter (tag, i + 1 + String.length tag)

(* The tag of the element that closes last in [doc], with the offset just past
   its closing delimiter. *)
let last_closed doc =
  let len = String.length doc in
  let rec walk i opened closed =
    if i >= len then closed
    else
      match step doc i with
      | Plain next -> walk next opened closed
      | Whole (tag, next) -> walk next opened (Some (tag, next))
      | Enter (tag, next) -> walk next (tag :: opened) closed
      | Leave next -> (
          match opened with
          | tag :: rest -> walk next rest (Some (tag, next))
          | [] -> walk next [] closed)
  in
  walk 0 [] None

let ends_with_block doc =
  match last_closed doc with
  | Some (tag, stop) -> stop = String.length doc && is_block_tag tag
  | None -> false

(* Only blanks stand between the line's start and offset [i]. *)
let starts_line doc i =
  let rec back j =
    j < 0
    || doc.[j] = '\n'
    || ((doc.[j] = ' ' || doc.[j] = '\t') && back (j - 1))
  in
  back (i - 1)

(* The prose of [doc]: all of it before its first structured tag, an [@] that
   starts a line outside every element. A tag's text is metadata, so it neither
   owes a sentence's period nor supplies one. *)
let prose doc =
  let len = String.length doc in
  let tag i =
    doc.[i] = '@' && i + 1 < len && is_tag_char doc.[i + 1] && starts_line doc i
  in
  let rec walk i opened =
    if i >= len then len
    else if opened = 0 && tag i then i
    else
      match step doc i with
      | Plain next | Whole (_, next) -> walk next opened
      | Enter (_, next) -> walk next (opened + 1)
      | Leave next -> walk next (max 0 (opened - 1))
  in
  String.sub doc 0 (walk 0 0)

let check_ends_with_period ~doc issues =
  let doc = prose doc in
  let trimmed = String.trim doc in
  let has_list_markers =
    Re.execp (Re.compile (Re.str "- ")) doc
    || Re.execp (Re.compile (Re.str "* ")) doc
    || Re.execp (Re.compile (Re.str "+ ")) doc
  in
  if
    String.length trimmed > 0
    && (not (String.ends_with ~suffix:"." trimmed))
    && (not (ends_with_block trimmed))
    && not (has_list_markers && String.ends_with ~suffix:")" trimmed)
  then issues := Missing_period :: !issues

let check_function_doc ~name ~signature ~doc =
  (* If doc uses [x ...] format, verify x matches the function name
     being documented and, when it mentions arguments, covers all mandatory
     arguments without listing impossible arguments. Otherwise, accept any doc
     format. *)
  let issues = ref [] in

  (* Check if this is an operator *)
  let operator_keywords =
    [ "mod"; "land"; "lor"; "lxor"; "lsl"; "lsr"; "asr"; "or"; "and" ]
  in
  let is_operator =
    List.mem name operator_keywords
    || String.length name > 0
       && not
            (match name.[0] with
            | 'a' .. 'z' | 'A' .. 'Z' | '_' -> true
            | _ -> false)
  in

  (* Extract the content inside [...] if present *)
  check_bracket_format ~name ~signature ~is_operator ~doc issues;

  (* Check for redundant phrases *)
  let lower = String.lowercase_ascii doc in
  if
    String.starts_with ~prefix:"this function" lower
    || String.starts_with ~prefix:"this method" lower
  then issues := Redundant_phrase "This function" :: !issues;

  (* Check ends with period (but not if the last element is an odoc block or
     if it's a list ending with ) *)
  check_ends_with_period ~doc issues;

  !issues

let check_type_doc ~doc =
  (* Type docs should be brief and end with period *)
  let issues = ref [] in
  check_ends_with_period ~doc issues;
  let lower = String.lowercase_ascii doc in
  if String.starts_with ~prefix:"this type" lower then
    issues := Redundant_phrase "This type" :: !issues;

  !issues

let check_value_bracket ~name ~doc issues =
  match initial_bracket_content doc with
  | Some bracket_content ->
      let doc_name =
        match String.index_opt bracket_content ' ' with
        | None -> bracket_content
        | Some stop -> String.sub bracket_content 0 stop
      in
      if is_value_name doc_name && doc_name <> name then
        issues := Bad_value_format :: !issues
  | None -> ()

let check_value_doc ~name ~doc =
  (* If doc uses [x] format, verify x matches the value name.
     Otherwise, accept any doc format. *)
  let issues = ref [] in
  check_value_bracket ~name ~doc issues;
  check_ends_with_period ~doc issues;
  let lower = String.lowercase_ascii doc in
  if
    String.starts_with ~prefix:"this value" lower
    || String.starts_with ~prefix:"this variable" lower
  then issues := Redundant_phrase "This value" :: !issues;

  !issues

let style_issue_message = function
  | Missing_period -> "should end with a period"
  | Bad_function_format -> "uses [name] format but name doesn't match"
  | Bad_value_format -> "uses [name] format but name doesn't match"
  | Bad_operator_format ->
      "should use '[x op y] description.' format for operators"
  | Wrong_arg_count { min; max; found } ->
      if found < min then
        Fmt.str
          "has %d args in doc but function takes at least %d mandatory args"
          found min
      else
        Fmt.str "has %d args in doc but function takes at most %d args" found
          max
  | Redundant_phrase phrase -> Fmt.str "avoid redundant phrase '%s'" phrase

let pp_style_issue ppf issue = Fmt.string ppf (style_issue_message issue)
let equal_style_issue = ( = )
