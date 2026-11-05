(** Rule exclusion management with file pattern matching *)

let src =
  Logs.Src.create "merlint.rule_config" ~doc:"Rule exclusion configuration"

module Log = (val Logs.src_log src : Logs.LOG)

type rule_pattern = {
  pattern : string;
  rules : string list;
  config_dir : string;
      (** Directory of the [merlint.toml] this exclusion came from. Patterns are
          matched against the file's path {b relative to this directory},
          mirroring how users write them. *)
}

type exclusion = { rule : rule_pattern; matches : string -> bool }
type t = exclusion list

(** Convert glob pattern to regex pattern *)
let regex_of_glob pattern =
  let rec convert acc = function
    | [] -> List.rev acc
    | '*' :: '*' :: '/' :: rest ->
        (* ** matches any number of directories *)
        convert ('/' :: '*' :: '.' :: acc) rest
    | '*' :: '*' :: rest ->
        (* ** at the end matches everything *)
        convert ('*' :: '.' :: acc) rest
    | '*' :: rest ->
        (* * matches anything except / *)
        (* Building in reverse order, so [^/]* becomes *]/^[ *)
        convert ('*' :: ']' :: '/' :: '^' :: '[' :: acc) rest
    | '?' :: rest ->
        (* ? matches any single character except / *)
        convert (']' :: '/' :: '^' :: '[' :: acc) rest
    | '.' :: rest -> convert ('.' :: '\\' :: acc) rest
    | '[' :: rest -> convert ('[' :: '\\' :: acc) rest
    | ']' :: rest -> convert (']' :: '\\' :: acc) rest
    | c :: rest -> convert (c :: acc) rest
  in
  let chars = List.init (String.length pattern) (String.get pattern) in
  let regex_chars = convert [] chars in
  let regex_str = String.concat "" (List.map (String.make 1) regex_chars) in
  "^" ^ regex_str ^ "$"

(* The test of one glob, its regex compiled here and only here: a matcher is
   asked once per file or finding, so a compile per question costs them all
   again. [Re] locks a compiled regex, so domains may share one. *)
let glob pattern =
  match Re.compile (Re.Perl.re (regex_of_glob pattern)) with
  | regex -> Re.execp regex
  | exception (Re.Perl.Parse_error | Re.Perl.Not_supported) ->
      (* If pattern compilation fails, fall back to simple string matching *)
      fun file ->
        String.starts_with ~prefix:pattern file
        || String.ends_with ~suffix:pattern file

let is_literal =
  String.for_all (function '*' | '?' | '[' | ']' -> false | _ -> true)

module String_set = Set.Make (String)

let matcher patterns =
  let literals, globs = List.partition is_literal patterns in
  let literals = String_set.of_list literals in
  let globs = List.map glob globs in
  fun file ->
    String_set.mem file literals || List.exists (fun g -> g file) globs

let empty = []
let add rule exclusions = { rule; matches = glob rule.pattern } :: exclusions
let merge a b = a @ b

(* The file path the user wrote in [merlint.toml] is relative to that
   config's directory. Strip the [config_dir] prefix from [file] before
   matching so [files = "lib/memtrace/trace.ml"] in
   [ocaml-observe/merlint.toml] matches any analyzed
   [ocaml-observe/lib/memtrace/trace.ml] regardless of cwd. *)
let config_relative_file ~config_dir file =
  if config_dir = "" then file
  else
    let prefix =
      if config_dir.[String.length config_dir - 1] = '/' then config_dir
      else config_dir ^ "/"
    in
    if String.starts_with ~prefix file then
      String.sub file (String.length prefix)
        (String.length file - String.length prefix)
    else file

let should_exclude exclusions ~rule ~file =
  let rule_matches_pattern rule_pattern rule_code =
    if String.contains rule_pattern '*' then
      let pattern_prefix = String.split_on_char '*' rule_pattern |> List.hd in
      String.starts_with ~prefix:pattern_prefix rule_code
    else rule_pattern = rule_code
  in
  List.exists
    (fun { rule = pattern; matches } ->
      let rel = config_relative_file ~config_dir:pattern.config_dir file in
      let pattern_matches = matches file || matches rel in
      let rule_matches =
        List.exists
          (fun rule_pattern -> rule_matches_pattern rule_pattern rule)
          pattern.rules
      in
      if pattern_matches && rule_matches then
        Log.debug (fun m ->
            m "Exclusion: file %s matches pattern %s for rule %s" file
              pattern.pattern rule);
      pattern_matches && rule_matches)
    exclusions

(* [true] when [file] is wholesale-excluded: matched by a rule whose exclude
   list is the catch-all ["*"] (the vendored-tree pattern, e.g. [files =
   "vendor/**/*.ml" exclude = ["*"]]). Such a rule says "do not lint these files
   at all", so their skips are not suppressed findings and stay out of the
   suppression stats. *)
let is_wildcard_excluded exclusions ~file =
  List.exists
    (fun { rule = pattern; matches } ->
      List.mem "*" pattern.rules
      &&
      let rel = config_relative_file ~config_dir:pattern.config_dir file in
      matches file || matches rel)
    exclusions

let pp ppf exclusions =
  let pp_pattern ppf { rule = p; _ } =
    Fmt.pf ppf "%s = %a" p.pattern
      Fmt.(list ~sep:(const string ", ") string)
      p.rules
  in
  Fmt.pf ppf "%a" Fmt.(list ~sep:(const string "; ") pp_pattern) exclusions

let equal exclusions1 exclusions2 =
  List.equal
    (fun { rule = p1; _ } { rule = p2; _ } ->
      p1.pattern = p2.pattern && p1.rules = p2.rules
      && p1.config_dir = p2.config_dir)
    exclusions1 exclusions2
