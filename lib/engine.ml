(** Linting engine *)

let src = Logs.Src.create "merlint.engine" ~doc:"Linting engine"

module Log = (val Logs.src_log src : Logs.LOG)

type exclusion_stats = { rule : string; file : string }
type incomplete = Crashed | Unevaluated

type failure = {
  rule : string option;
  file : string option;
  kind : incomplete;
  error : string;
}

type result = {
  issues : Rule.Run.result list;
  excluded : exclusion_stats list;
  files_analyzed : int;
  rules_applied : int;
  unresolved_files : string list;
  uncompilable_files : string list;
  recovered_files : string list;
  unclaimed_files : string list;
  unbuilt_files : string list;
  failed : failure list;
  reading : string list;
}

(* What one unit of work produced: one analysed file, or one project-rule job.
   [applied] is the codes of the rules that actually ran over that unit, which
   the run's rule count is summed from. *)
type outcome = {
  found : Rule.Run.result list;
  dropped : exclusion_stats list;
  applied : string list;
  failed : failure list;
}

let no_outcome = { found = []; dropped = []; applied = []; failed = [] }

(* What a rule that raised leaves behind. The exception's own text is shown;
   the backtrace goes to the debug log and only when the program was started
   with backtraces on. *)
let failure_of_exn ?rule ?file exn =
  let error = Printexc.to_string exn in
  let backtrace = Printexc.get_backtrace () in
  Log.debug (fun m ->
      m "%s raised %s:@\n%s"
        (match rule with Some code -> code | None -> "file analysis")
        error backtrace);
  { rule; file; kind = Crashed; error }

(* A rule that consulted the index for a fact it does not hold ran to the end
   and still could not decide, so it comes back beside the crashes rather than
   beside the findings: same shape of gap, different remedy. It stays in
   [applied] -- unlike a crash -- because the rule did run, and over most of
   what it was given it decided; what it could not decide is named here. *)
let unevaluated_of (rule, question) =
  { rule = Some rule; file = None; kind = Unevaluated; error = question }

(* A bounded sample: naming every file of a whole-repo run buries the message
   the warning is carrying. *)
let sample_limit = 10

(* The cap is a default, not a ceiling. A run whose whole blind spot is the
   answer -- enumerating what a repo-wide scan could not look at -- asks for
   more detail, and that is what raising the log level means; the JSON document
   carries the same sets in full whatever the level. Without this a caller had
   to rediscover the rest by hand, one directory at a time. *)
let names_every_file () =
  match Logs.level () with Some (Logs.Info | Logs.Debug) -> true | _ -> false

let pp_sample ppf files =
  let sample =
    if names_every_file () then files
    else List.filteri (fun i _ -> i < sample_limit) files
  in
  List.iter (fun file -> Fmt.pf ppf "@,%s" file) sample;
  let extra = List.length files - List.length sample in
  if extra > 0 then
    Fmt.pf ppf
      "@,... and %d more (-v names every one; --json carries the whole set)"
      extra

(* Membership over a set of paths, compared after normalisation: the backend
   names a file as it was handed it and the index as it walked to it, and the
   two spell the same file differently. *)
let path_mem paths =
  let norm s = Fpath.(v s |> normalize |> to_string) in
  let tbl = Hashtbl.create 64 in
  List.iter (fun p -> Hashtbl.replace tbl (norm (Fpath.to_string p)) ()) paths;
  fun f -> Hashtbl.mem tbl (norm f)

(* A file whose artefact no longer describes it is typechecked instead, so the
   only files a run cannot look at are the ones nothing could say what to type
   against. Missing: a stanza compiles the file and this build tree holds no
   artefact for it, which a build of the stanza produces, and the only case that
   warrants the warning. Unavailable: no artefact is expected -- a gated stanza
   the host does not build, or an mdx prelude. The question is asked of [analyzed] alone. *)
let warn_unresolved ~index ~analyzed ~unclaimed stats =
  let in_scope = path_mem analyzed in
  let is_unclaimed = path_mem unclaimed in
  let expects_no_artefact =
    path_mem (Project_index.artefact_free_source_files index)
  in
  let _unavailable, missing =
    List.filter
      (fun f -> in_scope f && not (is_unclaimed f))
      stats.Merlin.unresolved_files
    |> List.partition expects_no_artefact
  in
  (if missing <> [] then
     let n = List.length missing in
     Log.warn (fun m ->
         m
           "@[<v>%d file%s no typedtree: a stanza compiles %s, but this build \
            tree holds no artefact for %s, so the rules that read a typedtree \
            were skipped. A build of the %s produces %s.%a@]"
           n
           (if n = 1 then " has" else "s have")
           (if n = 1 then "it" else "them")
           (if n = 1 then "it" else "them")
           (if n = 1 then "stanza" else "stanzas")
           (if n = 1 then "one" else "them")
           pp_sample missing));
  missing

(* Another way a run can be left without a typedtree: the typechecker refused
   the source. It gets its own warning, naming what clears it, and is asked of
   [analyzed] alone. *)
let warn_uncompilable ~analyzed ~unclaimed stats =
  let in_scope = path_mem analyzed in
  let is_unclaimed = path_mem unclaimed in
  let broken =
    List.filter
      (fun f -> in_scope f && not (is_unclaimed f))
      stats.Merlin.uncompilable_files
  in
  (if broken <> [] then
     let n = List.length broken in
     Log.warn (fun m ->
         m
           "@[<v>%d file%s refused by the typechecker, so nothing describes %s \
            and the rules that read a typedtree were skipped. Fix the error%s \
            the source carries, or build the module%s it names that nothing \
            has compiled yet.%a@]"
           n
           (if n = 1 then " was" else "s were")
           (if n = 1 then "it" else "them")
           (if n = 1 then "" else "s")
           (if n = 1 then "" else "s")
           pp_sample broken));
  broken

(* The files the run typechecked from source because no artefact described
   them, asked of [analyzed] alone. They were read, so nothing warns about
   them; a repair build covers them, because a build that rebuilds what they
   depend on leaves their own artefacts compiled against the interfaces it
   replaced. *)
let recovered ~analyzed ~unclaimed stats =
  let in_scope = path_mem analyzed in
  let is_unclaimed = path_mem unclaimed in
  List.filter
    (fun f -> in_scope f && not (is_unclaimed f))
    stats.Merlin.recovered_files

(* A source file no dune stanza claims is never analysed, so left silent the run
   reports the verdict of the files it reached as the verdict of the directory
   it was pointed at. Naming them is what makes "Analyzing N files" add up
   against the tree. *)
let warn_unclaimed unclaimed =
  (if unclaimed <> [] then
     let n = List.length unclaimed in
     let it = if n = 1 then "it" else "them" in
     let belongs =
       if n = 1 then "it no longer belongs" else "they no longer belong"
     in
     Log.warn (fun m ->
         m
           "@[<v>%d file%s claimed by no dune stanza, so nothing compiles %s \
            and no rule examined %s. Three ways that happens: no stanza names \
            %s (a [(modules ...)] spec may be excluding %s); %s in the tree; \
            or a stanza does name %s and merlint's project index could not \
            read that stanza, which is a defect in merlint and not one of \
            yours. Check which with [dune exec -- project-index stanzas -p \
            <dir>] and [dune exec -- project-index libraries -p <dir>], where \
            <dir> is the package directory a named file sits under: a stanza \
            that is in the dune file and in neither listing is the third.%a@]"
           n
           (if n = 1 then " is" else "s are")
           it it it it belongs it pp_sample unclaimed));
  unclaimed

(* A rule's body raised, a defect in merlint rather than in the tree: what it
   returns is the empty list a rule that found nothing returns, so the run must
   collect and name the crashes here, at the end, rather than log them where
   they are caught. *)
let failure_line failure =
  let what =
    match failure.rule with Some code -> code | None -> "whole-file analysis"
  in
  let where =
    match failure.file with Some file -> " on " ^ file | None -> ""
  in
  Fmt.str "%s%s: %s" what where failure.error

let warn_crashed crashed =
  if crashed <> [] then
    let n = List.length crashed in
    let they = if n = 1 then "it" else "they" in
    Log.warn (fun m ->
        m
          "@[<v>%d check%s raised, so %s never finished and this run's \
           findings are short by whatever %s would have reported. That is a \
           defect in merlint, not in the code it was reading; [OCAMLRUNPARAM=b \
           merlint -vv] logs the backtrace.%a@]"
          n
          (if n = 1 then "" else "s")
          they they pp_sample
          (List.map failure_line crashed))

(* A rule that could not evaluate is not warned about. The summary counts it
   and the exit status carries it, and --json names the rule and the question.
   A paragraph here would say a third time what those two already say. *)
let warn_failed failed =
  warn_crashed (List.filter (fun f -> f.kind = Crashed) failed);
  failed

let log_fs_stats () =
  let s = Fs.stats () in
  if
    s.readdirs + s.is_directory_checks + s.file_exists_checks + s.file_opens > 0
  then
    Log.info (fun m ->
        m "FS stats: readdirs=%d is_directory=%d file_exists=%d file_opens=%d"
          s.readdirs s.is_directory_checks s.file_exists_checks s.file_opens)

let log_backend_stats ~index ~analyzed ~unclaimed ~project_ctx backend =
  let s = Merlin.stats backend in
  Log.info (fun m ->
      m
        "Merlin stats: cmt_hits=%d cmt_misses=%d cmt_reads=%d typechecks=%d \
         source_parses=%d cmt_kept=%d trees_held=%d"
        s.cmt_hits s.cmt_misses s.cmt_reads s.typechecks s.source_parses
        s.cmt_kept
        (Context.trees_held project_ctx));
  (* Typechecking a file costs about ten times an artefact read, so a run that
     did many of them was working from a tree nobody had built. Worth saying,
     but not a warning: the files were examined. *)
  (match s.recovered_files with
  | [] -> ()
  | recovered ->
      Log.info (fun m ->
          m "Typechecked %d file%s whose build artefact did not describe %s"
            (List.length recovered)
            (if List.length recovered = 1 then "" else "s")
            (if List.length recovered = 1 then "it" else "them")));
  (* A unit whose facts a rule asked for and the reader could not give is a
     file those rules skipped, as one the typer could not read is. *)
  let unread reasons =
    List.filter_map
      (fun view ->
        match File_view.unusable_facts view with
        | Some reason when List.mem reason reasons ->
            Some (File_view.filename view)
        | Some _ | None -> None)
      (project_ctx.Context.file_views ())
  in
  let s =
    {
      s with
      unresolved_files =
        List.sort_uniq String.compare
          (unread [ Absent; Stale ] @ s.unresolved_files);
      uncompilable_files =
        List.sort_uniq String.compare (unread [ Partial ] @ s.uncompilable_files);
    }
  in
  ( warn_unresolved ~index ~analyzed ~unclaimed s,
    warn_uncompilable ~analyzed ~unclaimed s,
    recovered ~analyzed ~unclaimed s )

(* The whole-repo index builders are meant to run a handful of times per
   analysis (roughly once per project rule). A count orders of magnitude higher
   means one is being recomputed inside a per-file or per-stanza loop. *)
let log_index_stats index =
  match Project_index.scan_stats index with
  | [] -> ()
  | stats ->
      Log.info (fun m ->
          m "Project-index scans: %a"
            Fmt.(list ~sep:(any ", ") (pair ~sep:(any "=") string int))
            stats)

let timed_by profiling time f =
  match profiling with None -> f () | Some prof -> time prof f

let run_file_rule ?profiling ctx rule =
  let code = Rule.code rule in
  let filename = Context.filename ctx in
  Log.debug (fun m -> m "Running rule %s on %s" code filename);
  timed_by profiling (Profiling.file_rule ~rule:code ~file:filename)
  @@ fun () ->
  try
    Ok
      (Probe_events.file_rule ~rule:code ~file:filename (fun () ->
           Context.as_rule code (fun () -> Rule.Run.file rule ctx)))
  with
  | Eio.Cancel.Cancelled _ as exn -> raise exn
  | exn -> Error (failure_of_exn ~rule:code ~file:filename exn)

let run_project_job ?profiling job =
  let code = Rule.Run.project_job_code job in
  Log.debug (fun m -> m "Running project rule job %s" code);
  timed_by profiling (Profiling.project_rule ~rule:code) @@ fun () ->
  try
    Ok
      (Probe_events.project_rule ~rule:code (fun () ->
           Context.as_rule code (fun () -> Rule.Run.project_job job)))
  with
  | Eio.Cancel.Cancelled _ as exn -> raise exn
  | exn -> Error (failure_of_exn ~rule:code exn)

let merlin_op ?profiling filename f =
  timed_by profiling (Profiling.load ~file:filename) f

let source ~load_file ~index source_filename =
  let content = lazy (load_file source_filename) in
  let materialized_files =
    Project_index.materialized_source_files index (Fpath.v source_filename)
    |> List.map Fpath.to_string
  in
  ( content,
    Merlin.Source.v ~file:source_filename ~content |> fun source ->
    Merlin.Source.with_materialized_files source materialized_files )

(* Whether dune compiles [file] in none of the build contexts under
   [project_root]: a file only a stanza dune proves disabled here claims, or a
   [(select ...)] branch whose target every build context holding one holds as a
   copy of another branch. No typedtree of such a file exists here, and typing
   it from source fails on what it selects on, which says nothing about the
   code; a run in the context that builds it reads it. A select target no build
   has made yet establishes nothing, so that branch is read as any file is. *)
let unbuilt ~project_root index =
  let disabled =
    let files ~enabled =
      let stanzas =
        List.filter
          (fun (s : Project_index.source_stanza) -> s.enabled = enabled)
          (Project_index.unattributed_stanzas index
          @ List.concat_map
              (fun pkg ->
                Project_index.Package.executable_stanzas pkg
                @ Project_index.Package.test_stanzas pkg)
              (Project_index.source_package_list ~include_vendored:true index))
      in
      List.concat_map (fun (s : Project_index.source_stanza) -> s.files) stanzas
      @ (Project_index.source_package_list ~include_vendored:true index
        |> List.concat_map Project_index.package_libraries
        |> List.filter (fun l -> Project_index.Library.enabled l = enabled)
        |> List.concat_map Project_index.Library.files)
    in
    (* A file an enabled stanza also claims is built here, by that one. *)
    let built = path_mem (files ~enabled:true) in
    let off = path_mem (files ~enabled:false) in
    fun file -> off file && not (built file)
  in
  fun file ->
    disabled (Fpath.to_string file)
    ||
    match Project_index.materialized_source_files index file with
    | [] -> false
    | targets ->
        let source = Fpath.to_string file in
        List.for_all
          (fun target ->
            Merlin.Project.holds_other ~source ~root_dir:project_root
              (Fpath.to_string target))
          targets

(* The paths, spelled as source-tree paths, at which Dune compiles [file] under
   another name: where it materialises it behind a line directive, and the
   target a rule copies it to under the module name it compiles as, such as
   [payload.ml] for a [payload.version.ml] a [(copy ...)] action copies. *)
let compiled_copies index file =
  let name = Project_index.module_name_of_file index file in
  let target = Fpath.(parent file / (name ^ get_ext file)) in
  let imported =
    if Fpath.equal (Fpath.normalize target) (Fpath.normalize file) then []
    else [ target ]
  in
  List.sort_uniq Fpath.compare
    (imported @ Project_index.materialized_source_files index file)

let file_view ?profiling ?service ?reader ~load_file ~index ~backend ~unbuilt
    filename =
  let source_filename = Project_index.Path.to_string filename in
  let content, source = source ~load_file ~index source_filename in
  let typedtree () =
    (* Only OCaml units have a typedtree. A grammar/lexer source (.mly/.mll) or
       any other non-.ml/.mli file has no .cmt of its own -- the generated .ml
       does -- so don't probe for one (which would be a spurious cmt miss). *)
    if
      (not (File_kind.is_ml_or_mli source_filename))
      || unbuilt (Project_index.Path.fpath filename)
    then Ok None
    else
      merlin_op ?profiling source_filename (fun () ->
          Merlin.typedtree backend ~source)
  in
  let facts =
    Option.map
      (fun reader () ->
        let file = Project_index.Path.fpath filename in
        Reader.facts reader
          ~materialized:(compiled_copies index file)
          ~contents:(Lazy.force content) file)
      reader
  in
  let signature = Option.map Reader.signature reader in
  File_view.v ?profiling ?service ~filename:source_filename ~content ~typedtree
    ?facts ?signature ()

(* The rules that take the view or contents of one of [watched], and the
   [on_read] that tells them, safe to call from any domain. *)
let readers watched =
  let watched = List.map Project_index.Path.to_string watched in
  let lock = Mutex.create () in
  let codes = Hashtbl.create 8 in
  let on_read ~rule file =
    if List.mem (Project_index.Path.to_string file) watched then
      Mutex.protect lock (fun () -> Hashtbl.replace codes rule ())
  in
  let reading () =
    Mutex.protect lock (fun () ->
        Hashtbl.fold (fun c () acc -> c :: acc) codes [])
    |> List.sort String.compare
  in
  (on_read, reading)

let setup_analysis ~filter ~analyze_set ?(watch = []) ?(named = [])
    ?(tracked = []) ~index ~whole_project_index ~index_is_partial ~file_view
    ~file_content ~imports ~object_imports project_root =
  (* [Project_index.Path.v] resolves a relative root (e.g. ".") against the cwd: the
     analyze_set paths derive from it via [Project_index.Path.under], and
     [Context.project] requires those to be absolute so the file-view cache
     keys canonicalize. *)
  let project_root_path = Project_index.Path.v project_root in
  let project_root = Project_index.Path.to_string project_root_path in
  let config = Config.load project_root in
  let analyze_set =
    List.map
      (fun file ->
        Project_index.Path.under ~root:project_root_path (Fpath.to_string file))
      analyze_set
  in
  let under file =
    Project_index.Path.under ~root:project_root_path (Fpath.to_string file)
  in
  let named = List.map under named and tracked = List.map under tracked in
  let on_read, reading =
    readers
      (List.map
         (fun file ->
           Project_index.Path.under ~root:project_root_path
             (Fpath.to_string file))
         watch)
  in
  let project_ctx =
    Context.project ~config ~project_root:project_root_path ~analyze_set ~index
      ~whole_project_index ~index_is_partial ~file_view ~file_content ~imports
      ~object_imports ~on_read ~named ~tracked ()
  in
  let enabled_rules =
    Data.all_rules
    |> List.filter (fun rule ->
        Filter.is_enabled_by_code filter (Rule.code rule))
  in
  (config, project_ctx, enabled_rules, reading)

let config_lookup () =
  let cache = Hashtbl.create 32 in
  fun file ->
    let dir = if Sys.file_exists file then Filename.dirname file else file in
    match Hashtbl.find_opt cache dir with
    | Some c -> c
    | None ->
        let c = Config.for_file file in
        Hashtbl.add cache dir c;
        c

(* Decide a finding's fate against the file's exclusions: [skip] drops it, and
   [count] (only when skipped) marks it a suppressed finding for the stats. A
   wholesale ["*"] (vendored-tree) exclusion is a "do not lint" directive, so it
   skips but does not count. *)
let exclusion_decision exclusions ~code ~file =
  let skip = Rule_config.should_exclude exclusions ~rule:code ~file in
  let count = skip && not (Rule_config.is_wildcard_excluded exclusions ~file) in
  (skip, count)

(* Per-rule excluded-accumulator pattern: each rule produces its own
   excluded list, and the caller flattens at the end. Avoids a shared ref
   when project rules run in parallel domains. *)
let split_excluded ~config_for ~code issues =
  let excluded = ref [] in
  let kept =
    List.filter
      (fun r ->
        match Rule.Run.location r with
        | None -> true
        | Some loc ->
            let file = loc.Merlin.Location.file in
            let cfg : Config.t = config_for file in
            let skip, count = exclusion_decision cfg.exclusions ~code ~file in
            if count then excluded := { rule = code; file } :: !excluded;
            not skip)
      issues
  in
  (kept, List.rev !excluded)

(* Vendored paths are the directories any dune file of the tree names in
   [(vendored_dirs ...)]. The library-owner check keeps the package-level query
   useful for files resolved through the index. *)
let file_is_vendored index file =
  Project_index.is_vendored_path index file
  ||
  match Project_index.libraries_of_file index file with
  | [] -> false
  | libs -> List.for_all Project_index.Library.is_vendored libs

(* A project rule reads the whole index, vendored subtrees included, so its
   findings are bounded where they land: one located in a vendored directory is
   dropped, as a file rule never sees that file. Locations are relative to the
   working directory, as {!Loc.current_dir_relative} writes them. *)
let finding_is_vendored index r =
  match Rule.Run.location r with
  | None -> false
  | Some loc ->
      file_is_vendored index
        (Project_index.Path.fpath
           (Project_index.Path.v loc.Merlin.Location.file))

let run_one_project_job ?profiling ~project_ctx ~config_for ~keep job =
  let code = Rule.Run.project_job_code job in
  match Context.job project_ctx (fun () -> run_project_job ?profiling job) with
  | Error failure -> { no_outcome with failed = [ failure ] }
  | Ok issues ->
      let issues = List.filter keep issues in
      let found, dropped = split_excluded ~config_for ~code issues in
      { found; dropped; applied = [ code ]; failed = [] }

let pass_iterator passes =
  let on_attribute = List.filter_map Rule.Run.pass_attribute passes in
  let on_expr = List.filter_map Rule.Run.pass_expr passes in
  let on_value_binding = List.filter_map Rule.Run.pass_value_binding passes in
  let dispatch fs x = List.iter (fun f -> f x) fs in
  {
    Fact_iter.default with
    attribute =
      (fun w attr ->
        dispatch on_attribute attr;
        Fact_iter.default.attribute w attr);
    expr =
      (fun w expr ->
        dispatch on_expr expr;
        Fact_iter.default.expr w expr);
    value_binding =
      (fun w vb ->
        dispatch on_value_binding vb;
        Fact_iter.default.value_binding w vb);
  }

(* [passes] pairs each active pass with the code of the rule it belongs to. A
   pass runs over a unit's facts or not at all, so a file without them is a
   file none of these rules examined: they are reported as not applied rather
   than as having found nothing. *)
let run_passes passes ctx =
  match passes with
  | [] -> ([], [])
  | _ -> (
      match File_view.facts (Context.view ctx) with
      | None -> ([], [])
      | Some (facts : Fact.unit_facts) ->
          let actives = List.map snd passes in
          let on_structure_item =
            List.filter_map Rule.Run.pass_structure_item actives
          in
          let on_signature_item =
            List.filter_map Rule.Run.pass_signature_item actives
          in
          let dispatch fs x = List.iter (fun f -> f x) fs in
          (match facts.tree with
          | Implementation items -> List.iter (dispatch on_structure_item) items
          | Interface items -> List.iter (dispatch on_signature_item) items);
          Fact_iter.tree (pass_iterator actives) facts.tree;
          (List.concat_map Rule.Run.pass_finish actives, List.map fst passes))

let run_project_rules ?pool ?profiling ~include_vendored enabled_rules
    project_ctx =
  let config_for = config_lookup () in
  let keep =
    if include_vendored then Fun.const true
    else
      let index = Context.index project_ctx in
      fun r -> not (finding_is_vendored index r)
  in
  let rules = List.filter Rule.is_project_scoped enabled_rules in
  let jobs =
    List.concat_map (fun rule -> Rule.Run.project_jobs rule project_ctx) rules
  in
  let run = run_one_project_job ?profiling ~project_ctx ~config_for ~keep in
  Probe_events.project_rules ~rules:(List.length rules) ~jobs:(List.length jobs)
  @@ fun () ->
  let results =
    match pool with
    | None -> List.map run jobs
    | Some pool -> Fs.parallel_map pool jobs run
  in
  {
    found = List.concat_map (fun o -> o.found) results;
    dropped = List.concat_map (fun o -> o.dropped) results;
    applied = List.concat_map (fun o -> o.applied) results;
    failed = List.concat_map (fun o -> o.failed) results;
  }

(* Every file-scoped rule this run enables, over one file: the shared typedtree
   pass first, then the rules that read the file on their own. The codes come
   back beside the findings, because a rule that ran and found nothing and a
   rule that never ran are the same empty list. *)
let run_file_scoped_rules ?profiling ~file_rules ~pass_rules file_ctx =
  let active_passes =
    List.filter_map
      (fun rule ->
        Option.map
          (fun pass -> (Rule.code rule, pass))
          (Rule.Run.pass rule file_ctx))
      pass_rules
  in
  let shared_results, passes_applied = run_passes active_passes file_ctx in
  let direct =
    List.map
      (fun rule -> (Rule.code rule, run_file_rule ?profiling file_ctx rule))
      file_rules
  in
  let found_of (_, res) = match res with Ok found -> found | Error _ -> [] in
  let applied_of (code, res) =
    match res with Ok _ -> Some code | Error _ -> None
  in
  let failed_of (_, res) =
    match res with Ok _ -> None | Error failure -> Some failure
  in
  ( shared_results @ List.concat_map found_of direct,
    passes_applied @ List.filter_map applied_of direct,
    List.filter_map failed_of direct )

let analyze_single_file ?profiling ~project_ctx ~config_for ~project_root:_
    ~file_rules ~pass_rules filepath =
  let filename = Context.resolve project_ctx filepath in
  let filename_s = Project_index.Path.to_string filename in
  let config = config_for filename_s in
  let excluded_acc = ref [] in
  let outcome =
    Probe_events.file_analysis ~file:filename_s
      ~file_rules:(List.length file_rules) ~pass_rules:(List.length pass_rules)
    @@ fun () ->
    try
      ignore profiling;
      List.iter
        (fun rule ->
          Context.note_read project_ctx ~rule:(Rule.code rule) filename)
        (file_rules @ pass_rules);
      Context.job project_ctx ~file:filename @@ fun () ->
      let view = Context.file_view project_ctx filename in
      let file_ctx =
        Context.file_with_view ~filename ~config
          ~project_root:(Context.project_root project_ctx)
          ~view
          ~analyze_set:(Context.analyze_set project_ctx)
          ~selected_file:project_ctx.Context.in_analyze_set
          ~project_index:(Some (Context.index project_ctx))
          ~load_content:(fun () -> Context.file_content project_ctx filename)
      in
      let all_results, applied, failed =
        run_file_scoped_rules ?profiling ~file_rules ~pass_rules file_ctx
      in
      let found =
        List.filter
          (fun r ->
            let code = Rule.Run.code r in
            let skip, count =
              exclusion_decision config.exclusions ~code ~file:filename_s
            in
            if count then
              excluded_acc :=
                { rule = code; file = filename_s } :: !excluded_acc;
            not skip)
          all_results
      in
      { found; dropped = []; applied; failed }
    with
    | Eio.Cancel.Cancelled _ as exn -> raise exn
    | exn ->
        { no_outcome with failed = [ failure_of_exn ~file:filename_s exn ] }
  in
  Log.info (fun m -> m "Analyzed %s" filename_s);
  { outcome with dropped = List.rev !excluded_acc }

(** Walk [files] in parallel across [domain_mgr]'s executor pool; the pool
    decides how to spread them. Cmt loading is pure [Marshal.from_channel] and
    safe to call concurrently from any domain. *)
let analyze_files ?pool ~project_ctx ~project_root ~file_rules ~pass_rules
    ?profiling files =
  match (file_rules, pass_rules) with
  | [], [] -> []
  | _ -> (
      let config_for = config_lookup () in
      let analyse filepath =
        analyze_single_file ?profiling ~project_ctx ~config_for ~project_root
          ~file_rules ~pass_rules filepath
      in
      match pool with
      | None -> List.map analyse files
      | Some pool -> Fs.parallel_map pool files analyse)

let drop_vendored_files index files =
  List.filter (fun f -> not (file_is_vendored index f)) files

(* The text of [file] as the checkout holds it, which is what its typed tree
   was compiled from; [None] for a file the checkout does not hold. *)
let source_text file = try Some (Fs.read_file file) with Sys_error _ -> None

let analysis_files ~project_root ?analyze_set ?analyze_roots
    ?(include_vendored = false) index =
  let raw =
    match (analyze_set, analyze_roots) with
    | Some files, None -> files
    | None, roots -> Project_index.source_files ~include_vendored ?roots index
    | Some files, Some roots ->
        Project_index.source_files ~include_vendored ~roots index
        |> List.rev_append files
        |> List.sort_uniq Fpath.compare
  in
  let catalogued =
    match (analyze_set, analyze_roots) with
    | Some _, None -> []
    | (None | Some _), roots ->
        let owners =
          List.rev_append
            (Project_index.generated_source_files ~include_vendored index)
            (Project_index.source_files ~include_vendored index)
          |> List.sort_uniq Fpath.compare
        in
        owners
        |> List.filter (fun owner ->
            match roots with
            | None -> true
            | Some roots ->
                let dir = Fpath.parent owner in
                List.exists
                  (fun root ->
                    Fpath.is_prefix root dir || Fpath.is_prefix dir root)
                  roots)
        |> Catalogue.owners ~read:source_text
        |> List.concat_map (fun owner ->
            Merlin.Cmt.catalogue_sources ~root_dir:project_root
              (Fpath.to_string owner))
        |> List.map Fpath.v
        |> List.filter (fun file ->
            match roots with
            | None -> true
            | Some roots ->
                List.exists (fun root -> Fpath.is_prefix root file) roots)
  in
  let raw = List.rev_append catalogued raw |> List.sort_uniq Fpath.compare in
  if include_vendored then raw else drop_vendored_files index raw

(* A file is dropped from the analysis, from every step of it, when a CLI
   [--exclude PATTERN] glob matches it or a [merlint.toml] exclusion of every
   rule (["*"]) does: both say "do not lint this file". The CLI globs use the
   same matcher as [merlint.toml] and are matched against both the file's path
   relative to [project_root] (so [vendor/**] works regardless of cwd) and the
   raw path; a [merlint.toml] pattern is matched as its findings are. *)
let drop_excluded_files ~project_root ~exclude files =
  let root = Fpath.v project_root in
  let cli =
    match exclude with
    | [] -> Fun.const false
    | patterns ->
        let matches = Rule_config.matcher patterns in
        fun file ->
          let raw = Fpath.to_string file in
          let rel =
            match Fpath.relativize ~root file with
            | Some r -> Fpath.to_string r
            | None -> raw
          in
          matches rel || matches raw
  in
  let config_for = config_lookup () in
  let configured file =
    let file =
      Project_index.Path.(under ~root:(v project_root) (Fpath.to_string file))
      |> Project_index.Path.to_string
    in
    Rule_config.is_wildcard_excluded (config_for file).Config.exclusions ~file
  in
  List.filter (fun f -> not (cli f || configured f)) files

(* The source files the run was pointed at that no dune stanza claims. They
   arrive two ways, both the caller's own question: a directory argument brings
   the sources under it that nothing compiles, and a file named in [analyze_set]
   brings itself. Membership is asked including vendored sources, because a
   vendored file is claimed by a stanza whether or not this run analyses it. The
   exclusion globs apply, so a path the user asked to skip is not then reported
   as skipped. *)
let unclaimed_files ~project_root ~exclude ~include_vendored ~analyze_set
    ~analyze_roots index =
  let named =
    match analyze_set with
    | None -> []
    | Some files ->
        List.filter
          (fun file ->
            not
              (Project_index.mem_source_file ~include_vendored:true index file
              || Option.is_some
                   (Merlin.Cmt.catalogue_config_file ~root_dir:project_root
                      (Fpath.to_string file))))
          files
  in
  let walked =
    match (analyze_set, analyze_roots) with
    | Some _, None -> []
    | (None | Some _), roots ->
        Project_index.unclaimed_source_files ~include_vendored ?roots index
  in
  List.rev_append named walked
  |> List.sort_uniq Fpath.compare
  |> List.filter (fun file ->
      Option.is_none
        (Merlin.Cmt.catalogue_config_file ~root_dir:project_root
           (Fpath.to_string file)))
  |> drop_excluded_files ~project_root ~exclude
  |> List.map Fpath.to_string

let run_enabled_rules ?pool ?profiling ~include_vendored ~project_ctx
    ~project_root ~enabled_rules analyze_set =
  let file_rules = List.filter Rule.is_direct_file_scoped enabled_rules in
  let pass_rules = List.filter Rule.uses_pass enabled_rules in
  Eio.Switch.run @@ fun sw ->
  let project_promise, project_resolver = Eio.Promise.create () in
  let file_promise, file_resolver = Eio.Promise.create () in
  Eio.Fiber.fork ~sw (fun () ->
      run_project_rules ?pool ?profiling ~include_vendored enabled_rules
        project_ctx
      |> Eio.Promise.resolve project_resolver);
  Eio.Fiber.fork ~sw (fun () ->
      analyze_files ?pool ~project_ctx ~project_root ~file_rules ~pass_rules
        ?profiling analyze_set
      |> Eio.Promise.resolve file_resolver);
  let results =
    (Eio.Promise.await project_promise, Eio.Promise.await file_promise)
  in
  Context.release_all project_ctx;
  results

let build_result ?(bail = false) ?(unresolved_files = [])
    ?(uncompilable_files = []) ?(recovered_files = []) ?(unclaimed_files = [])
    ?(unbuilt_files = []) ?(unevaluated = []) ?(reading = []) project
    file_outcomes files_analyzed =
  let outcomes = project :: file_outcomes in
  let issues =
    List.sort Rule.Run.compare (List.concat_map (fun o -> o.found) outcomes)
  in
  let issues =
    if bail then match issues with [] -> [] | issue :: _ -> [ issue ]
    else issues
  in
  let applied =
    List.concat_map (fun o -> o.applied) outcomes
    |> List.sort_uniq String.compare
  in
  {
    issues;
    excluded = List.concat_map (fun o -> o.dropped) outcomes;
    files_analyzed;
    rules_applied = List.length applied;
    unresolved_files;
    uncompilable_files;
    recovered_files;
    unclaimed_files;
    unbuilt_files;
    failed =
      warn_failed
        (List.concat_map (fun o -> o.failed) outcomes
        @ List.map unevaluated_of unevaluated);
    reading;
  }

let build_project_reads build enabled_rules project_ctx =
  match build with
  | None -> ()
  | Some build ->
      enabled_rules
      |> List.filter Rule.is_project_scoped
      |> List.concat_map (fun rule -> Rule.reads rule project_ctx)
      |> build

let fail_analysis_error fmt =
  Fmt.kstr (fun s -> raise (File_view.Analysis_error s)) fmt

(* A file's contents as [load_file] reads them, the caller's overlay
   included; a file it cannot read is an analysis error, as a rule expects. *)
let file_content ~load_file file =
  let f = Project_index.Path.to_string file in
  try load_file f
  with (Eio.Io _ | Sys_error _) as e ->
    fail_analysis_error "Failed to read file %s: %a" f Fmt.exn e

(* Dune data directories hold fixtures rather than compilation units. An
   indexed import or compiled catalogue still owns its authored source. *)
let outside_data_directories ~load_file ~project_root index requested_set =
  let data =
    Option.value ~default:[] requested_set
    |> List.filter (Project_index.in_data_directory index)
  in
  let claims =
    lazy
      (Project_index.source_files ~include_vendored:true index
      |> List.filter (fun owner ->
          List.exists (Fpath.is_prefix (Fpath.parent owner)) data)
      |> List.fold_left
           (fun (files, unread) owner ->
             let locations =
               try
                 Merlin.Project.location_files ~file:owner
                   (load_file (Fpath.to_string owner))
               with (Sys_error _ | Eio.Io _) as exn ->
                 Fmt.error_msg "%a" Fmt.exn exn
             in
             match locations with
             | Ok paths ->
                 (List.fold_left (Fun.flip Fpath.Set.add) files paths, unread)
             | Error _ -> (files, Fpath.parent owner :: unread))
           (Fpath.Set.empty, []))
  in
  let source file =
    (not (Project_index.in_data_directory index file))
    || Option.is_some
         (Merlin.Project.catalogue_cmt ~root_dir:project_root
            (Fpath.to_string file))
    ||
    let files, unread = Lazy.force claims in
    Fpath.Set.mem file files
    || List.exists (fun dir -> Fpath.is_prefix dir file) unread
  in
  Option.map (List.filter source) requested_set

(* The rules over [analyze_set], once [build] has made what they read: the
   set is fixed and nothing has read a typed tree yet, so what the caller
   builds here is what the rules will read, the set's own files and what each
   enabled project rule says it reads beyond them. *)
let run_rules ?pool ?profiling ?build ~include_vendored ~project_ctx
    ~project_root ~enabled_rules analyze_set =
  build_project_reads build enabled_rules project_ctx;
  Fs.reset_stats ();
  Probe_events.analysis ~project_root ~files:(List.length analyze_set)
    ~rules:(List.length enabled_rules)
  @@ fun () ->
  run_enabled_rules ?pool ?profiling ~include_vendored ~project_ctx
    ~project_root ~enabled_rules analyze_set

(* [k pool service], with the pool a run over [files] files spreads its rules
   on and the domain its source parses run on. Each domain of a pool takes part
   in every stop-the-world minor collection while it lives, so the pool is as
   wide as the files, at most {!Fs.default_domain_count}, and absent when there
   is one file or no [domain_mgr]: then the rules and the parses run on the
   calling domain. *)
let with_pool ?domain_mgr ~files k =
  match domain_mgr with
  | Some dm when files > 1 ->
      let domain_count = min files (Fs.default_domain_count ()) in
      Fs.with_pool dm ~domain_count (fun pool ->
          Eio.Switch.run @@ fun sw ->
          (* The pool's domains run the rules; the source parses they force
             run on one more domain, so a parse waiting for the compiler-libs
             lock suspends its fiber rather than stopping a rule domain. *)
          k (Some pool) (Some (Merlin.Cl_lock.Service.v ~sw dm)))
  | Some _ | None -> k None None

(* The imports the rules ask of [backend], of a unit and of an object
   directory, by the paths the index names. *)
let imports backend file =
  Merlin.imports backend (Project_index.Path.to_string file)

let object_imports backend ~sources dir =
  Merlin.object_imports backend
    ~sources:(List.map Project_index.Path.to_string sources)
    (Project_index.Path.to_string dir)

(* One whole analysis pass over [backend]. The index and the file set are
   derived on the calling domain; the rules then run on a pool as wide as that
   set ({!with_pool}). It returns the finished result, so the caller is left
   holding the backend's lifetime and nothing else. [requested_set] is the
   caller's [?analyze_set] as given, which the derived file set below shadows
   and the unclaimed accounting still needs. *)
let analyse ?domain_mgr ?profiling ?bail ?build ?watch ?named ?tracked ?reader
    ~load_file ~filter ~requested_set ~analyze_roots ~index ~whole_index
    ~index_is_partial ~exclude ~include_vendored ~backend project_root =
  let idx = lazy (index ()) in
  let idx_value = Lazy.force idx in
  let requested_set =
    outside_data_directories ~load_file ~project_root idx_value requested_set
  in
  let whole_idx =
    match whole_index with None -> idx | Some f -> lazy (f ())
  in
  let analyze_set =
    analysis_files ~project_root ?analyze_set:requested_set ?analyze_roots
      ~include_vendored idx_value
    |> drop_excluded_files ~project_root ~exclude
  in
  let unbuilt = unbuilt ~project_root idx_value in
  with_pool ?domain_mgr ~files:(List.length analyze_set) @@ fun pool service ->
  let _config, project_ctx, enabled_rules, reading =
    setup_analysis ~filter ~analyze_set ?watch
      ?named:(Option.map (drop_excluded_files ~project_root ~exclude) named)
      ?tracked ~index:idx ~whole_project_index:whole_idx ~index_is_partial
      ~file_content:(file_content ~load_file)
      ~file_view:
        (file_view ?profiling ?service ?reader ~load_file ~index:idx_value
           ~backend ~unbuilt)
      ~imports:(imports backend) ~object_imports:(object_imports backend)
      project_root
  in
  let files_analyzed = List.length analyze_set in
  let project_results, file_results =
    run_rules ?pool ?profiling ?build ~include_vendored ~project_ctx
      ~project_root ~enabled_rules analyze_set
  in
  log_index_stats idx_value;
  (* Unclaimed first: a file no stanza compiles is that set's to report, and
     subtracting it here is what keeps one file from counting as two unchecked
     ones and from sending the caller to a build that cannot help it. *)
  let unclaimed_files =
    warn_unclaimed
      (unclaimed_files ~project_root ~exclude ~include_vendored
         ~analyze_set:requested_set ~analyze_roots idx_value)
  in
  let unresolved_files, uncompilable_files, recovered_files =
    log_backend_stats ~index:idx_value ~analyzed:analyze_set
      ~unclaimed:(List.map Fpath.v unclaimed_files)
      ~project_ctx backend
  in
  build_result ?bail ~unresolved_files ~uncompilable_files ~recovered_files
    ~unclaimed_files
    ~unbuilt_files:(List.filter unbuilt analyze_set |> List.map Fpath.to_string)
    ~unevaluated:(Context.unevaluated_questions project_ctx)
    ~reading:(reading ()) project_results file_results files_analyzed

let reads_any ?fs ~load_file ~index ~unread ~recovered project_root =
  let backend = Merlin.v ?fs ~root_dir:project_root () in
  Fun.protect ~finally:(fun () -> Merlin.close backend) @@ fun () ->
  let typedtree file =
    Merlin.typedtree backend ~source:(snd (source ~load_file ~index file))
  in
  List.exists
    (fun file ->
      match typedtree file with
      | Ok (Some _) -> true
      | Ok None | Error _ -> false)
    unread
  || List.exists
       (fun file ->
         match typedtree file with
         | Ok (Some (_, Merlin.Recorded)) -> true
         | Ok (Some (_, Merlin.Unavailable)) | Ok None | Error _ -> false)
       recovered

(* Each view holds its own typedtree until the file's rules are done, and the
   backend keeps every unit's imports, so the backend need keep no artefact
   whole: a tree a project rule asks for after its file's rules is read
   again. *)
let cmt_cache = 0

let run ?domain_mgr ?fs ~load_file ~filter ?analyze_set ?analyze_roots ~index
    ?whole_index ?(index_is_partial = false) ?profiling ?bail ?build ?watch
    ?named ?tracked ?(exclude = []) ?(include_vendored = false) ?reader
    project_root =
  Log.info (fun m -> m "Starting analysis of %s" project_root);
  let backend = Merlin.v ?fs ~cmt_cache ~root_dir:project_root () in
  Fun.protect
    ~finally:(fun () ->
      log_fs_stats ();
      Merlin.close backend)
    (fun () ->
      analyse ?domain_mgr ?profiling ?bail ?build ?watch ?named ?tracked ?reader
        ~load_file ~filter ~requested_set:analyze_set ~analyze_roots ~index
        ~whole_index ~index_is_partial ~exclude ~include_vendored ~backend
        project_root)
