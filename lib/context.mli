(** Context for rule checking - holds all parameters and data needed by rules.
*)

exception Analysis_error of string
(** Raised when analysis fails (e.g., Merlint_backend error, file read error).
*)

type 'a memo
(** Opaque project memo. Values are forced only through Context accessors, so
    project rules cannot accidentally bypass the shared cache lock. *)

type unevaluated
(** What this run's rules could not decide. A rule that asked the project index
    for a fact it does not hold records the question here, under its own code,
    and the run counts it apart from the findings. The project rules run
    concurrently and share this value, so it carries its own lock. *)

type file = {
  filename : Project_index.Path.t;  (** The current file being analyzed. *)
  config : Config.t;  (** The merlint configuration. *)
  project_root : Project_index.Path.t;  (** The project root directory. *)
  analyze_set : Project_index.Path.t list;
      (** The source files selected for this run. *)
  selected_file : Project_index.Path.t -> bool;
      (** [selected_file file] is true when [file] is selected for this run. *)
  project_index : Project_index.t option;
      (** Shared project index, when available. *)
  view : File_view.t;
      (** Unified typedtree-backed file view. See {!File_view}. *)
  content : string Lazy.t;
      (** Raw file bytes for text-only rules. OCaml semantic rules should use
          {!view}. *)
}

type released
(** The type for the files whose own rules are done, and the views of them asked
    for since. *)

type project = {
  config : Config.t;  (** The merlint configuration. *)
  project_root : Project_index.Path.t;  (** The project root directory. *)
  analyze_set : Project_index.Path.t list;
      (** The user's request: the source files matched by the [merlint <args>]
          command. Project-scoped rules use this to limit their scan to what was
          actually asked about, rather than walking the whole project. *)
  in_analyze_set : Project_index.Path.t -> bool;
      (** Fast membership query for {!analyze_set}. *)
  executable_modules : string list memo;
      (** List of executable module names (memoized). *)
  lib_modules : string list memo;
      (** List of library module names (memoized). *)
  test_modules : string list memo;  (** List of test module names (memoized). *)
  index : Project_index.t memo;
      (** Monopam package/library index: opam pkg -> dune library -> modules,
          tags, depends, source directories. Walks the project source tree and
          the [_opam/lib/] install tree. Built on first access. *)
  whole_project_index : Project_index.t memo;
      (** Every package the source tree declares, whatever this run was asked
          about. See {!whole_project_index}. *)
  file_view_cache : Project_index.Path.t -> File_view.t;
      (** Project-wide memoized file views, shared by project-scoped and
          file-scoped rules. *)
  file_views : unit -> File_view.t list;
      (** Every view {!field-file_view_cache} has made so far. *)
  released : released;
  file_content_cache : Project_index.Path.t -> string;
      (** Project-wide memoized raw file bytes for text-format rules. *)
  imports_of :
    Project_index.Path.t -> (string list, Merlin.Cmt.Unusable.t) result;
      (** The compilation units a source's [.cmt] file records as imported. See
          {!imports}. *)
  object_imports_of :
    sources:Project_index.Path.t list ->
    Project_index.Path.t ->
    (string list, Merlin.Cmt.Unusable.t) result;
      (** The compilation units the units of a Dune object directory record as
          imported. See {!object_imports}. *)
  unevaluated : unevaluated;
      (** The questions this run's rules could not answer. Written through
          {!cannot_evaluate}, read through {!unevaluated_questions}. *)
  index_is_partial : bool;
      (** Whether {!field-index} was built over part of the tree only. See
          {!index_is_partial}. *)
  on_read : (rule:string -> Project_index.Path.t -> unit) option;
      (** Told each file a rule takes the view or contents of. See {!as_rule}.
      *)
  named : Project_index.Path.t list;
      (** The files the run judges by name and not by their OCaml. See {!named}.
      *)
  tracked : Project_index.Path.t list;
      (** Every regular file the repository's index records. See {!tracked}. *)
}

val file :
  analyze_set:Project_index.Path.t list ->
  selected_file:(Project_index.Path.t -> bool) ->
  project_index:Project_index.t option ->
  filename:Project_index.Path.t ->
  config:Config.t ->
  project_root:Project_index.Path.t ->
  load_content:(unit -> string) ->
  file
(** [file ~analyze_set ~selected_file ~project_index ~filename ~config
     ~project_root ~load_content] creates a file context. [load_content] is
    invoked on first access; rules that don't touch source data pay nothing. *)

val file_with_view :
  analyze_set:Project_index.Path.t list ->
  selected_file:(Project_index.Path.t -> bool) ->
  project_index:Project_index.t option ->
  filename:Project_index.Path.t ->
  config:Config.t ->
  project_root:Project_index.Path.t ->
  view:File_view.t ->
  load_content:(unit -> string) ->
  file
(** [file_with_view ~analyze_set ~selected_file ~project_index ~filename ~config
     ~project_root ~view ~load_content] creates a file context backed by an
    existing shared {!File_view.t}. *)

val project :
  ?file_view:(Project_index.Path.t -> File_view.t) ->
  ?file_content:(Project_index.Path.t -> string) ->
  ?imports:(Project_index.Path.t -> (string list, Merlin.Cmt.Unusable.t) result) ->
  ?object_imports:
    (sources:Project_index.Path.t list ->
    Project_index.Path.t ->
    (string list, Merlin.Cmt.Unusable.t) result) ->
  ?index_is_partial:bool ->
  ?whole_project_index:Project_index.t Lazy.t ->
  ?on_read:(rule:string -> Project_index.Path.t -> unit) ->
  ?named:Project_index.Path.t list ->
  ?tracked:Project_index.Path.t list ->
  config:Config.t ->
  project_root:Project_index.Path.t ->
  analyze_set:Project_index.Path.t list ->
  index:Project_index.t Lazy.t ->
  unit ->
  project
(** [project ~config ~project_root ~analyze_set ~index ()] creates a project
    context. [analyze_set] is the source set matched by the user's
    [merlint <args>] invocation; project-scoped rules restrict their work to it.
    [whole_project_index] defaults to [index]. [imports] reads a source's
    imports; it defaults to {!Merlin.Cmt.imports} under [project_root], one read
    of the [.cmt] file per call. [object_imports ~sources dir] reads the imports
    of an object directory's units; it defaults to {!Merlin.Cmt.object_imports}
    under [project_root]. [on_read ~rule filename] is told each file whose view
    or contents [rule] takes, {!as_rule} naming the rule. [named] is {!named}
    and [tracked] {!tracked}; each defaults to [[]]. *)

val index : project -> Project_index.t
(** [index p] forces and returns the monopam package/library index. *)

val whole_project_index : project -> Project_index.t
(** [whole_project_index p] forces and returns the index over every package the
    source tree declares, which a rule asking a question about the project must
    read: [index] is scoped to what this run was asked about, so a package the
    run never named is absent from it. It is the same value as {!index} when the
    caller narrowed nothing, and is built on first access. *)

val index_is_partial : project -> bool
(** [index_is_partial p] is [true] when this run built its project index over
    part of the source tree only, because the caller named directories or files.
    A lookup that resolves to nothing then says two different things: nothing
    provides this name, or nothing this scan read provides it. *)

val cannot_evaluate : project -> rule:string -> string -> unit
(** [cannot_evaluate p ~rule question] records that [rule] could not decide
    [question] on this run, because a fact it needed is not in the project
    index. [--json] shows the sentence verbatim; the text summary counts the
    rule.

    Call it where a resolution query answers "nothing" for a reason that is not
    an answer. Do not call it where "nothing" is the answer: a rule that looked
    and found the tree clean says so by returning no issues. *)

val unevaluated_questions : project -> (string * string) list
(** [unevaluated_questions p] is every question recorded by {!cannot_evaluate},
    as [(rule code, question)], deduplicated and sorted. One rule asking the
    same undecidable question of forty packages is one thing the run could not
    do, not forty. *)

val view : file -> File_view.t
(** [view file] returns the underlying {!File_view.t}. *)

val content : file -> string
(** [content file] returns the raw file bytes. *)

val values : file -> Function_metrics.value list
(** [values file] returns top-level value bindings with typedtree-derived
    control-flow metrics. *)

val filename : file -> string
(** [filename f] returns [f.filename] as a string for diagnostics and parsers
    that still require string paths. *)

val project_root_string : file -> string
(** [project_root_string f] returns [f.project_root] as a string. *)

val file_path : file -> Project_index.Path.t
(** [file_path f] returns the normalized current file path. *)

val project_relative_file : file -> string
(** [project_relative_file f] returns [f]'s file path relative to its project
    root when possible. Use this for project-local classification such as
    [test/] and [examples/] checks. *)

val resolve_file : file -> Fpath.t -> Project_index.Path.t
(** [resolve_file f file] resolves [file] against [f]'s project root and raises
    [Invalid_argument] if the normalized path escapes that root. *)

val analyze_set : project -> Project_index.Path.t list
(** [analyze_set p] is the user's analyze-set: the source files matched by the
    [merlint <args>] invocation. *)

val named : project -> Project_index.Path.t list
(** [named p] is every file [p]'s run judges by name rather than by its OCaml:
    each file the [merlint <args>] invocation names that is not an OCaml source,
    and each file {!tracked} holds under a directory it names, or under the root
    when it names none. *)

val tracked : project -> Project_index.Path.t list
(** [tracked p] is every regular file the index of the Git repository at [p]'s
    root records, or [[]] when the root holds no repository. *)

val project_root : project -> Project_index.Path.t
(** [project_root p] is the Dune project root used for the analysis. *)

val project_relative_path : project -> Project_index.Path.t -> string
(** [project_relative_path p file] returns [file] relative to [p]'s project root
    when possible. *)

val resolve : project -> Fpath.t -> Project_index.Path.t
(** [resolve p file] resolves [file] against [p]'s project root. Relative source
    paths accepted from the CLI or project index are normalized without
    consulting the process current directory. Raises [Invalid_argument] if the
    normalized path escapes the project root. *)

val executable_modules : project -> string list
(** [executable_modules project] returns executable module names. *)

val lib_modules : project -> string list
(** [lib_modules project] returns library module names. *)

val test_modules : project -> string list
(** [test_modules project] returns test module names. *)

val executable_stanzas : project -> Project_index.source_stanza list
(** [executable_stanzas project] returns the executable stanzas discovered by
    the shared project index. *)

val fuzz_dirs : project -> Project_index.Path.t list
(** [fuzz_dirs project] is every directory holding an executable whose name
    starts with [fuzz] and one of whose modules lies below a directory named
    [fuzz], sorted and without duplicates. *)

val test_stanzas : project -> Project_index.source_stanza list
(** [test_stanzas project] returns the test targets discovered by the shared
    project index. Original declaration identities and duplicate target entries
    are retained so ownership rules can diagnose invalid declarations. *)

val as_rule : string -> (unit -> 'a) -> 'a
(** [as_rule code f] runs [f] as the rule [code]: each {!file_view} and
    {!file_content} it takes is passed to the project's {!field-on_read} with
    [code]. *)

val note_read : project -> rule:string -> Project_index.Path.t -> unit
(** [note_read project ~rule filename] tells the project's {!field-on_read} that
    [rule] reads [filename], for a rule that reads its file without asking
    {!file_view}. *)

val file_view : project -> Project_index.Path.t -> File_view.t
(** [file_view project filename] returns the shared, lazy file view for
    [filename]. *)

val file_content : project -> Project_index.Path.t -> string
(** [file_content project filename] returns the shared raw file bytes for
    [filename]. *)

val imports :
  project -> Project_index.Path.t -> (string list, Merlin.Cmt.Unusable.t) result
(** [imports project filename] is the object names [filename]'s compilation unit
    imported, as {!Merlin.Cmt.imports} answers them, read through the reader the
    project was built with. *)

val object_imports :
  project ->
  sources:Fpath.t list ->
  Fpath.t ->
  (string list, Merlin.Cmt.Unusable.t) result
(** [object_imports project ~sources dir] is the object names imported by the
    units Dune compiled into the object directory [dir] of a stanza whose source
    files are [sources], as {!Merlin.Cmt.object_imports} answers them, read
    through the reader the project was built with. Paths resolve as {!resolve}
    resolves them. The units include the modules a [(copy_files ...)] stanza or
    a rule brings into the stanza, which no source file of its directory is. *)

val finished : project -> Project_index.Path.t -> unit
(** [finished project filename] says [filename]'s own rules are done: its view
    lets go of its typedtree, and so does every view of a finished file a rule
    asked for since the last call. *)

val job : project -> ?file:Project_index.Path.t -> (unit -> 'a) -> 'a
(** [job project ?file f] runs [f] as one unit of work: the rules of [file] when
    given, a project rule's job otherwise. When it ends, every view [f] asked
    for lets go of its typedtree, but for a file whose own job is under way, and
    with [file], {!finished} says that file's rules are done. *)

val release_all : project -> unit
(** [release_all project] lets every view of [project] go of its typedtree. *)

val trees_held : project -> int
(** [trees_held project] is how many of [project]'s file views hold a typedtree
    now: those whose file's rules are under way, and those a rule asked of
    another file since that file's own rules were done. *)
