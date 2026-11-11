type payload = {
  directory : string;
  kind :
    [ `missing_runtest
    | `missing_fuzz
    | `missing_both
    | `fuzz_missing_corpus
    | `fuzz_missing_gen_corpus
    | `fuzz_missing_afl_profile ];
}

let issue ~loc dir kind = Issue.v ~loc { directory = dir; kind }

let presence_issues ~loc dir ~has_runtest ~has_fuzz =
  match (has_runtest, has_fuzz) with
  | true, true -> []
  | false, false -> [ issue ~loc dir `missing_both ]
  | false, true -> [ issue ~loc dir `missing_runtest ]
  | true, false -> [ issue ~loc dir `missing_fuzz ]

let fuzz_content_issues ~loc dir dune =
  let fuzz_rule =
    Dune.File.rules dune
    |> List.find_opt (fun rule -> List.mem "fuzz" (Dune.File.Rule.aliases rule))
  in
  let run_args =
    match fuzz_rule with
    | None -> []
    | Some rule -> Dune.File.Rule.run_actions rule
  in
  let has_run_arg arg =
    List.exists (fun args -> List.exists (( = ) arg) args) run_args
  in
  let has_run_args args =
    let rec starts_with needle haystack =
      match (needle, haystack) with
      | [], _ -> true
      | x :: xs, y :: ys when x = y -> starts_with xs ys
      | _ -> false
    in
    let rec loop haystack =
      match haystack with
      | [] -> args = []
      | _ :: xs as ys -> starts_with args ys || loop xs
    in
    List.exists loop run_args
  in
  let has_corpus =
    match fuzz_rule with
    | Some rule ->
        Dune.File.Rule.has_source_tree_dep rule "corpus"
        || Dune.File.Rule.has_source_tree_dep rule "input"
        || has_run_args [ "--gen-corpus"; "corpus" ]
    | None -> false
  in
  let has_gen_corpus = has_run_arg "--gen-corpus" in
  let has_afl_profile =
    match fuzz_rule with
    | Some rule -> Dune.File.Rule.enabled_if_profile rule = Some "afl"
    | None -> false
  in
  [
    (has_corpus, `fuzz_missing_corpus);
    (has_gen_corpus, `fuzz_missing_gen_corpus);
    (has_afl_profile, `fuzz_missing_afl_profile);
  ]
  |> List.filter_map (fun (present, kind) ->
      if present then None else Some (issue ~loc dir kind))

let parse_dune ctx file =
  match Dune.of_string (Dune.Codec.file ()) (Context.file_content ctx file) with
  | Ok dune -> Some dune
  | Error _ -> None
  | exception File_view.Analysis_error _ -> None

(* The files a [(dynamic_include FILE)] of [dir]'s tree loads, as paths of the
   source tree: dune builds each one and reads its stanzas in place of the
   include. A driver that prints its rules into FILE attaches its properties
   to runtest this way. *)
let dynamic_includes ctx dir =
  Project_index.dune_dirs (Context.index ctx)
  |> List.filter_map (fun d ->
      match Context.resolve ctx d with
      | d when Project_index.Path.is_descendant ~ancestor:dir d ->
          Some (d, Project_index.Path.fpath d)
      | _ | (exception Invalid_argument _) -> None)
  |> List.concat_map (fun (d, fd) ->
      match parse_dune ctx Project_index.Path.(d / "dune") with
      | None -> []
      | Some dune ->
          Dune.File.dynamic_includes dune
          |> List.filter_map (fun f ->
              match Fpath.of_string f with
              | Error _ -> None
              | Ok f -> (
                  try Some (Context.resolve ctx Fpath.(fd // f))
                  with Invalid_argument _ -> None)))

(* Whether a file [dir]'s tree includes, as the build holds it, defines
   [alias]: [None] when one of them is not built, so the rules it holds are
   not known. *)
let generated_alias ctx dir alias =
  let root = Context.project_root ctx in
  let built =
    Project_index.Path.v
      (Dune.Root.default_context_dir
         (Project_index.Path.to_string (Context.project_root ctx)))
  in
  List.fold_left
    (fun acc file ->
      let generated =
        Project_index.Path.under ~root:built
          (Project_index.Path.relative_to ~root file)
      in
      match (acc, parse_dune ctx generated) with
      | Some true, _ -> Some true
      | _, None -> None
      | acc, Some dune ->
          Option.map (fun a -> a || Dune.File.has_rule_alias dune alias) acc)
    (Some false) (dynamic_includes ctx dir)

let check_dir ctx dir =
  match parse_dune ctx Project_index.Path.(dir / "dune") with
  | None -> []
  | Some dune ->
      let has_runtest =
        Dune.File.has_rule_alias dune "runtest"
        ||
        match generated_alias ctx dir "runtest" with
        | Some found -> found
        | None ->
            Context.cannot_evaluate ctx ~rule:"E724"
              (Fmt.str
                 "whether %s runs its properties under runtest: a file its \
                  dune files include is not built"
                 (Project_index.Path.display_dir dir));
            true
      in
      let has_fuzz = Dune.File.has_rule_alias dune "fuzz" in
      let loc =
        Merlin.Location.v
          ~file:(Project_index.Path.to_string Project_index.Path.(dir / "dune"))
          ~start_line:1 ~start_col:0 ~end_line:1 ~end_col:0
      in
      let display_dir = Project_index.Path.display_dir dir in
      let issues = presence_issues ~loc display_dir ~has_runtest ~has_fuzz in
      if has_fuzz then issues @ fuzz_content_issues ~loc display_dir dune
      else issues

(** Check that fuzz dune files contain required rule aliases with proper
    content. *)
let check (ctx : Context.project) =
  List.concat_map (check_dir ctx) (Context.fuzz_dirs ctx)

let pp ppf { directory; kind } =
  match kind with
  | `missing_runtest ->
      Fmt.pf ppf
        "Fuzz directory '%s' is missing (rule (alias runtest) ...) for \
         property-based testing"
        directory
  | `missing_fuzz ->
      Fmt.pf ppf
        "Fuzz directory '%s' is missing (rule (alias fuzz) ...) for AFL \
         campaigns"
        directory
  | `missing_both ->
      Fmt.pf ppf
        "Fuzz directory '%s' is missing both (rule (alias runtest) ...) and \
         (rule (alias fuzz) ...) build rules"
        directory
  | `fuzz_missing_corpus ->
      Fmt.pf ppf
        "Fuzz directory '%s' (alias fuzz) rule should depend on (source_tree \
         corpus) for seed inputs"
        directory
  | `fuzz_missing_gen_corpus ->
      Fmt.pf ppf
        "Fuzz directory '%s' (alias fuzz) rule should use fuzz.exe \
         --gen-corpus to generate seed corpus"
        directory
  | `fuzz_missing_afl_profile ->
      Fmt.pf ppf
        "Fuzz directory '%s' (alias fuzz) rule should use (enabled_if (= \
         %%{profile} afl)) to only run under AFL profile"
        directory

let rule =
  Rule.v ~code:"E724" ~title:"Missing Fuzz Build Rules" ~category:Testing
    ~hint:
      "Each fuzz directory should have (rule (alias runtest) ...) for \
       property-based testing during dune test, written in its dune file or \
       printed by its driver into a file a dune file of its tree includes, as \
       nox-dune.cases documents, and (rule (alias fuzz) ...) using fuzz.exe \
       --gen-corpus for AFL fuzzing campaigns."
    ~examples:[] ~pp (Project check)
