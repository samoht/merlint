open Cmdliner

let logs_src = Logs.Src.create "merlint" ~doc:"Merlint OCaml linter"

module Log = (val Logs.src_log logs_src : Logs.LOG)

(* A hint is one paragraph: its line feeds join its trimmed lines with a
   space. *)
let paragraph text =
  String.split_on_char '\n' text |> List.map String.trim |> String.concat " "

(* The words of a hint end at a run of spaces outside a backquoted run, so a
   command the reader copies back is never split across lines. The last
   backquote of an odd count closes nothing, so it opens nothing. *)
let code_words text =
  let n = String.length text in
  let quotes =
    String.fold_left (fun k c -> if c = '`' then k + 1 else k) 0 text
  in
  let words = ref [] and start = ref 0 and inside = ref false in
  let seen = ref 0 in
  for i = 0 to n - 1 do
    let c = text.[i] in
    if c = '`' then begin
      incr seen;
      if not (quotes mod 2 = 1 && !seen = quotes) then inside := not !inside
    end;
    if c = ' ' && (not !inside) && (i + 1 = n || text.[i + 1] <> ' ') then begin
      words := String.sub text !start (i + 1 - !start) :: !words;
      start := i + 1
    end
  done;
  if !start < n then words := String.sub text !start (n - !start) :: !words;
  List.rev !words

let normalize_fpath path = Fpath.(path |> normalize |> rem_empty_seg)

let relativize_rendered_issue text =
  let root = normalize_fpath (Fpath.v (Sys.getcwd ())) in
  let root_s = Fpath.to_string root in
  let root_len = String.length root_s in
  let text_len = String.length text in
  let buf = Buffer.create text_len in
  let path_delim = function
    | ' ' | '\t' | '\n' | '\r' | ':' | ',' | ';' | ')' | ']' | '}' | '\'' | '"'
      ->
        true
    | _ -> false
  in
  let rec path_end i =
    if i >= text_len || path_delim text.[i] then i else path_end (i + 1)
  in
  let relativize_path raw =
    let path = normalize_fpath (Fpath.v raw) in
    match Fpath.relativize ~root path with
    | Some rel -> Fpath.to_string rel
    | None -> raw
  in
  let starts_with_root i =
    i + root_len <= text_len && String.sub text i root_len = root_s
  in
  let rec loop i =
    if i >= text_len then ()
    else if starts_with_root i then (
      let j = path_end i in
      Buffer.add_string buf (relativize_path (String.sub text i (j - i)));
      loop j)
    else (
      Buffer.add_char buf text.[i];
      loop (i + 1))
  in
  loop 0;
  Buffer.contents buf

let print_issue_group (error_code, issues) =
  let sorted_issues = List.sort Merlint.Rule.Run.compare issues in
  match sorted_issues with
  | [] -> ()
  | first_issue :: _ ->
      let title = Merlint.Rule.Run.title first_issue in
      let issue_count = List.length sorted_issues in
      let issue_word = if issue_count = 1 then "issue" else "issues" in
      Fmt.pr "  %a %a (%d %s)@."
        (Console.Style.styled
           Console.Style.(fg Console.Color.yellow)
           Fmt.string)
        (Fmt.str "[%s]" error_code)
        (Console.Style.styled Console.Style.bold Fmt.string)
        title issue_count issue_word;

      let rule_opt =
        List.find_opt
          (fun rule -> Merlint.Rule.code rule = error_code)
          Merlint.Data.all_rules
      in
      (match rule_opt with
      | Some rule ->
          let hint = Console.View.text (paragraph (Merlint.Rule.hint rule)) in
          Console.View.wrap ~words:code_words 78 hint
          |> List.iter (fun line ->
              Fmt.pr "  %a@." Console.View.pp
                (Console.View.styled Console.Style.faint line))
      | None -> ());

      if List.length sorted_issues > 0 then
        List.iter
          (fun issue ->
            let text =
              Fmt.kstr relativize_rendered_issue "%a" Merlint.Rule.Run.pp issue
            in
            Fmt.pr "  - %s@." text)
          sorted_issues

let group_issues_by_code issues =
  List.fold_left
    (fun acc issue ->
      let error_code = Merlint.Rule.Run.code issue in
      let current =
        match List.assoc_opt error_code acc with
        | Some issues -> issues
        | None -> []
      in
      (error_code, issue :: current) :: List.remove_assoc error_code acc)
    [] issues

(* The status is read here and nowhere else. *)
let exit_with_status ~unchecked ~skipped ~failed all_issues =
  match
    Merlint_doc.Exit_status.of_run ~findings:(List.length all_issues) ~unchecked
      ~skipped ~failed
  with
  | 0 -> ()
  | status -> exit status

let rule_category_name code =
  match
    List.find_opt (fun r -> Merlint.Rule.code r = code) Merlint.Data.all_rules
  with
  | Some rule -> Merlint.Rule.(category_name (category rule))
  | None -> ""

module Json_report = struct
  module C = Json.Codec

  type position = { line : int; column : int }
  type location = { file : string; start : position; end_ : position }

  type issue = {
    code : string;
    title : string;
    category : string;
    message : string;
    location : location option;
    measure : int option;
  }

  type exclusion = { rule : string; file : string }

  type failure = {
    rule : string option;
    file : string option;
    kind : string;
    error : string;
  }

  type build_failure = { kind : string; error : string }

  type t = {
    project_root : string;
    files_analyzed : int;
    rules_applied : int;
    total_issues : int;
    unchecked : int;
    unchecked_files : string list;
    unclaimed_files : string list;
    unbuilt_files : string list;
    skipped_paths : string list;
    failed_checks : failure list;
    build_failure : build_failure option;
    passed : bool;
    issues : issue list;
    excluded : exclusion list;
    reading : string list;
  }

  let position line column = { line; column }
  let location file start end_ = ({ file; start; end_ } : location)

  let issue code title category message location measure =
    { code; title; category; message; location; measure }

  let exclusion rule file = ({ rule; file } : exclusion)
  let failure rule file kind error = ({ rule; file; kind; error } : failure)
  let build_failure kind error = ({ kind; error } : build_failure)

  let v project_root files_analyzed rules_applied total_issues unchecked
      unchecked_files unclaimed_files unbuilt_files skipped_paths failed_checks
      build_failure passed issues excluded reading =
    {
      project_root;
      files_analyzed;
      rules_applied;
      total_issues;
      unchecked;
      unchecked_files;
      unclaimed_files;
      unbuilt_files;
      skipped_paths;
      failed_checks;
      build_failure;
      passed;
      issues;
      excluded;
      reading;
    }

  let position_json =
    C.Object.map position
    |> C.Object.member "line" C.int ~enc:(fun (t : position) -> t.line)
    |> C.Object.member "column" C.int ~enc:(fun (t : position) -> t.column)
    |> C.Object.seal

  let location_json =
    C.Object.map location
    |> C.Object.member "file" C.string ~enc:(fun (t : location) -> t.file)
    |> C.Object.member "start" position_json ~enc:(fun (t : location) ->
        t.start)
    |> C.Object.member "end" position_json ~enc:(fun (t : location) -> t.end_)
    |> C.Object.seal

  let issue_json =
    C.Object.map issue
    |> C.Object.member "code" C.string ~enc:(fun (t : issue) -> t.code)
    |> C.Object.member "title" C.string ~enc:(fun (t : issue) -> t.title)
    |> C.Object.member "category" C.string ~enc:(fun (t : issue) -> t.category)
    |> C.Object.member "message" C.string ~enc:(fun (t : issue) -> t.message)
    |> C.Object.member "location" (C.option location_json)
         ~enc:(fun (t : issue) -> t.location)
    |> C.Object.opt_member "measure" C.int ~enc:(fun (t : issue) -> t.measure)
    |> C.Object.seal

  let exclusion_json =
    C.Object.map exclusion
    |> C.Object.member "rule" C.string ~enc:(fun (t : exclusion) -> t.rule)
    |> C.Object.member "file" C.string ~enc:(fun (t : exclusion) -> t.file)
    |> C.Object.seal

  let failure_json =
    C.Object.map failure
    |> C.Object.member "rule" (C.option C.string) ~enc:(fun (t : failure) ->
        t.rule)
    |> C.Object.member "file" (C.option C.string) ~enc:(fun (t : failure) ->
        t.file)
    |> C.Object.member "kind" C.string ~enc:(fun (t : failure) -> t.kind)
    |> C.Object.member "error" C.string ~enc:(fun (t : failure) -> t.error)
    |> C.Object.seal

  let build_failure_json =
    C.Object.map build_failure
    |> C.Object.member "kind" C.string ~enc:(fun (t : build_failure) -> t.kind)
    |> C.Object.member "error" C.string ~enc:(fun (t : build_failure) ->
        t.error)
    |> C.Object.seal

  let json =
    C.Object.map v
    |> C.Object.member "project_root" C.string ~enc:(fun (t : t) ->
        t.project_root)
    |> C.Object.member "files_analyzed" C.int ~enc:(fun (t : t) ->
        t.files_analyzed)
    |> C.Object.member "rules_applied" C.int ~enc:(fun (t : t) ->
        t.rules_applied)
    |> C.Object.member "total_issues" C.int ~enc:(fun (t : t) -> t.total_issues)
    |> C.Object.member "unchecked" C.int ~enc:(fun (t : t) -> t.unchecked)
    |> C.Object.member "unchecked_files" (C.list C.string) ~enc:(fun (t : t) ->
        t.unchecked_files)
    |> C.Object.member "unclaimed_files" (C.list C.string) ~enc:(fun (t : t) ->
        t.unclaimed_files)
    |> C.Object.member "unbuilt_files" (C.list C.string) ~enc:(fun (t : t) ->
        t.unbuilt_files)
    |> C.Object.member "skipped_paths" (C.list C.string) ~enc:(fun (t : t) ->
        t.skipped_paths)
    |> C.Object.member "failed_checks" (C.list failure_json)
         ~enc:(fun (t : t) -> t.failed_checks)
    |> C.Object.member "build_failure" (C.option build_failure_json)
         ~enc:(fun (t : t) -> t.build_failure)
    |> C.Object.member "passed" C.bool ~enc:(fun (t : t) -> t.passed)
    |> C.Object.member "issues" (C.list issue_json) ~enc:(fun (t : t) ->
        t.issues)
    |> C.Object.member "excluded" (C.list exclusion_json) ~enc:(fun (t : t) ->
        t.excluded)
    |> C.Object.member "reading" (C.list C.string) ~enc:(fun (t : t) ->
        t.reading)
    |> C.Object.seal

  let position_of_location (pos : Merlin.Location.position) =
    position pos.line pos.col

  let location_of_merlint (loc : Merlin.Location.t) =
    let file =
      Fpath.v loc.file |> Merlint.Loc.current_dir_relative |> Fpath.to_string
    in
    location file
      (position_of_location loc.start)
      (position_of_location loc.end_)

  let issue_of_run run =
    let code = Merlint.Rule.Run.code run in
    issue code
      (Merlint.Rule.Run.title run)
      (rule_category_name code)
      (Merlint.Rule.Run.message run)
      (Option.map location_of_merlint (Merlint.Rule.Run.location run))
      (Merlint.Rule.Run.measure run)

  let exclusion_of_engine (e : Merlint.Engine.exclusion_stats) =
    exclusion e.rule e.file

  let report_path file =
    Fpath.v file |> Merlint.Loc.current_dir_relative |> Fpath.to_string

  let failure_of_engine (f : Merlint.Engine.failure) =
    let kind =
      match f.kind with
      | Merlint.Engine.Crashed -> "crashed"
      | Merlint.Engine.Unevaluated -> "unevaluated"
    in
    failure f.rule (Option.map report_path f.file) kind f.error

  (* A run that examined less than it was asked to reports a non-zero status for
     it and names the files, so a caller reading the JSON and a caller reading
     the exit status never disagree. [unchecked] counts the two sets a build or
     an edit fixes; [skipped_paths] nothing merlint can fix; [failed_checks]
     counts checks, not files, and no tree state caused it. [build_failure] is
     apart: no verdict was computed at all. [passed] is false while any has a
     member, and in every refused report. [unbuilt_files] is no gap: a file
     dune does not compile in this build context was read without its type
     rules, which a run in the context that builds it runs. *)
  let of_analysis ~project_root ~files_analyzed ~rules_applied ~unchecked_files
      ~unclaimed_files ~unbuilt_files ~skipped ~failed ~excluded ~reading issues
      =
    let issues =
      issues |> List.sort Merlint.Rule.Run.compare |> List.map issue_of_run
    in
    let total_issues = List.length issues in
    let unchecked = List.length unchecked_files + List.length unclaimed_files in
    v project_root files_analyzed rules_applied total_issues unchecked
      (List.map report_path unchecked_files)
      (List.map report_path unclaimed_files)
      (List.map report_path unbuilt_files)
      (List.map report_path skipped)
      (List.map failure_of_engine failed)
      None
      (total_issues = 0 && unchecked = 0 && skipped = [] && failed = [])
      issues
      (List.map exclusion_of_engine excluded)
      reading

  (* Every refused run reports the same document: no counts, and [build_failure]
     naming the instrument that failed. [kind] is the machine-readable half. *)
  let refused ~project_root ~kind ~error =
    v project_root 0 0 0 0 [] [] [] [] []
      (Some (build_failure kind error))
      false [] [] []

  let print t = Fmt.pr "%s@." (Json.to_string json t)
end

let print_json_report ~project_root ~files_analyzed ~rules_applied
    ~unchecked_files ~unclaimed_files ~unbuilt_files ~skipped ~failed ~excluded
    ~reading issues =
  Json_report.of_analysis ~project_root ~files_analyzed ~rules_applied
    ~unchecked_files ~unclaimed_files ~unbuilt_files ~skipped ~failed ~excluded
    ~reading issues
  |> Json_report.print

let build_failure_kind = function
  | Merlint.Build.Contended _ -> "contended"
  | Merlint.Build.Broken _ -> "broken"
  | Merlint.Build.Unscoped _ -> "unscoped"

let print_json_refusal ~project_root reason =
  Json_report.refused ~project_root
    ~kind:(build_failure_kind reason)
    ~error:(Merlint.Build.message reason)
  |> Json_report.print

(* A refusal whose cause is merlint rather than the tree: it ends like the
   others, but [kind] carries the distinction the caller acts on. *)
let refuse_internal ~json_output ~project_root error =
  if json_output then
    Json_report.refused ~project_root ~kind:"internal" ~error
    |> Json_report.print
  else begin
    Fmt.epr "merlint: %s@." error;
    Fmt.epr
      "merlint: nothing was analysed, because the fault is merlint's and any \
       verdict it printed would be one this defect produced.@."
  end;
  Stdlib.exit Merlint_doc.Exit_status.refused

let group_issues_by_category all_issues =
  let all_categories =
    [
      "Code Quality";
      "Code Style";
      "Naming Conventions";
      "Documentation";
      "Project Structure";
      "Test Quality";
      "Interop Testing";
      "Code Generation";
    ]
  in
  List.map
    (fun category_name ->
      let category_issues =
        List.filter
          (fun issue ->
            let code = Merlint.Rule.Run.code issue in
            match
              List.find_opt
                (fun r -> Merlint.Rule.code r = code)
                Merlint.Data.all_rules
            with
            | Some rule ->
                let category = Merlint.Rule.category rule in
                Merlint.Rule.category_name category = category_name
            | None -> false)
          all_issues
      in
      (category_name, category_issues))
    all_categories

let print_categorized_issues issues_by_category =
  List.iter
    (fun (category_name, issues) ->
      let total_issues = List.length issues in
      let category_passed = total_issues = 0 in

      Fmt.pr "%s %s (%d total issues)@."
        (Merlint.Report.print_color category_passed
           (Merlint.Report.print_status category_passed))
        category_name total_issues;

      if total_issues > 0 then
        let grouped_issues = group_issues_by_code issues in
        let sorted_groups =
          List.sort (fun (a, _) (b, _) -> String.compare a b) grouped_issues
        in
        List.iter print_issue_group sorted_groups)
    issues_by_category

let rule_title_of_code code =
  match
    List.find_opt (fun r -> Merlint.Rule.code r = code) Merlint.Data.all_rules
  with
  | Some rule -> Merlint.Rule.title rule
  | None -> code

let format_breakdown breakdown =
  if List.length breakdown <= 2 then String.concat ", " breakdown
  else
    let first_two = List.filteri (fun i _ -> i < 2) breakdown in
    Fmt.str "%s, ..." (String.concat ", " first_two)

let summary_row (category_name, issues) =
  let count = List.length issues in
  if count = 0 then None
  else
    let by_code = group_issues_by_code issues in
    let breakdown =
      List.map
        (fun (code, code_issues) ->
          let n = List.length code_issues in
          let title = rule_title_of_code code in
          Fmt.str "%d %s" n (String.lowercase_ascii title))
        by_code
    in
    let details = format_breakdown breakdown in
    Some [ category_name; Fmt.str "%d (%s)" count details ]

let print_summary_table issues_by_category =
  let rows = List.filter_map summary_row issues_by_category in
  if rows <> [] then (
    Fmt.pr "@.";
    let term_width = 80 in
    (* Account for borders and padding: 2 borders + 2 middle + 4 padding = 8 *)
    let available = term_width - 8 in
    let cat_width = min 20 (available / 4) in
    let issues_width = available - cat_width in
    let columns =
      [
        Console.Table.column ~max_width:cat_width (Console.View.text "Category");
        Console.Table.column ~max_width:issues_width
          (Console.View.text "Issues");
      ]
    in
    let rows = List.map (List.map Console.View.text) rows in
    let table =
      Console.Table.view ~border:Console.Border.rounded columns rows
    in
    Fmt.pr "%a@.@." Console.View.pp table)

(* What to do about files nothing could be read for: merlint already tried the
   build whenever such a file was named, so the build itself needs looking at. *)
let unchecked_remedy ~project_root ~repaired =
  if not repaired then None
  else
    let root = Fpath.(v project_root |> normalize |> rem_empty_seg) in
    Fmt.kstr
      (fun s -> Some s)
      "  merlint ran the build for this and no artefact appeared, so the build \
       itself is what needs fixing. Run it and read what it reports:@.    dune \
       build --root %a @@check"
      Fpath.pp root

(* A run that examined less than it was asked to reports what it could not
   reach. A file gets here because nothing said what to type it against, which a
   build answers, or because no dune stanza claims it, which a build does not. *)
let print_incomplete ?remedy unchecked =
  let plural = if unchecked = 1 then "" else "s" in
  let it = if unchecked = 1 then "it" else "them" in
  Fmt.pr
    "%s No issues found, but %d file%s could not be checked, so some or all of \
     the rules did not run on %s. The warnings above name %s and say why; -v \
     names every one.@."
    (Merlint.Report.print_color false "✗")
    unchecked plural it it;
  match remedy with Some remedy -> Fmt.pr "%s@." remedy | None -> ()

(* merlint has rules for .ml and .mli only, so a path of any other kind is one
   it read nothing of. Named, not refused: the caller's list is not wrong, and
   refusing would leave it nothing to run. The run answers for what it can read
   and says in the summary and the status that it read less than it was given. *)
let print_skipped skipped =
  let n = List.length skipped in
  Fmt.pr
    "%s merlint reads .ml and .mli only, so nothing above is a verdict on %d \
     path%s it was given:@."
    (Merlint.Report.print_color false "✗")
    n
    (if n = 1 then "" else "s");
  List.iter (fun path -> Fmt.pr "    %s@." path) skipped

(* A check that raised did not run, and what it returned is what a check that
   found nothing returns. The summary says which of the two this was; the
   engine's warning already names each one. *)
let print_crashed failures =
  let n = List.length failures in
  Fmt.pr
    "%s %d check%s crashed, so %s did not run and nothing above answers for \
     what %s would have found. The warnings above name %s; --json carries them \
     too. This is a defect in merlint, not in the code it was reading.@."
    (Merlint.Report.print_color false "✗")
    n
    (if n = 1 then "" else "s")
    (if n = 1 then "it" else "they")
    (if n = 1 then "it" else "they")
    (if n = 1 then "it" else "them")

(* A rule that could not evaluate is the third way an empty finding list is
   produced. Counted by rule, not by question: one rule that could not resolve
   forty names is one rule this run did not check. Deduplication is over the rule
   code, so a failure carrying no code still counts as one. *)
let rules_unchecked failures =
  List.map (fun (f : Merlint.Engine.failure) -> f.rule) failures
  |> List.sort_uniq (Option.compare String.compare)
  |> List.length

(* What the summary line adds when the run answered for less than it was given.
   The four reasons are counted apart because they are fixed apart: a build or an
   edit for an unchecked file, dropping the argument for a skipped path, merlint
   itself for a crash, and a wider run or a built tree for an unevaluated rule. *)
let incomplete_clauses ~unchecked ~skipped ~crashed ~unevaluated =
  let clause n singular plural =
    if n = 0 then []
    else [ Fmt.str "%d %s" n (if n = 1 then singular else plural) ]
  in
  clause unchecked "file unchecked" "files unchecked"
  @ clause skipped "path skipped" "paths skipped"
  @ clause crashed "check crashed" "checks crashed"
  @ clause unevaluated "rule not checked" "rules not checked"

(* A run missing an artefact, or handed a path it has no rule for, examined
   less than it was asked to; what it did not answer for goes in the summary
   line, where a caller reading the last line of output sees it. *)
let print_summary ?(unchecked = 0) ?(skipped = []) ?(failed = []) ?remedy
    all_issues rules_applied =
  let total_issues = List.length all_issues in
  let crashed, unevaluated =
    List.partition
      (fun (f : Merlint.Engine.failure) -> f.kind = Merlint.Engine.Crashed)
      failed
  in
  let clauses =
    incomplete_clauses ~unchecked ~skipped:(List.length skipped)
      ~crashed:(List.length crashed)
      ~unevaluated:(rules_unchecked unevaluated)
  in
  let all_passed = total_issues = 0 && clauses = [] in
  let rule_word = if rules_applied = 1 then "rule" else "rules" in

  Fmt.pr "@.Summary: %s %d total %s (applied %d %s%s)@."
    (Merlint.Report.print_color all_passed
       (Merlint.Report.print_status all_passed))
    total_issues
    (if total_issues = 1 then "issue" else "issues")
    rules_applied rule_word
    (match clauses with
    | [] -> ""
    | clauses -> ", " ^ String.concat ", " clauses);

  if skipped <> [] then print_skipped skipped;
  if crashed <> [] then print_crashed crashed;
  if all_passed then
    Fmt.pr "%s All checks passed!@." (Merlint.Report.print_color true "✓")
  else if total_issues = 0 then (
    if unchecked > 0 then print_incomplete ?remedy unchecked)
  else begin
    Fmt.pr "%s Some checks failed. See details above.@."
      (Merlint.Report.print_color false "✗");
    let codes =
      List.fold_left (fun acc i -> Merlint.Rule.Run.code i :: acc) [] all_issues
      |> List.sort_uniq String.compare
    in
    let sample = match codes with [] -> "E100" | c :: _ -> c in
    Fmt.pr
      "  Run `merlint help %s` for the rule's description, hint, and good/bad \
       examples.@."
      sample
  end

let run_engine ?domain_mgr ~fs ~load_file ?profiling ?reader ~json_output ~bail
    ?build ?watch ~named ~tracked ~exclude ~include_vendored ~index_is_partial
    rule_filter analyze_set analyze_roots build_index whole_index project_root =
  match rule_filter with
  | Some filter ->
      Merlint.Engine.run ?domain_mgr ~fs ~load_file ~filter ?analyze_set
        ?analyze_roots ~index:build_index ~whole_index ~index_is_partial
        ?profiling ~bail ?build ?watch ~named ~tracked ~exclude
        ~include_vendored ?reader project_root
  | None -> (
      match Merlint.Filter.parse "all" with
      | Ok filter ->
          Merlint.Engine.run ?domain_mgr ~fs ~load_file ~filter ?analyze_set
            ?analyze_roots ~index:build_index ~whole_index ~index_is_partial
            ?profiling ~bail ?build ?watch ~named ~tracked ~exclude
            ~include_vendored ?reader project_root
      | Error msg ->
          (* An empty result would report a run that examined nothing as a clean
             one; a parse failure here is a defect in merlint, not a pass. *)
          Fmt.kstr
            (refuse_internal ~json_output ~project_root)
            "the default rule filter does not parse: %s" msg)

let print_exclusion_stats all_excluded =
  if all_excluded <> [] then begin
    let n = List.length all_excluded in
    let by_rule = Hashtbl.create 16 in
    List.iter
      (fun (e : Merlint.Engine.exclusion_stats) ->
        let prev = try Hashtbl.find by_rule e.rule with Not_found -> 0 in
        Hashtbl.replace by_rule e.rule (prev + 1))
      all_excluded;
    Fmt.pr "@[<v>%a %d issues suppressed by merlint.toml exclusions:@,"
      Fmt.(styled `Yellow string)
      "!" n;
    Hashtbl.iter
      (fun rule count -> Fmt.pr "  [%s] %d suppressed@," rule count)
      by_rule;
    Fmt.pr "@]@."
  end

(* The human-readable report: the file count, the findings by category, the
   summary line, and the profiling tables when asked for. The count leads every
   run, zero included, so a verdict over nothing is never read as a verdict
   over the tree. *)
let print_header files_analyzed =
  Fmt.pr "Running merlint analysis...@.@.Analyzing %d files@.@." files_analyzed

let print_text_report ~fs ~project_root ~files_analyzed ~rules_applied
    ~unchecked ~unbuilt ~skipped ~failed ~repaired ~excluded ~profiling issues =
  print_header files_analyzed;
  Unbuilt_report.print ~fs ~root:(Fpath.v project_root)
    ~report_path:Json_report.report_path (List.map Fpath.v unbuilt);
  print_exclusion_stats excluded;
  let issues_by_category = group_issues_by_category issues in
  print_categorized_issues issues_by_category;
  print_summary_table issues_by_category;
  print_summary ~unchecked ~skipped ~failed
    ?remedy:(unchecked_remedy ~project_root ~repaired)
    issues rules_applied;
  match profiling with
  | Some state -> Merlint.Profiling.print_summary state
  | None -> ()

(* What a run was asked to read in bulk: each directory argument as written
   with the directory it resolves to, or, with no argument, the dune root. *)
type scope = Argument of string * Fpath.t | Root of Fpath.t

(* A scope selects nothing when the index holds nothing a rule reads under it:
   no OCaml source, claimed by a stanza or not, no dune file and no package. A
   run over it reads nothing there, and its verdict is about no code. Vendored
   files count, because a vendored drop is one the caller can undo with
   [--include-vendored], and so do sources an [--exclude] drops, because the
   caller asked for that. *)
let selects_nothing index scope =
  let dir = match scope with Argument (_, dir) | Root dir -> dir in
  let roots = [ dir ] in
  let ancestor = Project_index.Path.of_fpath dir in
  let under path =
    Project_index.Path.is_descendant ~ancestor
      (Project_index.Path.of_fpath path)
  in
  let package_under package =
    Option.fold ~none:false ~some:under
      (Project_index.Package.source_dir package)
  in
  Project_index.source_files ~include_vendored:true ~roots index = []
  && Project_index.unclaimed_source_files ~include_vendored:true ~roots index
     = []
  && (not (List.exists under (Project_index.dune_dirs index)))
  && not
       (List.exists package_under
          (Project_index.source_package_list ~include_vendored:true index))

(* Refused like a missing path: the summary is one verdict over every
   argument, and an argument that selected nothing would read as clean. The
   argument is named as written, with the directory it was resolved against,
   so a caller whose working directory is not the one it meant sees why. *)
let refuse_unselected ~json_output ~project_root scopes index =
  match List.filter (selects_nothing index) scopes with
  | [] -> ()
  | unselected ->
      let describe = function
        | Argument (raw, _) when Filename.is_relative raw ->
            Fmt.str
              "%s (resolved against %s) selects no OCaml source, dune file or \
               package of the dune root %s"
              raw (Sys.getcwd ()) project_root
        | Argument (raw, _) ->
            Fmt.str
              "%s selects no OCaml source, dune file or package of the dune \
               root %s"
              raw project_root
        | Root _ ->
            Fmt.str
              "%s, the root this run resolved, holds no OCaml source, dune \
               file or package"
              project_root
      in
      let reasons = List.map describe unselected in
      if json_output then
        Json_report.refused ~project_root ~kind:"unselected"
          ~error:(String.concat "; " reasons)
        |> Json_report.print
      else begin
        List.iter (fun reason -> Fmt.epr "merlint: %s@." reason) reasons;
        Fmt.epr
          "merlint: no verdict is reported, because a pass over a path that \
           selects no file is a pass over no code.@."
      end;
      Stdlib.exit Merlint_doc.Exit_status.refused

let log_analysing analyze_set =
  let files_count = Option.map List.length analyze_set in
  Log.info (fun m ->
      m "Analysing %s files"
        (match files_count with None -> "all" | Some n -> string_of_int n))

(* The pass after the repair build, where the first left a file without a
   typedtree and the build made one readable: [true] beside its result when the
   build ran. *)
let analyse_repaired ~repair ~project_root analyse result =
  let { Merlint.Engine.unresolved_files; uncompilable_files; _ } = result in
  match
    repair ~project_root ~unread:(unresolved_files @ uncompilable_files)
  with
  | `Not_built -> (false, result)
  | `Built_unread -> (true, result)
  | `Built_read -> (true, analyse ())

(* The new contents go to a sibling file renamed over [file], which keeps its
   permissions: a reader sees the old file or the new one, and a file the user
   cannot write in place (a read-only checkout) is replaced as a whole. *)
let replace_file ~fs file content =
  let path = Eio.Path.(fs / Fpath.to_string file) in
  let perm = (Eio.Path.stat ~follow:true path).perm in
  let tmp =
    Eio.Path.(fs / Fpath.to_string (Fpath.add_ext "merlint-fix" file))
  in
  Eio.Path.save ~create:(`Or_truncate perm) tmp content;
  Eio.Path.rename tmp path

(* [--fix]: each finding's edits are applied together or not at all, a finding
   whose edits overlap one applied before it is left, and every file is
   rewritten only once all of them apply. The findings left are the run's. *)
let fix_findings ~fs ~json_output ~files_analyzed issues =
  let sorted = List.sort Merlint.Rule.Run.compare issues in
  let applied, left =
    Merlint.Edit.select
      (List.map (fun r -> (r, Merlint.Rule.Run.edits r)) sorted)
  in
  let files = Merlint.Edit.by_file (List.concat_map snd applied) in
  let path file = Eio.Path.(fs / Fpath.to_string file) in
  let rewrite (file, edits) =
    match Merlint.Edit.apply edits (Eio.Path.load (path file)) with
    | Ok content -> (file, content)
    | Error msg ->
        Fmt.epr "merlint: %a: %s; no file was rewritten.@." Fpath.pp file msg;
        Stdlib.exit Merlint_doc.Exit_status.refused
  in
  List.map rewrite files
  |> List.iter (fun (file, content) -> replace_file ~fs file content);
  if not json_output then begin
    print_header files_analyzed;
    List.iter
      (fun (file, edits) ->
        let n = List.length edits in
        Fmt.pr "%a: %d edit%s@." Fpath.pp
          (Merlint.Loc.current_dir_relative file)
          n
          (if n = 1 then "" else "s"))
      files;
    List.iter
      (fun r ->
        Fmt.kstr relativize_rendered_issue "%a: [%s] %s"
          Fmt.(option ~none:(any "(global)") Merlint.Loc.pp)
          (Merlint.Rule.Run.location r)
          (Merlint.Rule.Run.code r)
          (Merlint.Rule.Run.message r)
        |> Fmt.pr "- %s (no edit)@.")
      left;
    if files <> [] || left <> [] then Fmt.pr "@.";
    Fmt.pr "Fixed %d of %d findings.@." (List.length applied)
      (List.length issues)
  end;
  left

(* The run's report, with [--fix] applied first, and its exit status. *)
let report ~fs ~json_output ~fix ~skipped ~repaired ~profiling project_root
    result =
  let {
    Merlint.Engine.issues = all_issues;
    excluded = all_excluded;
    files_analyzed;
    rules_applied;
    unresolved_files;
    uncompilable_files;
    unclaimed_files;
    unbuilt_files;
    failed;
    reading;
  } =
    result
  in
  (* One number, three reasons: a file nothing said what to type against, one the
     compiler refused, and one no stanza compiles are all files this run says
     nothing about. *)
  let unchecked_files = unresolved_files @ uncompilable_files in
  let unchecked = List.length unchecked_files + List.length unclaimed_files in
  let all_issues =
    if fix then fix_findings ~fs ~json_output ~files_analyzed all_issues
    else all_issues
  in
  if json_output then
    print_json_report ~project_root ~files_analyzed ~rules_applied
      ~unchecked_files ~unclaimed_files ~unbuilt_files ~skipped ~failed
      ~excluded:all_excluded ~reading all_issues
  else if not fix then
    print_text_report ~fs ~project_root ~files_analyzed ~rules_applied
      ~unchecked ~unbuilt:unbuilt_files ~skipped ~failed ~repaired
      ~excluded:all_excluded ~profiling all_issues;
  exit_with_status ~unchecked ~skipped:(List.length skipped)
    ~failed:(List.length failed) all_issues

(* A rule asked for facts that no reader could give: the run is refused,
   naming the compiler and what it said, or why there is none, and none of
   its findings is reported. *)
let refuse_unstarted ~json_output ~project_root reader =
  let started = function
    | reader when Lazy.is_val reader -> Some (Lazy.force reader)
    | _ -> None
  in
  match Option.bind (Option.bind reader started) Merlint.Reader.unstarted with
  | None -> ()
  | Some e ->
      let error = Fmt.str "%a" Merlint.Reader.pp_error e in
      if json_output then
        Json_report.refused ~project_root ~kind:"compiler" ~error
        |> Json_report.print
      else begin
        Fmt.epr "merlint: %s@." error;
        Fmt.epr
          "merlint: nothing was analysed, because merlint has no reader of \
           this tree's typed trees.@."
      end;
      Stdlib.exit Merlint_doc.Exit_status.refused

let run_analysis ?domain_mgr ?reader ~fs ~load_file ~json_output ?build ?watch
    ~repair ~named ~tracked ~skipped ~scopes ~index_is_partial project_root
    analyze_set analyze_roots (build_index : unit -> Project_index.t)
    (whole_index : unit -> Project_index.t) rule_filter show_profile ~bail
    ~exclude ~include_vendored ~fix =
  let profiling_state =
    if show_profile then Some (Merlint.Profiling.v ()) else None
  in
  log_analysing analyze_set;
  let analyse () =
    run_engine ?domain_mgr ~fs ~load_file ?profiling:profiling_state ?reader
      ?watch ~named ~tracked ~json_output rule_filter ~bail ?build ~exclude
      ~include_vendored ~index_is_partial analyze_set analyze_roots build_index
      whole_index project_root
  in
  let result = analyse () in
  refuse_unstarted ~json_output ~project_root reader;
  (* The engine has built the index by now, so this reads it for free. *)
  refuse_unselected ~json_output ~project_root scopes (build_index ());
  let repaired, result =
    analyse_repaired ~repair ~project_root analyse result
  in
  refuse_unstarted ~json_output ~project_root reader;
  report ~fs ~json_output ~fix ~skipped ~repaired ~profiling:profiling_state
    project_root result

(* merlint asked dune for the artefacts its typedtree-backed rules read and did
   not get them. A run that could not build cannot tell a clean tree from an
   untypechecked one, so the whole run is refused: no partial verdict is
   reported, and no number is produced that a caller could read as one.

   A build that could not start because another dune holds the root waits for
   that dune to let go of its build lock (Build.await_unlocked: the kernel's
   blocking flock, said once), then starts again, all within one bound. A
   project that does not compile is refused at once, with what dune said about
   it. *)
let build_bound = 60.0

let refuse_unbuilt ~json_output ~project_root reason =
  if json_output then print_json_refusal ~project_root reason
  else begin
    Fmt.epr "merlint: %s@." (Merlint.Build.message reason);
    Fmt.epr
      "merlint: nothing was analysed, because a verdict computed without the \
       artefacts its rules read is not a verdict about this code.@."
  end;
  Stdlib.exit Merlint_doc.Exit_status.refused

let ensure_project_built ~json_output ~clock ~fs ~root ~scopes ~targets mgr =
  let refuse reason =
    refuse_unbuilt ~json_output ~project_root:(Fpath.to_string root) reason
  in
  let deadline = Eio.Time.now clock +. build_bound in
  let on_wait holder =
    Fmt.epr
      "merlint: another dune%a holds %a, so the build has not started. Waiting \
       for it to let go, at most %gs from the first try.@."
      Fmt.(option (any " (pid " ++ int ++ any ")"))
      holder Fpath.pp root build_bound
  in
  (* A contention whose lock was free when read is not the lock's: dune said
     so of a session it could not reach. The build starts once more at once,
     and is refused if it says so again. *)
  let rec attempt ~was_free =
    match Merlint.Build.ensure_project_built ~root ~scopes ~targets mgr with
    | Ok () -> ()
    | Error (Merlint.Build.Contended _ as reason) -> (
        let left = deadline -. Eio.Time.now clock in
        if left <= 0. then refuse reason;
        match
          Eio.Time.with_timeout clock left (fun () ->
              Ok (Merlint.Build.await_unlocked ~fs ~root ~on_wait))
        with
        | Error `Timeout -> refuse reason
        | Ok `Released -> attempt ~was_free:false
        | Ok `Free -> if was_free then refuse reason else attempt ~was_free:true
        )
    | Error reason -> refuse reason
  in
  attempt ~was_free:false

(* The first bytes of [file]'s typed tree, when the build tree holds one. *)
let artefact_header ~fs ~project_root file =
  match Merlint.Build.cmt_artefact ~root:project_root file with
  | None -> None
  | Some (cmt, _) -> (
      let n = Merlint.Compiler.header_length in
      match
        Eio.Path.with_open_in
          Eio.Path.(fs / cmt)
          (fun flow -> Eio.Buf_read.(take n (of_flow ~max_size:n flow)))
      with
      | header -> Some (Fpath.v cmt, header)
      | exception (Eio.Io _ | End_of_file) -> None)

(* The format of the typed tree in [artefact], read in a few bytes per value
   its interface carries before it. *)
let typed_tree_magic ~fs artefact =
  match
    Eio.Path.with_open_in
      Eio.Path.(fs / Fpath.to_string artefact)
      (fun file ->
        Merlint.Compiler.typed_tree_magic (fun off len ->
            let buf = Cstruct.create len in
            match
              Eio.File.pread_exact file ~file_offset:(Optint.Int63.of_int off)
                [ buf ]
            with
            | () -> Some (Cstruct.to_string buf)
            | exception End_of_file -> None))
  with
  | magic -> magic
  | exception Eio.Io _ -> None

(* merlint reads the typed trees of the compiler it was built with and no
   other's. A tree another compiler built is no tree with errors in it: the
   run is refused, naming both compilers, before any of it is read as source
   the typechecker refused. The first of [files] with a typed tree answers
   for the build tree, which one compiler writes. *)
let refuse_foreign ~json_output ~fs mgr ~project_root files =
  match List.find_map (artefact_header ~fs ~project_root) files with
  | None -> ()
  | Some (artefact, header) -> (
      match Merlint.Compiler.foreign Merlint.Compiler.merlint header with
      | None -> ()
      | Some magic ->
          let tree =
            Merlint.Build.compiler ~root:(Fpath.v project_root) mgr
            |> Result.map Merlint.Compiler.version
          in
          let error =
            Merlint.Compiler.mismatch Merlint.Compiler.merlint ~artefact ~magic
              ~tree
          in
          if json_output then
            Json_report.refused ~project_root ~kind:"compiler" ~error
            |> Json_report.print
          else begin
            Fmt.epr "merlint: %s@." error;
            Fmt.epr
              "merlint: nothing was analysed, because this merlint cannot read \
               the typed trees its rules need.@."
          end;
          Stdlib.exit Merlint_doc.Exit_status.refused)

(* Whether a rule [rule_filter] enables answers [p]. *)
let enables rule_filter p =
  List.exists
    (fun rule ->
      p rule
      &&
      match rule_filter with
      | None -> true
      | Some filter ->
          Merlint.Filter.is_enabled_by_code filter (Merlint.Rule.code rule))
    Merlint.Data.all_rules

(* The rules read a unit's facts from the reader the tree's own compiler
   compiled; a run that enables a rule starts it, once the build has run. The
   format of the first of [typed_files] with a typed tree names the reader the
   cache holds for the tree, which the build need not be asked for. A reader
   that could not start fails only the runs in which a rule asks it for facts:
   {!refuse_unstarted}. *)
let with_facts ~fs mgr ~project_root ~typed_files rule_filter k =
  if not (enables rule_filter (Fun.const true)) then k None
  else
    Eio.Switch.run @@ fun sw ->
    let reader =
      lazy
        (let magic =
           List.find_map
             (fun file ->
               Option.bind
                 (Merlint.Build.typed_tree ~root:project_root file)
                 (typed_tree_magic ~fs))
             (Lazy.force typed_files)
         in
         Merlint.Reader.of_build ~sw ~fs ?magic mgr ~root:(Fpath.v project_root)
           ~cache:(Merlint.Reader.cache_dir Sys.getenv_opt))
    in
    Fun.protect
      ~finally:(fun () ->
        if Lazy.is_val reader then Merlint.Reader.stop (Lazy.force reader))
      (fun () -> k (Some reader))

(* A file [unread] has no facts: no typed tree of its unit describes it, or the
   typechecker refused it, which a build tree older than the source does as
   readily as a source error, since the typecheck reads the dependencies'
   artefacts as they were built. One [dune build] produces the artefacts the
   reader reads, so merlint runs that build itself and looks again, once per
   run. It runs after a pass rather than before one, so it fires on the files a
   run really failed to read rather than on every out-of-date artefact. Of an
   executable's module it asks for the module's own typed tree, which the byte
   compile writes, and never for the executable, whose link compiles the
   stanza's closure natively. Refusal is what is left when the build changes
   nothing. A build after which no unread file reads leaves the second pass the
   first one's inputs, so the first pass's result stands: [`Built_unread] says
   so. A run that enables a project rule reads units' imports with merlint's
   own compiler, so the build's artefacts must be that compiler's. *)
let repair_unread ?reader ~built ~reads_typed_tree ~json_output ~clock ~fs
    ~load_file ~index ~build_index mgr ~project_root ~unread =
  match (reader, unread) with
  | None, _ | _, [] -> `Not_built
  | _, _ :: _ when built -> `Not_built
  | Some reader, unread ->
      let n = List.length unread in
      if n = 1 then
        Fmt.epr "Building the file above, then analysing it again.@."
      else Fmt.epr "Building the %d files above, then analysing them again.@." n;
      let targets, scopes =
        List.fold_left
          (fun (targets, scopes) file ->
            let file = Fpath.v file in
            let file_targets =
              Project_index.typedtree_targets_of_source (build_index ()) file
            in
            (List.rev_append file_targets targets, Fpath.parent file :: scopes))
          ([], []) unread
      in
      let targets = List.sort_uniq Fpath.compare targets in
      let scopes = List.sort_uniq Fpath.compare scopes in
      ensure_project_built ~json_output ~clock ~fs ~root:(Fpath.v project_root)
        ~scopes ~targets mgr;
      if reads_typed_tree then
        refuse_foreign ~json_output ~fs mgr ~project_root
          (List.map Fpath.v unread);
      if
        Merlint.Engine.reads_any (Lazy.force reader) ~load_file
          ~index:(index ()) ~unread
      then `Built_read
      else `Built_unread

let is_ocaml_source path =
  Filename.check_suffix path ".ml" || Filename.check_suffix path ".mli"

let classify_path path =
  if not (Sys.file_exists path) then `Missing
  else if Sys.is_directory path then `Dir
  else if is_ocaml_source path then `File
  else `Other

(* A path merlint cannot find is a path it read nothing of, and reporting the
   rest ends in "All checks passed" over a file nobody looked at. The whole run
   is refused: the summary is one verdict over every argument, and the caller's
   list must be fixed before any of it means anything. *)
let missing_paths files =
  List.filter
    (fun path ->
      match classify_path path with
      | `Missing -> true
      | `Dir | `File | `Other -> false)
    files

(* A path that is there, is not a directory and is not OCaml source: merlint
   has no rule that reads one. The summary names it, but only where it is asked
   for -- the arguments -- not inside the walk of a directory argument. *)
let skipped_paths files =
  List.filter
    (fun path ->
      match classify_path path with
      | `Other -> true
      | `Dir | `File | `Missing -> false)
    files

let refuse_missing_paths files =
  match missing_paths files with
  | [] -> ()
  | missing ->
      List.iter
        (fun path -> Fmt.epr "merlint: %s: no such file or directory@." path)
        missing;
      Fmt.epr
        "merlint: nothing was analysed, because a run that skipped %s would \
         report the files it did read as the whole answer.@."
        (if List.length missing = 1 then "it" else "them");
      Stdlib.exit Merlint_doc.Exit_status.refused

(* The regular files the index of the repository at [root] records, merged:
   none when [root] holds no [.git], and a refusal when it holds one whose
   index cannot be read, which would otherwise read as a tree with no file. *)
let err_io e = Fmt.kstr (fun s -> Error s) "%a" Eio.Exn.pp_err e

let read_index ~fs root =
  let at p = Eio.Path.(fs / Fpath.to_string p) in
  match Git_eio.Repository.git_dirs ~fs root with
  | exception Eio.Io (e, _) -> err_io e
  | git_dir, _ -> (
      match Eio.Path.load (at Fpath.(git_dir / "index")) with
      | exception Eio.Io (Eio.Fs.E (Not_found _), _) -> Ok Git.Index.empty
      | exception Eio.Io (e, _) -> err_io e
      | s -> (
          match Git.Index.of_string s with
          | Ok i -> Ok i
          | Error (`Msg m) -> Error m))

let tracked_files ~fs ~json_output root =
  let root_path = Fpath.v root in
  match
    Eio.Path.kind ~follow:false
      Eio.Path.(fs / Fpath.(to_string (root_path / ".git")))
  with
  | `Not_found -> []
  | _ -> (
      match read_index ~fs root_path with
      | Error m ->
          Fmt.kstr
            (refuse_internal ~json_output ~project_root:root)
            "the Git index at %s cannot be read: %s" root m
      | Ok index ->
          Git.Index.entries index
          |> List.filter_map (fun (e : Git.Index.entry) ->
              match (e.mode, Git.Index.stage e) with
              | (Regular | Executable), Merged ->
                  Some Fpath.(root_path // v e.name)
              | _ -> None))

let resolve_cli_path raw =
  let p = Fpath.v raw in
  if Fpath.is_abs p then Fpath.normalize p
  else Fpath.normalize Fpath.(v (Sys.getcwd ()) // p)

let analyze_roots_of_files files =
  match
    List.filter_map
      (fun p ->
        match classify_path p with
        | `Dir -> Some (resolve_cli_path p)
        | `File | `Other | `Missing -> None)
      files
  with
  | [] -> None
  | roots -> Some roots

(* The files a run judges by name ({!Merlint.Context.named}): each argument
   that is no OCaml source and no directory, and each of [tracked] under a
   directory argument, or every one of them when there is no argument. *)
let named_of_files ~tracked files =
  let args =
    List.filter_map
      (fun p ->
        match classify_path p with
        | `Other -> Some (resolve_cli_path p)
        | `Dir | `File | `Missing -> None)
      files
  in
  let under =
    match (files, analyze_roots_of_files files) with
    | [], _ -> tracked
    | _, None -> []
    | _, Some roots ->
        List.filter
          (fun f -> List.exists (fun r -> Fpath.is_prefix r f) roots)
          tracked
  in
  List.sort_uniq Fpath.compare (args @ under)

(* The files the index tracks, those the run judges by name, and the
   arguments no rule this run enables reads. *)
let by_name ~fs ~json_output ?rule_filter project_root files =
  let tracked = tracked_files ~fs ~json_output project_root in
  let enabled code =
    match rule_filter with
    | None -> true
    | Some f -> Merlint.Filter.is_enabled_by_code f code
  in
  let skipped =
    List.filter
      (fun p -> not (Merlint.Script.judged ~enabled (resolve_cli_path p)))
      (skipped_paths files)
  in
  (tracked, named_of_files ~tracked files, skipped)

(* Narrow [analyze_set] from CLI arguments: bare-file arguments enumerate the
   files directly, a directory argument rides in [analyze_roots], and no argument
   leaves both empty. Arguments naming only paths merlint has no rule for
   enumerate the empty set rather than falling back to the whole index. *)
let analyze_set_of_files files =
  match files with
  | [] -> None
  | _ -> (
      (* Asked of the paths as they will be read, so a file that goes away
         between the command line and here refuses too. *)
      refuse_missing_paths files;
      let explicit =
        List.filter_map
          (fun p ->
            match classify_path p with
            | `File -> Some (resolve_cli_path p)
            | `Dir | `Other | `Missing -> None)
          files
      in
      match (explicit, analyze_roots_of_files files) with
      | [], Some _ -> None
      | explicit, _ -> Some explicit)

(* The directories whose [check] alias the [--build] warm-up must build: a
   directory argument is its own scope, a file argument is scoped by the
   directory holding it, and with nothing to scope to, both cover the whole
   project. *)
let build_scopes_of_files files =
  List.filter_map
    (fun p ->
      match classify_path p with
      | `Dir -> Some (resolve_cli_path p)
      | `File -> Some (Fpath.parent (resolve_cli_path p))
      | `Other | `Missing -> None)
    files

(* A path outside the dune root is a path merlint will not read, since every
   rule resolves its sources under that root. Refused here, where the root has
   just been chosen, naming both the root and the path so the caller does not
   look for the fault in the path alone. *)
let refuse_paths_outside_root ~project_root files =
  let root = Project_index.Path.v project_root in
  let outside =
    List.filter_map
      (fun path ->
        let path = Project_index.Path.v path in
        if Project_index.Path.is_descendant ~ancestor:root path then None
        else Some path)
      files
  in
  match outside with
  | [] -> ()
  | outside ->
      (* The resolved path, not the argument as written, so the caller can check
         it against the root the same way. *)
      List.iter
        (fun path ->
          Fmt.epr "merlint: %s is outside the dune root %s@."
            (Project_index.Path.to_string path)
            project_root)
        outside;
      Fmt.epr
        "merlint: nothing was analysed, because no rule reads a source from \
         outside the root the run resolved.@.";
      Stdlib.exit Merlint_doc.Exit_status.refused

let scopes_of_files ~project_root files =
  match files with
  | [] -> [ Root (Fpath.v project_root) ]
  | files ->
      List.filter_map
        (fun p ->
          match classify_path p with
          | `Dir -> Some (Argument (p, resolve_cli_path p))
          | `File | `Other | `Missing -> None)
        files

let load_file_via_eio fs filename = Eio.Path.load Eio.Path.(fs / filename)

let project_root_of_files = function
  | file :: _ -> Merlint.Project.root file
  | [] -> Merlint.Project.root "."

(* A checkout whose dependencies resolve only inside a larger workspace is
   built there, so when its merlint.toml names that workspace the whole analysis
   moves to the paths the workspace knows these files by. A declaration that
   does not apply here is a note, not a refusal: the run continues where it
   stands. *)
let redirect_analysis files =
  let anchor = match files with file :: _ -> file | [] -> "." in
  match Merlint.Project.workspace_link anchor with
  | Error msg ->
      Fmt.epr "Note: %s@." msg;
      Fmt.epr "Analysing this tree where it stands.@.";
      None
  | Ok None -> None
  | Ok (Some { Merlint.Project.checkout; workspace; path }) ->
      let into_workspace file =
        let file = resolve_cli_path file in
        if Fpath.equal (Fpath.to_dir_path file) checkout then
          Fpath.to_string path
        else
          match Fpath.rem_prefix checkout file with
          | Some rel -> Fpath.(to_string (path // rel))
          | None -> Fpath.to_string file
      in
      let files =
        match files with
        | [] -> [ Fpath.to_string path ]
        | files -> List.map into_workspace files
      in
      Some (files, Fpath.to_string workspace)

(* A scope's [check] alias is recursive, so a directory under one is built
   with it. *)
let covered_by scopes dir =
  let dir = Fpath.to_dir_path dir in
  List.exists
    (fun scope -> Fpath.is_prefix (Fpath.to_dir_path scope) dir)
    scopes

(* The [--build] the engine runs once the analysis set is fixed: the check
   alias of each scope the command line named, and of each directory holding a
   source a project rule will read beyond that set. Nothing named at all is
   the whole project, which covers every read. *)
let build_project mgr ~json_output ~clock ~fs ~project_root ~build_scopes reads
    =
  Log.info (fun m -> m "Building project...");
  let scopes =
    match build_scopes with
    | [] -> []
    | scopes ->
        List.map Fpath.parent reads
        |> List.sort_uniq Fpath.compare
        |> List.filter (fun dir -> not (covered_by scopes dir))
        |> List.append scopes
  in
  ensure_project_built ~json_output ~clock ~fs ~root:(Fpath.v project_root)
    ~scopes ~targets:[] mgr;
  Log.info (fun m -> m "Build done.")

let monorepo_for_index project_root =
  Fpath.(v project_root |> normalize |> rem_empty_seg)

let resolve_index_root raw =
  let p = Fpath.v raw in
  if Fpath.is_abs p then Fpath.normalize p
  else Fpath.normalize Fpath.(v (Sys.getcwd ()) // p)

(* [root] covers [monorepo] when it is that directory or one above it. Both
   sides lose a trailing empty segment first, so [.] and [monorepo] compare
   equal for one directory. *)
let root_covers ~monorepo root =
  let root = normalize_fpath root and monorepo = normalize_fpath monorepo in
  Fpath.equal root monorepo || Fpath.is_prefix root monorepo

let index_roots_of_files = function
  | [] -> None
  | xs -> Some (List.map resolve_index_root xs)

(* The run's index and the whole tree's, from one scan: the whole one is
   assembled from the same partials on first demand. *)
let build_project_views ~fs ~monorepo ?overlay ?roots ?installed ?switch_root ()
    =
  let t0 = Unix.gettimeofday () in
  let scoped, whole =
    Project_index.build_views ~cache:Project_index_code.digest ?overlay ?roots
      ?installed ?switch_root ~fs ~monorepo ()
  in
  Log.info (fun m ->
      m "Project_index.build: %.0f ms" ((Unix.gettimeofday () -. t0) *. 1000.0));
  let whole =
    lazy
      (let t0 = Unix.gettimeofday () in
       let whole = Lazy.force whole in
       Log.info (fun m ->
           m "Project_index.whole: %.0f ms"
             ((Unix.gettimeofday () -. t0) *. 1000.0));
       whole)
  in
  (scoped, whole)

(* The installed-package roots ([_opam/lib], [_build/install]) are scanned only
   to resolve external library uses to their providing package, which only the
   dependency-hygiene rules need; otherwise they are skipped. *)
let installed_index_mode rule_filter =
  let dep_rule_enabled =
    match rule_filter with
    | None -> true
    | Some filter ->
        List.exists
          (Merlint.Filter.is_enabled_by_code filter)
          [ "E941"; "E943"; "E944"; "E956"; "E961"; "E962" ]
  in
  if dep_rule_enabled then Project_index.Referenced else Project_index.Skip

(* The two indexes a run reads, from one scan made on first access, each
   reading the tree as [overlay] has it.

   The first is scoped to what this run was asked about. Every rule reads it,
   and the ones that answer "I cannot tell" rather than guess when it is
   partial go on doing that.

   The second is the whole source tree, for a rule whose question is about the
   project and cannot be answered from a scope: over a one-file scope a module a
   sibling package provides reads as a module nobody provides. It is assembled
   from the partials the first one's scan made, only if such a rule reads it,
   and a caller that narrowed nothing gets the first one back. *)
let project_indexes ~fs ~monorepo ~overlay ~installed ~index_roots =
  let switch_root = Option.map Fpath.v (Sys.getenv_opt "OPAM_SWITCH_PREFIX") in
  let views =
    lazy
      (build_project_views ~fs ~monorepo ~overlay ?roots:index_roots ~installed
         ?switch_root ())
  in
  let build_index () = fst (Lazy.force views) in
  let whole_index () = Lazy.force (snd (Lazy.force views)) in
  (build_index, whole_index)

(* Whether the index a run over [index_roots] builds leaves part of the source
   tree out. A root at [monorepo] or above it narrows nothing; anything below
   leaves packages unscanned. *)
let index_is_partial ~monorepo = function
  | None -> false
  | Some roots -> not (List.exists (root_covers ~monorepo) roots)

(* The files whose typed trees answer for the run's tree: the ones named, or
   every source of the index. *)
let typed_files ?analyze_set ?analyze_roots build_index =
  lazy
    (match analyze_set with
    | Some files -> files
    | None -> Project_index.source_files ?roots:analyze_roots (build_index ()))

(* The build a run makes before it reads anything, when asked to. *)
let warm_up ~build mgr ~json_output ~clock ~fs ~project_root ~build_scopes =
  if build then
    Some (build_project mgr ~json_output ~clock ~fs ~project_root ~build_scopes)
  else None

let analyze_files mgr clock fs domain_mgr ?(exclude_patterns = []) ?rule_filter
    ?(show_profile = false) ?(build = false) ?(bail = false)
    ?(include_vendored = false) ?(json_output = false)
    ?(overlay = Project_index.Overlay.empty) ?watch ?(fix = false) files =
  let load_file = Overlay.load overlay (load_file_via_eio fs) in
  let files, project_root =
    match redirect_analysis files with
    | Some (files, workspace) -> (files, workspace)
    | None -> (files, project_root_of_files files)
  in
  Log.info (fun m -> m "Dune root: %s (cwd: %s)" project_root (Sys.getcwd ()));
  if not json_output then Fmt.pr "Dune root: %s@." project_root;
  refuse_paths_outside_root ~project_root files;
  Log.info (fun m -> m "Scanning project structure...");
  let analyze_set = analyze_set_of_files files in
  let analyze_roots = analyze_roots_of_files files in
  let tracked, named, skipped =
    by_name ~fs ~json_output ?rule_filter project_root files
  in
  let scopes = scopes_of_files ~project_root files in
  let build_scopes = build_scopes_of_files files in
  let monorepo = monorepo_for_index project_root in
  let index_roots = index_roots_of_files files in
  let index_is_partial = index_is_partial ~monorepo index_roots in
  let installed = installed_index_mode rule_filter in
  let build_index, whole_index =
    project_indexes ~fs ~monorepo ~overlay ~installed ~index_roots
  in
  (* Analysis reads the overlay, while Dune builds the physical checkout.
     Both views stay lazy: the live layout is read only for an unread repair. *)
  let repair_index, _ =
    project_indexes ~fs ~monorepo ~overlay:Project_index.Overlay.empty
      ~installed ~index_roots
  in
  let build =
    warm_up ~build mgr ~json_output ~clock ~fs ~project_root ~build_scopes
  in
  let reads_typed_tree = enables rule_filter Merlint.Rule.reads_typed_tree in
  let typed_files = typed_files ?analyze_set ?analyze_roots build_index in
  if reads_typed_tree then
    refuse_foreign ~json_output ~fs mgr ~project_root (Lazy.force typed_files);
  with_facts ~fs mgr ~project_root ~typed_files rule_filter @@ fun reader ->
  run_analysis ~domain_mgr ?reader ~fs ~load_file ~json_output ?build ?watch
    ~named ~tracked
    ~repair:
      (repair_unread ?reader ~built:(Option.is_some build) ~reads_typed_tree
         ~json_output ~clock ~fs ~load_file ~index:build_index
         ~build_index:repair_index mgr)
    ~skipped ~scopes ~index_is_partial project_root analyze_set analyze_roots
    build_index whole_index rule_filter show_profile ~bail
    ~exclude:(exclude_patterns @ Overlay.absent ~root:project_root overlay)
    ~include_vendored ~fix

let files =
  let doc =
    "OCaml source files or directories to analyze. If none specified, analyzes \
     all .ml and .mli files in the current dune project."
  in
  Arg.(value & pos_all string [] & info [] ~docv:"FILE|DIR" ~doc)

let exclude_flag =
  let doc =
    "Exclude files matching these patterns (can be used multiple times). \
     Supports simple glob patterns with * and path matching."
  in
  Arg.(value & opt_all string [] & info [ "exclude"; "e" ] ~docv:"PATTERN" ~doc)

let rules_flag =
  let doc =
    "Filter rules to enable/disable specific checks. Simple format: --rules \
     all-E110-E205 (all except E110 and E205), --rules E300+E305 (only these \
     two), --rules all-100..199 (all except codes 100-199). No quotes needed!"
  in
  Arg.(value & opt (some string) None & info [ "rules"; "r" ] ~docv:"SPEC" ~doc)

let profile_flag =
  let doc = "Show profiling statistics for analysis operations" in
  Arg.(value & flag & info [ "profile"; "p" ] ~doc)

let bail_flag =
  let doc = "Report only the first issue in normal report order." in
  Arg.(value & flag & info [ "bail" ] ~doc)

let include_vendored_flag =
  let doc =
    "Also analyze the sources and $(b,dune) files under the subtrees any \
     $(b,dune) file marks $(b,(vendored_dirs ...)), which every rule skips by \
     default."
  in
  Arg.(value & flag & info [ "include-vendored" ] ~doc)

let show_config_flag =
  let doc =
    "Show the loaded configuration and exit (useful for debugging merlint.toml \
     files)"
  in
  Arg.(value & flag & info [ "show-config" ] ~doc)

let overlay_flag =
  let doc =
    "Read files as $(docv) says, the overlay of $(b,go build -overlay): a JSON \
     object whose $(b,Replace) member maps each path, absolute or relative to \
     the working directory, to the file holding the contents to read in its \
     place, or to the empty string for a path to leave out of the run. The \
     project index reads its $(b,dune), $(b,dune-project) and $(b,.opam) files \
     through it too. A missing typed tree is rebuilt from the live checkout's \
     build layout; the replacement sources are analyzed against that build."
  in
  Arg.(value & opt (some file) None & info [ "overlay" ] ~docv:"FILE" ~doc)

let build_flag =
  let doc =
    "Run 'dune build @check' and refresh stale .cmt/.cmti artifacts before \
     analysis."
  in
  Arg.(value & flag & info [ "build" ] ~doc)

let fix_flag =
  let doc =
    "Apply the rewrite each finding carries to the file it names, and report \
     each finding that carries none, or whose rewrite overlaps one applied \
     before it, as $(i,FILE:LINE:COL: [CODE] MESSAGE (no edit)). Prints the \
     number of edits made in each file and $(i,Fixed N of M findings.); the \
     exit status is that of a run that found only the findings left."
  in
  Arg.(value & flag & info [ "fix" ] ~doc)

(* Load the merlint.toml governing this run before anything else does, so a
   config merlint refuses ends the run as the user error it is rather than as an
   uncaught exception. *)
let check_configuration files =
  let path = match files with [] -> Sys.getcwd () | path :: _ -> path in
  match Merlint.Config.load path with
  | _ -> ()
  | exception Failure msg ->
      (* The message already opens with "merlint config: <file>:". *)
      Fmt.epr "%s@." msg;
      (* Refused, not a finding: the status that means "the code merlint read
         has issues" would be reporting on code nothing looked at. *)
      Stdlib.exit Merlint_doc.Exit_status.refused

let show_configuration files =
  let path = match files with [] -> Sys.getcwd () | path :: _ -> path in
  let project_root = Merlint.Project.root path in
  let config_files = Merlint.Project.config_files path in
  let config = Merlint.Config.load path in
  Fmt.pr "=== Merlint Configuration ===@.";
  Fmt.pr "Dune root: %s@." project_root;
  (match config_files with
  | [] -> Fmt.pr "Config files: (none, using defaults)@."
  | files ->
      Fmt.pr "Config files:@.";
      List.iter (fun f -> Fmt.pr "  %s@." f) files);
  Fmt.pr "@.Settings:@.";
  Fmt.pr "  max_complexity: %d@." config.max_complexity;
  Fmt.pr "  max_function_length: %d@." config.max_function_length;
  Fmt.pr "  max_module_length: %d@." config.max_module_length;
  Fmt.pr "  max_nesting: %d@." config.max_nesting;
  Fmt.pr "  exempt_data_definitions: %b@." config.exempt_data_definitions;
  Fmt.pr "  max_underscores_in_name: %d@." config.max_underscores_in_name;
  Fmt.pr "  min_name_length_underscore: %d@." config.min_name_length_underscore;
  Fmt.pr "  allow_obj_magic: %b@." config.allow_obj_magic;
  Fmt.pr "  allow_str_module: %b@." config.allow_str_module;
  Fmt.pr "  allow_catch_all_exceptions: %b@." config.allow_catch_all_exceptions;
  Fmt.pr "  require_ocamlformat_file: %b@." config.require_ocamlformat_file;
  Fmt.pr "  require_mli_files: %b@." config.require_mli_files;
  Fmt.pr "@.Exclusions:@.";
  if Merlint.Rule_config.equal config.exclusions Merlint.Rule_config.empty then
    Fmt.pr "  (none)@."
  else Fmt.pr "  %a@." Merlint.Rule_config.pp config.exclusions;
  Stdlib.exit 0

let parse_rule_filter rules_spec =
  match rules_spec with
  | None -> None
  | Some spec -> (
      match Merlint.Filter.parse spec with
      | Ok filter -> Some filter
      | Error msg ->
          Log.err (fun m -> m "Invalid rules specification: %s" msg);
          (* Same refusal: no rule was selected, so no rule ran. *)
          Stdlib.exit Merlint_doc.Exit_status.refused)

let reading_flag =
  let doc =
    "Name in the JSON report's $(b,reading) each rule that read the source \
     $(docv) (repeatable), or, judging a package, read $(docv) as one of the \
     package's $(b,.opam), $(b,dune-project) or $(b,dune) files: an \
     $(b,--overlay) run that replaces it can answer differently for those \
     rules and for no other."
  in
  Arg.(value & opt_all string [] & info [ "reading" ] ~docv:"FILE" ~doc)

let files_from_flag =
  let doc =
    "Analyze each path $(docv) names, one per line, beside the $(i,FILE|DIR) \
     arguments: a caller with more paths than a command line holds names them \
     here."
  in
  Arg.(value & opt (some string) None & info [ "files-from" ] ~docv:"LIST" ~doc)

let reading_from_flag =
  let doc =
    "Take each path $(docv) names, one per line, as a $(b,--reading) source."
  in
  Arg.(
    value & opt (some string) None & info [ "reading-from" ] ~docv:"LIST" ~doc)

(* The paths of a [--files-from] or [--reading-from] list, one per line. A
   list merlint cannot read, or that names no path, is refused: a run over the
   positional arguments alone, or over the whole project when there are none,
   would answer a question the caller did not ask. *)
let paths_from flag = function
  | None -> []
  | Some list -> (
      match In_channel.with_open_text list In_channel.input_all with
      | exception Sys_error msg ->
          Fmt.epr "merlint: %s %s: %s@." flag list msg;
          Stdlib.exit Merlint_doc.Exit_status.refused
      | contents -> (
          match
            String.split_on_char '\n' contents
            |> List.filter (fun p -> String.trim p <> "")
          with
          | [] ->
              Fmt.epr "merlint: %s %s names no path@." flag list;
              Stdlib.exit Merlint_doc.Exit_status.refused
          | paths -> paths))

(* An overlay merlint cannot read is refused: a run that read the files as
   they are would answer a question the caller did not ask. *)
let parse_overlay = function
  | None -> Project_index.Overlay.empty
  | Some path -> (
      match Overlay.of_file path with
      | Ok overlay -> overlay
      | Error msg ->
          Fmt.epr "merlint: %s@." msg;
          Stdlib.exit Merlint_doc.Exit_status.refused)

(* A fix rewrites the files on disk, and an overlay has the run read others in
   their place: the edits would land on bytes the rules never saw. *)
let refuse_fix_with_overlay ~fix overlay =
  if fix && Option.is_some overlay then begin
    Fmt.epr
      "merlint: --fix rewrites the files on disk, and --overlay has the run \
       read other contents in their place.@.";
    Stdlib.exit Merlint_doc.Exit_status.refused
  end

let main exclude_patterns rules_spec ~show_profile ~show_config ~build ~bail
    ~include_vendored ~overlay ~reading ~reading_from ~fix ~files_from files ()
    =
  let files = files @ paths_from "--files-from" files_from in
  let reading = reading @ paths_from "--reading-from" reading_from in
  check_configuration files;
  refuse_missing_paths files;
  refuse_fix_with_overlay ~fix overlay;
  if show_config then show_configuration files
  else
    let rule_filter = parse_rule_filter rules_spec in
    let overlay = parse_overlay overlay in
    let json_output = Observe.json_enabled () in
    (* The display owns whichever stream it is given, so under --json stdout
       belongs to the document alone. *)
    let ppf = if json_output then Fmt.stderr else Fmt.stdout in
    Eio_main.run @@ fun env ->
    let clock = Eio.Stdenv.clock env in
    Console_eio.run ~clock:(Eio.Stdenv.mono_clock env) ~ppf @@ fun _root ->
    let mgr = Eio.Stdenv.process_mgr env in
    let fs = Eio.Stdenv.fs env in
    let domain_mgr = Eio.Stdenv.domain_mgr env in
    analyze_files mgr clock fs domain_mgr ~exclude_patterns ?rule_filter
      ~show_profile ~build ~bail ~include_vendored ~json_output ~overlay
      ~watch:(List.map resolve_cli_path reading)
      ~fix files

let analyze_term =
  let json_log_reporter ~app:_ ~base:_ () = Observe.reporter () in
  Term.(
    const
      (fun
        e
        r
        p
        bail
        c
        b
        vendored
        overlay
        reading
        reading_from
        fix
        files_from
        f
        u
      ->
        main e r ~show_profile:p ~show_config:c ~build:b ~bail
          ~include_vendored:vendored ~overlay ~reading ~reading_from ~fix
          ~files_from f u)
    $ exclude_flag $ rules_flag $ profile_flag $ bail_flag $ show_config_flag
    $ build_flag $ include_vendored_flag $ overlay_flag $ reading_flag
    $ reading_from_flag $ fix_flag $ files_from_flag $ files
    $ Observe.setup ~json_reporter:(Some json_log_reporter) "merlint")

let exits = Merlint_doc.Exit_status.exits

let scan =
  let doc = "Scan OCaml code for style issues" in
  let man =
    [
      `S Manpage.s_description;
      `P
        "$(tname) scans OCaml source files and reports issues with modern \
         OCaml coding conventions.";
      `P
        "It uses Merlin to parse the OCaml AST and checks for naming \
         conventions, complexity, documentation, and code style issues.";
      `P
        "If no files or directories are specified, it scans all .ml and .mli \
         files in the current dune project (searching upward for \
         dune-project).";
      `P
        "$(tname) respects Dune's $(b,(vendored_dirs ...)) stanzas and skips \
         those vendored source subtrees automatically.";
      `P "Run $(b,merlint help config) for the configuration file format.";
    ]
  in
  let info = Cmd.info "scan" ~version:Version.string ~doc ~man ~exits in
  Cmd.v info analyze_term

let cmd =
  let doc = "Analyze OCaml code for style issues" in
  let man =
    [
      `S Manpage.s_description;
      `P
        "$(mname) scans OCaml source files and reports issues with modern \
         coding conventions: complexity, naming, documentation, style, project \
         structure, and test discipline.";
      `P
        "$(mname) respects Dune's $(b,(vendored_dirs ...)) stanzas and skips \
         those vendored source subtrees automatically.";
      `S "RULES";
      `P
        "Each issue is tagged with an error code such as $(b,E100). To see the \
         description, hint, and good/bad examples for a rule, run:";
      `Pre "  $(mname) help E100";
      `P
        "The same renderer powers the generated HTML reference and Markdown \
         style guide via $(b,merlint help --all --format=html|md -o FILE).";
      `S Manpage.s_examples;
      `P "Scan the current project:";
      `Pre "  $(mname)";
      `P "Browse rule E100:";
      `Pre "  $(mname) help E100";
      `P "Show the configuration reference:";
      `Pre "  $(mname) help config";
      `S Manpage.s_see_also;
      `P "$(mname)-scan(1), $(mname)-config(1), $(mname)-help(1)";
    ]
  in
  let info = Cmd.info "merlint" ~version:Version.string ~doc ~man ~exits in
  Cmd.group ~default:analyze_term info [ scan; Cmd_config.cmd; Cmd_help.cmd ]

(* Cmdliner's [Cmd.group] invokes the default term only with zero positionals,
   so when argv.(1) is not a known subcommand or a help/version flag, splice
   [scan] in front. *)
let known_first_args = [ "scan"; "config"; "help" ]

let rewrite_argv argv =
  match Array.to_list argv with
  | prog :: arg :: rest
    when (not (List.mem arg known_first_args))
         && (String.length arg = 0 || arg.[0] <> '-') ->
      Array.of_list (prog :: "scan" :: arg :: rest)
  | _ -> argv

let () = Stdlib.exit (Cmd.eval ~argv:(rewrite_argv Sys.argv) cmd)
