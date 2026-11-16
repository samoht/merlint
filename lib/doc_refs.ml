type kind = Markdown | Odoc

let kind_of_file f =
  if Filename.check_suffix f ".md" then Some Markdown
  else if Filename.check_suffix f ".mld" then Some Odoc
  else None

type cite = Lines of int * int | Name of string

type t =
  | Link of { line : int; dest : string }
  | Path of { line : int; path : string; cite : cite option }

let pp ppf = function
  | Link { line; dest } -> Fmt.pf ppf "%d: link %s" line dest
  | Path { line; path; cite = None } -> Fmt.pf ppf "%d: path %s" line path
  | Path { line; path; cite = Some (Lines (a, b)) } ->
      Fmt.pf ppf "%d: path %s:%d-%d" line path a b
  | Path { line; path; cite = Some (Name n) } ->
      Fmt.pf ppf "%d: path %s:%s" line path n

let lines text = String.split_on_char '\n' text

(* A fence marker: up to three spaces, then three or more backticks or
   tildes. A backtick fence's info string holds no backtick. *)
let fence line =
  let n = String.length line in
  let rec indent i =
    if i < n && i < 4 && line.[i] = ' ' then indent (i + 1) else i
  in
  let i = indent 0 in
  if i >= 4 || i >= n then None
  else
    let c = line.[i] in
    if c <> '`' && c <> '~' then None
    else
      let rec run j = if j < n && line.[j] = c then run (j + 1) else j in
      let j = run i in
      let rest = String.sub line j (n - j) in
      if j - i < 3 then None
      else if c = '`' && String.contains rest '`' then None
      else Some (c, j - i, String.trim rest = "")

type state = Text | Fenced of char * int | Comment

let after s k = String.sub s k (String.length s - k)

(* [line], read in prose, with its HTML comments cut out, and whether a
   comment is still open at its end. *)
let rec uncomment line =
  match Astring.String.find_sub ~sub:"<!--" line with
  | None -> (line, Text)
  | Some k -> (
      let head = String.sub line 0 k in
      let rest = after line (k + 4) in
      match Astring.String.find_sub ~sub:"-->" rest with
      | Some e ->
          let tail, state = uncomment (after rest (e + 3)) in
          (head ^ " " ^ tail, state)
      | None -> (head, Comment))

(* The prose of [line] read in [state], and the state after it. *)
let step state line =
  match state with
  | Fenced (c, len) -> (
      match fence line with
      | Some (c', len', true) when c' = c && len' >= len -> (None, Text)
      | _ -> (None, state))
  | Comment -> (
      match Astring.String.find_sub ~sub:"-->" line with
      | None -> (None, Comment)
      | Some k ->
          let s, state = uncomment (after line (k + 3)) in
          (Some s, state))
  | Text -> (
      match fence line with
      | Some (c, len, _) -> (None, Fenced (c, len))
      | None ->
          let s, state = uncomment line in
          (Some s, state))

(* The lines of [text] outside fenced code blocks and HTML comments, numbered
   from 1, with any comment on a line cut out. *)
let prose text =
  let _, acc, _ =
    List.fold_left
      (fun (n, acc, state) line ->
        let s, state = step state line in
        let acc = match s with Some s -> (n, s) :: acc | None -> acc in
        (n + 1, acc, state))
      (1, [], Text) (lines text)
  in
  List.rev acc

(* The code spans of [line] and the text outside them. Each span is its
   content, trimmed, and whether it is a link's whole text ([[`x`](...)]). *)
let spans line =
  let n = String.length line in
  let outside = Buffer.create n in
  let rec ticks i = if i < n && line.[i] = '`' then ticks (i + 1) else i in
  let rec close k i =
    if i >= n then None
    else if line.[i] = '`' then
      let j = ticks i in
      if j - i = k then Some (i, j) else close k j
    else close k (i + 1)
  in
  let rec go acc i =
    if i >= n then List.rev acc
    else if line.[i] = '`' then (
      let j = ticks i in
      match close (j - i) j with
      | None ->
          Buffer.add_string outside (String.sub line i (j - i));
          go acc j
      | Some (s, e) ->
          let content = String.trim (String.sub line j (s - j)) in
          let link_text =
            i > 0
            && line.[i - 1] = '['
            && e + 1 < n
            && line.[e] = ']'
            && line.[e + 1] = '('
          in
          Buffer.add_char outside ' ';
          go ((content, link_text) :: acc) e)
    else (
      Buffer.add_char outside line.[i];
      go acc (i + 1))
  in
  let spans = go [] 0 in
  (spans, Buffer.contents outside)

(* The destination that starts at [i] in [s], after a [(]. *)
let dest_at s i =
  let n = String.length s in
  let rec skip i =
    if i < n && (s.[i] = ' ' || s.[i] = '\t') then skip (i + 1) else i
  in
  let i = skip i in
  if i < n && s.[i] = '<' then
    match String.index_from_opt s i '>' with
    | Some j -> Some (String.sub s (i + 1) (j - i - 1))
    | None -> None
  else
    let rec go j depth =
      if j >= n then j
      else
        match s.[j] with
        | ' ' | '\t' -> j
        | '(' -> go (j + 1) (depth + 1)
        | ')' when depth = 0 -> j
        | ')' -> go (j + 1) (depth - 1)
        | _ -> go (j + 1) depth
    in
    let j = go i 0 in
    if j > i then Some (String.sub s i (j - i)) else None

let inline_links text =
  let n = String.length text in
  let rec go acc i =
    match Astring.String.find_sub ~start:i ~sub:"](" text with
    | None -> List.rev acc
    | Some k -> (
        match dest_at text (k + 2) with
        | Some d -> go (d :: acc) (k + 2)
        | None -> go acc (k + 2))
  in
  if n = 0 then [] else go [] 0

let ref_def_re =
  Re.compile
    Re.(
      seq
        [
          bos;
          repn (char ' ') 0 (Some 3);
          char '[';
          compl [ char ']'; char '^' ];
          rep (compl [ char ']' ]);
          str "]:";
          rep1 (set " \t");
          group (rep1 (compl [ space ]));
        ])

let path_re =
  Re.compile
    Re.(
      seq
        [
          bos;
          group
            (seq
               [
                 opt (alt [ str "./"; str "../" ]);
                 rep (str "../");
                 alt [ alnum; set "_@+-" ];
                 rep (alt [ alnum; set "_.@+/-" ]);
               ]);
          opt
            (seq
               [
                 char ':';
                 group
                   (alt
                      [
                        seq [ rep1 digit; opt (seq [ char '-'; rep1 digit ]) ];
                        seq
                          [
                            alt [ alpha; char '_' ];
                            rep (alt [ alnum; set "_'" ]);
                          ];
                      ]);
               ]);
          eos;
        ])

let cite_of s =
  match String.index_opt s '-' with
  | Some k -> (
      match
        ( int_of_string_opt (String.sub s 0 k),
          int_of_string_opt (String.sub s (k + 1) (String.length s - k - 1)) )
      with
      | Some a, Some b -> Some (Lines (a, b))
      | _ -> None)
  | None -> (
      match int_of_string_opt s with
      | Some a -> Some (Lines (a, a))
      | None -> Some (Name s))

let path_of_span content =
  match Re.exec_opt path_re content with
  | None -> None
  | Some g ->
      let path = Re.Group.get g 1 in
      let cite = Option.bind (Re.Group.get_opt g 2) cite_of in
      let has_slash = String.contains path '/' in
      let doubled = Astring.String.is_infix ~affix:"//" path in
      let dotted = Astring.String.is_infix ~affix:"..." path in
      if has_slash && (not doubled) && not dotted then Some (path, cite)
      else None

let atx_re =
  Re.compile
    Re.(
      seq
        [
          bos;
          repn (char ' ') 0 (Some 3);
          repn (char '#') 1 (Some 6);
          rep1 (set " \t");
          group (rep any);
        ])

let closing_re =
  Re.compile
    Re.(seq [ rep1 (set " \t"); rep1 (char '#'); rep (set " \t"); eos ])

(* The path a heading is made of alone ([### `test/cram/dune`]), when it
   cites no line or name. *)
let heading_path line =
  match Re.exec_opt atx_re line with
  | None -> None
  | Some g -> (
      let text = Re.replace_string closing_re ~by:"" (Re.Group.get g 1) in
      match spans text with
      | [ (content, false) ], outside when String.trim outside = "" -> (
          match path_of_span content with
          | Some (path, None) -> Some path
          | _ -> None)
      | _ -> None)

(* The paths of [text] that title a fenced block: a heading that is the path
   alone, then blank lines at most, then the fence. The fence shows the file,
   so the page carries it as an example, and the path names that example
   wherever the page writes it: a layout meant for any package names files
   the package holding the page need not have. *)
let shown text =
  let _, _, acc =
    List.fold_left
      (fun (state, title, acc) line ->
        let s, next = step state line in
        match (state, next, s) with
        | Text, Fenced _, _ ->
            let acc = match title with Some p -> p :: acc | None -> acc in
            (next, None, acc)
        | _, _, Some s when String.trim s = "" -> (next, title, acc)
        | _, _, Some s -> (next, heading_path s, acc)
        | _, _, None -> (next, None, acc))
      (Text, None, []) (lines text)
  in
  acc

let markdown_refs text =
  let shown = shown text in
  List.concat_map
    (fun (line, s) ->
      let spans, outside = spans s in
      let paths =
        List.filter_map
          (fun (content, link_text) ->
            if link_text then None
            else
              match path_of_span content with
              | Some (path, _) when List.mem path shown -> None
              | Some (path, cite) -> Some (Path { line; path; cite })
              | None -> None)
          spans
      in
      let links =
        List.map (fun dest -> Link { line; dest }) (inline_links outside)
      in
      let defs =
        match Re.exec_opt ref_def_re outside with
        | Some g -> [ Link { line; dest = Re.Group.get g 1 } ]
        | None -> []
      in
      paths @ links @ defs)
    (prose text)

let odoc_refs text =
  List.concat_map
    (fun (line, s) ->
      let rec go acc i =
        match Astring.String.find_sub ~start:i ~sub:"{{:" s with
        | None -> List.rev acc
        | Some k -> (
            match String.index_from_opt s (k + 3) '}' with
            | None -> List.rev acc
            | Some e ->
                let dest = String.trim (String.sub s (k + 3) (e - k - 3)) in
                go (Link { line; dest } :: acc) e)
      in
      go [] 0)
    (List.mapi (fun i l -> (i + 1, l)) (lines text))

let refs kind text =
  match kind with Markdown -> markdown_refs text | Odoc -> odoc_refs text

let scheme_re =
  Re.compile Re.(seq [ bos; alpha; rep (alt [ alnum; set "+.-" ]); char ':' ])

let percent_decode s =
  let n = String.length s in
  let b = Buffer.create n in
  let hex c =
    match c with
    | '0' .. '9' -> Some (Char.code c - 48)
    | 'a' .. 'f' -> Some (Char.code c - 87)
    | 'A' .. 'F' -> Some (Char.code c - 55)
    | _ -> None
  in
  let rec go i =
    if i >= n then ()
    else if s.[i] = '%' && i + 2 < n then (
      match (hex s.[i + 1], hex s.[i + 2]) with
      | Some h, Some l ->
          Buffer.add_char b (Char.chr ((h * 16) + l));
          go (i + 3)
      | _ ->
          Buffer.add_char b s.[i];
          go (i + 1))
    else (
      Buffer.add_char b s.[i];
      go (i + 1))
  in
  go 0;
  Buffer.contents b

let split_dest d =
  let d = String.trim d in
  if d = "" || Re.execp scheme_re d || String.starts_with ~prefix:"/" d then
    None
  else
    let d =
      match String.index_opt d '?' with
      | Some k when not (String.contains (String.sub d 0 k) '#') ->
          let frag =
            match String.index_opt d '#' with
            | Some h -> String.sub d h (String.length d - h)
            | None -> ""
          in
          String.sub d 0 k ^ frag
      | _ -> d
    in
    match String.index_opt d '#' with
    | None -> Some (percent_decode d, "")
    | Some k ->
        Some
          ( percent_decode (String.sub d 0 k),
            percent_decode (String.sub d (k + 1) (String.length d - k - 1)) )

let link_re =
  Re.compile
    Re.(
      seq
        [
          char '[';
          group (rep (compl [ char ']' ]));
          str "](";
          rep (compl [ char ')' ]);
          char ')';
        ])

let tag_re =
  Re.compile Re.(seq [ char '<'; rep1 (compl [ char '>' ]); char '>' ])

(* Whether a code point above ASCII is kept in a fragment: a letter of an
   alphabetic or CJK script. Symbols, emoji and variation selectors are
   dropped, as GitHub drops them. *)
let kept u =
  let u = Uchar.to_int u in
  u < 0x2000 || (u >= 0x3040 && u < 0xA000) || (u >= 0xAC00 && u < 0xD7B0)

let fold_text text f =
  let n = String.length text in
  let rec go i =
    if i < n then (
      let d = String.get_utf_8_uchar text i in
      let u = Uchar.utf_decode_uchar d in
      let len = Uchar.utf_decode_length d in
      if Uchar.utf_decode_is_valid d then f u (String.sub text i len);
      go (i + len))
  in
  go 0

let strip_symbols s =
  let b = Buffer.create (String.length s) in
  fold_text s (fun u bytes ->
      if Uchar.to_int u < 128 || kept u then Buffer.add_string b bytes);
  Buffer.contents b

let fragment f = String.lowercase_ascii (strip_symbols f)

let slug heading =
  let text = Re.replace link_re ~f:(fun g -> Re.Group.get g 1) heading in
  let text = Re.replace_string tag_re ~by:"" text in
  let b = Buffer.create (String.length text) in
  fold_text text (fun u bytes ->
      match Uchar.to_int u with
      | c when c < 128 -> (
          match Char.chr c with
          | 'A' .. 'Z' as c -> Buffer.add_char b (Char.lowercase_ascii c)
          | ('a' .. 'z' | '0' .. '9' | '_' | '-') as c -> Buffer.add_char b c
          | ' ' -> Buffer.add_char b '-'
          | _ -> ())
      | _ -> if kept u then Buffer.add_string b bytes);
  Buffer.contents b

let setext_re =
  Re.compile
    Re.(
      seq
        [
          bos;
          repn (char ' ') 0 (Some 3);
          alt [ rep1 (char '='); rep1 (char '-') ];
          rep (set " \t");
          eos;
        ])

let id_re =
  Re.compile
    Re.(
      alt
        [
          seq
            [
              bow;
              alt [ str "id"; str "name" ];
              char '=';
              char '"';
              group (rep1 (compl [ char '"' ]));
              char '"';
            ];
          seq [ str "{#"; group (rep1 (compl [ char '}'; space ])); char '}' ];
        ])

let anchors text =
  let seen = Hashtbl.create 16 in
  let add_slug acc s =
    match Hashtbl.find_opt seen s with
    | None ->
        Hashtbl.replace seen s 1;
        s :: acc
    | Some k ->
        Hashtbl.replace seen s (k + 1);
        Fmt.str "%s-%d" s k :: acc
  in
  let heading acc text =
    let text = String.trim (Re.replace_string closing_re ~by:"" text) in
    let s = slug text in
    let acc = add_slug acc s in
    (* Emphasis written with underscores renders without them. *)
    let bare = String.concat "" (String.split_on_char '_' s) in
    if bare <> s then bare :: acc else acc
  in
  let rec go acc prev = function
    | [] -> acc
    | (_, line) :: rest ->
        let acc =
          List.fold_left
            (fun acc g ->
              let id =
                match Re.Group.get_opt g 1 with
                | Some id -> id
                | None -> Option.value ~default:"" (Re.Group.get_opt g 2)
              in
              String.lowercase_ascii id :: acc)
            acc (Re.all id_re line)
        in
        let acc =
          match Re.exec_opt atx_re line with
          | Some g -> heading acc (Re.Group.get g 1)
          | None -> (
              match prev with
              | Some p when Re.execp setext_re line && String.trim p <> "" ->
                  heading acc p
              | _ -> acc)
        in
        go acc (Some line) rest
  in
  List.rev (go [] None (prose text))

module Anchors = struct
  type t = (Fpath.t, string list option) Hashtbl.t

  let v () = Hashtbl.create 16

  let find t page text =
    match Hashtbl.find_opt t page with
    | Some found -> found
    | None ->
        let found = Option.map anchors (text ()) in
        Hashtbl.replace t page found;
        found
end

let line_count text =
  let n = String.length text in
  if n = 0 then 0
  else
    let newlines =
      String.fold_left (fun k c -> if c = '\n' then k + 1 else k) 0 text
    in
    if text.[n - 1] = '\n' then newlines else newlines + 1

(* The keywords that bind a name as their next word, [rec] or [type] or a
   modifier aside. *)
let binders =
  [ "let"; "and"; "val"; "external"; "exception"; "method"; "class"; "module" ]

let modifiers = [ "rec"; "type"; "private"; "mutable"; "virtual" ]

(* [type], its [nonrec] and its parameters, then the name. *)
let type_definition the_name =
  Re.(
    seq
      [
        bow;
        str "type";
        rep1 space;
        opt (seq [ str "nonrec"; rep1 space ]);
        opt
          (seq
             [
               alt
                 [
                   seq [ char '\''; rep1 wordc ];
                   seq [ char '('; rep (compl [ char ')' ]); char ')' ];
                 ];
               rep1 space;
             ]);
        the_name;
      ])

let ocaml_definition the_name =
  Re.(
    alt
      [
        seq
          [
            bow;
            alt (List.map str binders);
            rep1 space;
            opt (seq [ alt (List.map str modifiers); rep1 space ]);
            the_name;
          ];
        type_definition the_name;
        seq [ char '|'; rep space; the_name ];
        seq [ the_name; rep space; char ':' ];
      ])

let defines ~ocaml ~name text =
  let the_name = Re.(seq [ bow; str name; eow ]) in
  let re = if ocaml then ocaml_definition the_name else the_name in
  Re.execp (Re.compile re) text
