(** Linting engine. *)

type exclusion_stats = { rule : string; file : string }
(** A single suppressed issue. *)

(** Why a unit of work did not finish. {!constructor-Crashed}: the rule's body
    raised, which is a defect in merlint. {!constructor-Unevaluated}: the rule
    ran to the end and could not decide, because the project index did not hold
    a fact it needed. The two are counted apart because the fixes differ. *)
type incomplete = Crashed | Unevaluated

type failure = {
  rule : string option;
  file : string option;
  kind : incomplete;
  error : string;
}
(** One unit of work a run started and did not finish. [rule] is the code of the
    rule whose body raised or could not decide, and [None] when what raised was
    the whole file's analysis, which is every rule of the run over that file.
    [file] is the source being read. [error] is the exception, or the name the
    rule could not resolve. *)

type result = {
  issues : Rule.Run.result list;
  excluded : exclusion_stats list;
  files_analyzed : int;
  rules_applied : int;
  unresolved_files : string list;
  uncompilable_files : string list;
  unclaimed_files : string list;
  unbuilt_files : string list;
  failed : failure list;
  reading : string list;
}
(** Analysis result.

    {!field-reading} is the code of each rule that took the view or contents of
    one of the run's [watch] files, sorted: a run reading those files with other
    contents can answer differently for these rules and no other.

    {!field-files_analyzed} is the size of the file set the engine iterated.
    {!field-rules_applied} is how many distinct rules actually ran, not how many
    the filter enabled: a rule with no file, unit or typedtree to run on did not
    apply.

    {!field-unresolved_files} and {!field-uncompilable_files} are the analysed
    files whose unit the reader could give no facts for: the first because no
    typed tree of the unit describes the source, absent or stale, the second
    because the typechecker refused it, which a source error does and so does a
    build tree whose dependency artefacts predate the source. A build makes the
    facts of either. {!field-unclaimed_files} are the files the run was pointed
    at that no dune stanza claims; reporting them is what makes the run's
    numbers add up. {!field-unbuilt_files} are the analysed files dune does not
    compile in this build context: a [(select ...)] branch it did not pick and a
    file of a stanza it proves disabled. Their source was read and no typedtree
    rule ran on them, which a run in the context that builds them does.
    {!field-failed} is the work the run began and did not finish: a rule whose
    body raised, a file whose whole analysis did, or a rule that could not
    decide. Each leaves the verdict short by whatever the rule would have said.
*)

val reads_any :
  Reader.t ->
  load_file:(string -> string) ->
  index:Project_index.t ->
  unread:string list ->
  bool
(** [reads_any reader ~load_file ~index ~unread] is [true] iff [reader] now
    gives the facts of one of [unread], read with [load_file]. A repair build
    after which it is [false] leaves a second pass every input the first one
    read. *)

val run :
  ?domain_mgr:[> Eio.Domain_manager.ty ] Eio.Resource.t ->
  ?fs:Eio.Fs.dir_ty Eio.Path.t ->
  load_file:(string -> string) ->
  filter:Filter.t ->
  ?analyze_set:Fpath.t list ->
  ?analyze_roots:Fpath.t list ->
  index:(unit -> Project_index.t) ->
  ?whole_index:(unit -> Project_index.t) ->
  ?index_is_partial:bool ->
  ?profiling:Profiling.t ->
  ?bail:bool ->
  ?build:(Fpath.t list -> unit) ->
  ?watch:Fpath.t list ->
  ?named:Fpath.t list ->
  ?tracked:Fpath.t list ->
  ?exclude:string list ->
  ?include_vendored:bool ->
  ?reader:Reader.t Lazy.t ->
  string ->
  result
(** [run ~load_file ~filter ?analyze_set ?analyze_roots ~index project_root]
    runs every rule that matches [filter] and returns the issues found. [bail]
    keeps only the first issue in report order. [reader] gives the facts of each
    file's unit ({!Reader.facts}) and the signatures of the units they name
    ({!Reader.signature}); without it no unit has facts. It is forced on the
    calling domain once [build] has run and the files to analyse are fixed,
    before any rule runs, so whatever starting it asks of the build sees no file
    the analysis does not.

    [exclude] drops any analyzed file matching one of its globs, relative to
    [project_root] or raw. [analyze_set] narrows file-scoped iteration to
    explicit files; [analyze_roots] adds every indexed source below those
    directories; with both omitted every source the index knows about is
    iterated.

    [whole_index] is the index over every package the tree declares, read by
    rules whose question is about the project and built at most once.

    [index_is_partial] says [index] scans part of the tree only, so a lookup
    that resolves to nothing may be a fact never gathered.

    [build] is called once, after the set of files to analyse is fixed and
    before any rule reads a typed tree, with every source outside that set an
    enabled project rule says it will read ({!Rule.reads}). A caller that builds
    the artefacts the rules read does it there, so the build covers those
    sources too and a source added while it runs was never part of the set.

    [watch] names the files whose readers {!field-reading} reports.

    [named] is {!Context.named}, less what [exclude] drops, and [tracked]
    {!Context.tracked}.

    [include_vendored] keeps files under Dune [(vendored_dirs ...)] subtrees.
    [domain_mgr] runs the rules on one [Eio.Executor_pool] with a domain per
    analysed file, at most {!Fs.default_domain_count}, created once [index] and
    the file set are derived on the calling domain; a run over one file spawns
    no domain. *)
