type payload = {
  file_licence : string;
  package : string;
  package_licence : string;
}

(* SPDX 2.3, Annex D: an expression combines identifiers with AND, OR and WITH
   and parentheses; WITH is followed by an exception, which is no licence; a
   trailing [+] means "this version or later" of the identifier before it. *)
let tokens expr =
  String.map (function '(' | ')' | '\t' -> ' ' | c -> c) expr
  |> String.split_on_char ' '
  |> List.filter (fun t -> t <> "")

let strip_plus id =
  let n = String.length id in
  if n > 1 && id.[n - 1] = '+' then String.sub id 0 (n - 1) else id

let identifiers expr =
  let rec go acc = function
    | [] -> List.rev acc
    | ("AND" | "OR") :: rest -> go acc rest
    | "WITH" :: rest -> go acc (match rest with [] -> [] | _ :: r -> r)
    | id :: rest -> go (String.lowercase_ascii (strip_plus id) :: acc) rest
  in
  go [] (tokens expr)

(* The header of a source file names its licence in its first lines; a tag
   further down is prose about some other file. *)
let header_lines = 10
let marker = "SPDX-License-Identifier:"

let comment_end line =
  List.fold_left
    (fun line close ->
      match Astring.String.find_sub ~sub:close line with
      | Some i -> String.sub line 0 i
      | None -> line)
    line [ "*)"; "*/" ]

(* The licence expression and the 1-based line of the file's SPDX tag. *)
let spdx_tag content =
  let rec go n = function
    | [] -> None
    | _ when n > header_lines -> None
    | line :: rest -> (
        match Astring.String.find_sub ~sub:marker line with
        | None -> go (n + 1) rest
        | Some i ->
            let start = i + String.length marker in
            let expr =
              String.sub line start (String.length line - start)
              |> comment_end |> String.trim
            in
            if expr = "" then None else Some (expr, n))
  in
  go 1 (String.split_on_char '\n' content)

let string_of = function Opam.Value.String (s, _) -> Some s | _ -> None

(* The [license:] field is a string or a list of strings, each an SPDX
   expression. *)
let package_licence pkg =
  match Project_index.Package.opam_path pkg with
  | None -> None
  | Some opam -> (
      match Opam.field_of_path (Fpath.to_string opam) "license" with
      | Some (Opam.Value.String (s, _)) -> Some [ s ]
      | Some (Opam.Value.List (xs, _)) -> Some (List.filter_map string_of xs)
      | _ -> None)

let selected ctx file =
  try ctx.Context.in_analyze_set (Context.resolve ctx file)
  with Invalid_argument _ -> false

(* The files a package owns: those of the libraries it installs and of the
   executable and test stanzas that name it. A private library is installed by
   no package, so no package's licence governs it. *)
let package_files ctx pkg =
  let name = Project_index.Package.name pkg in
  let libraries =
    Project_index.package_libraries pkg
    |> List.filter (fun lib -> Project_index.Library.public_name lib <> None)
    |> List.concat_map Project_index.Library.files
  in
  let stanzas =
    Context.test_stanzas ctx @ Context.executable_stanzas ctx
    |> List.filter (fun (s : Project_index.source_stanza) ->
        String.equal s.package name)
    |> List.concat_map (fun (s : Project_index.source_stanza) -> s.files)
  in
  libraries @ stanzas |> List.sort_uniq Fpath.compare

let issue_for_file ctx ~package ~declared ~licence file =
  let path = Context.resolve ctx file in
  match spdx_tag (Context.file_content ctx path) with
  | None -> None
  | Some (expr, line) ->
      if List.for_all (fun id -> List.mem id declared) (identifiers expr) then
        None
      else
        let display =
          Loc.current_dir_relative (Project_index.Path.fpath path)
          |> Fpath.to_string
        in
        let loc =
          Merlin.Location.v ~file:display ~start_line:line ~start_col:0
            ~end_line:line ~end_col:0
        in
        Some
          (Issue.v ~loc
             { file_licence = expr; package; package_licence = licence })

let check_package ctx pkg =
  match package_licence pkg with
  | None | Some [] -> []
  | Some exprs ->
      let declared = List.concat_map identifiers exprs in
      let licence = String.concat " " exprs in
      let package = Project_index.Package.name pkg in
      package_files ctx pkg
      |> List.filter (selected ctx)
      |> List.filter_map (issue_for_file ctx ~package ~declared ~licence)

let check (ctx : Context.project) =
  Context.index ctx |> Project_index.source_package_list
  |> List.filter (fun pkg -> not (Project_index.Package.is_anonymous pkg))
  |> List.concat_map (check_package ctx)

let pp ppf { file_licence; package; package_licence } =
  Fmt.pf ppf
    "SPDX-License-Identifier: %s is outside the licence of package %s (%s)"
    file_licence package package_licence

let rule =
  Rule.v ~code:"E957" ~title:"Source licence outside its package's licence"
    ~hint:
      "A source file's SPDX-License-Identifier names a licence its opam \
       package's license field does not declare. Either the file carries the \
       wrong header, or the package under-declares its licence: code adapted \
       from another project keeps that project's licence, so declare it on the \
       package (for example \"ISC AND Apache-2.0\") or move the file into a \
       package of its own."
    ~category:Rule.Project_structure ~examples:[] ~pp (Project check)
