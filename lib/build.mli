(** Shell out to [dune build] for the artefacts typedtree-backed rules need: a
    warm-up scoped to the directories that run analyses, so [@check] has
    produced the [.cmi] files a file is typed against and the [.cmt] / [.cmti]
    that answer for it directly. *)

(** Why a build did not produce the artefacts that were asked for.

    The three are apart because a caller does different things about them, and
    dune tells them apart only on stderr: it reports a busy root and code that
    does not compile with the same exit code. *)
type unbuilt =
  | Contended of string
      (** Another dune holds this root, so the build never started. Nothing is
          wrong with the tree and nothing about it has been established; the
          same command run later does the work. *)
  | Broken of string
      (** The build ran and the project did not build. What dune said is the
          message, and it is the thing to fix. *)
  | Unscoped of string
      (** A scope [root] does not contain, so there is no [check] alias under it
          to ask for. merlint's own argument is wrong, and the whole-tree alias
          would build past it without saying so. *)

val message : unbuilt -> string
(** [message unbuilt] is the sentence to show a user: what did not happen, and
    what dune said about it. *)

val ensure_project_built :
  ?env:string array ->
  root:Fpath.t ->
  scopes:Fpath.t list ->
  targets:Fpath.t list ->
  _ Eio.Process.mgr ->
  (unit, unbuilt) result
(** [ensure_project_built ?env ~root ~scopes ~targets mgr] runs a single
    [dune build --root <root> --build-dir <build>] over each exact [target] and
    the [check] alias of each directory in [scopes], in the environment [env],
    this process's own by default, less INSIDE_DUNE: the build is one of [root]
    and not an action of the dune that may have started merlint ([dune exec]),
    so it reads and fills the shared cache. [<build>] is {!Dune.Root.build_dir}
    of [root], the directory whose [default] context holds the typedtrees
    merlint reads, so the build writes where the rules read, whatever
    [DUNE_BUILD_DIR] says. When [<build>] is under [root], a directory below
    [root] becomes [@<build>/default/<dir>/check] and [root] itself
    [@<build>/default/check]: naming the context avoids building unrelated
    workspace contexts. An external [<build>] has no such path, so the requests
    are source-relative ([@<dir>/check]) and Dune builds them in every context
    of the workspace.

    Dune's stderr is captured, because it is the only place the difference
    between {!constructor-Contended} and {!constructor-Broken} is written: both
    exit 1. *)

val exec :
  ?env:string array ->
  ?cwd:Eio.Fs.dir_ty Eio.Path.t ->
  root:Fpath.t ->
  _ Eio.Process.mgr ->
  string list ->
  (string, string) result
(** [exec ?env ?cwd ~root mgr argv] is the output of [argv] run by [dune exec]
    in [root]'s build context, which resolves its program as the build does:
    from the switch, the workspace or a lock directory. It runs in [cwd], this
    process's own by default, in the environment [env] less INSIDE_DUNE; [Error]
    carries what the command said when it fails. *)

val compiler :
  ?env:string array ->
  root:Fpath.t ->
  _ Eio.Process.mgr ->
  (Compiler.t, string) result
(** [compiler ?env ~root mgr] is the compiler Dune builds [root] with: the
    [ocamlc -config] {!exec} runs. [Error] says why it could not be asked. *)

val await_unlocked :
  fs:_ Eio.Path.t ->
  root:Fpath.t ->
  on_wait:(int option -> unit) ->
  [ `Free | `Released ]
(** [await_unlocked ~fs ~root ~on_wait] returns once no dune holds the build
    lock of [root], the [flock] dune takes on [_build/.lock]: [`Free] at once
    when nothing holds it or there is none, and otherwise [`Released] when the
    holder lets go, by the kernel's blocking [flock], after [on_wait pid] is
    called once with the process id dune wrote in the lock, when it did. A
    cancelled wait answers at the cancel and holds nothing. *)

val typed_tree : root:string -> Fpath.t -> Fpath.t option
(** [typed_tree ~root file] is the [.cmt] or [.cmti] file [root]'s build wrote
    for [file], and [None] when there is none. It reads nothing of it. *)

val cmt_artefact :
  root:string ->
  Fpath.t ->
  (string * (unit, Merlin.Cmt.Unusable.t) result) option
(** [cmt_artefact ~root file] is the [.cmt] / [.cmti] path for [file] under
    [root]'s [_build], paired with [Ok ()] when the artefact describes all of
    the current source and the reason it does not otherwise. [None] when no
    artefact exists or the file cannot be resolved. *)

type source_status =
  | Compiled  (** Source exists and its [.cmt] / [.cmti] is up to date. *)
  | Not_compiled
      (** Source exists but has no fresh [.cmt] / [.cmti] artefact, so
          typedtree-backed analysis cannot run on it yet. A build produces one.
      *)
  | Uncompilable
      (** Source exists and the compiler refused it: the artefact left for it is
          the part of the unit typed before the error, so no typedtree answers
          for the file and no build will produce one until the source is fixed.
          Distinct from {!constructor-Not_compiled}, which a build clears. *)
  | Skipped
      (** Source exists on disk but the project index did not capture it (e.g. a
          roots-scoped scan that dropped a sibling), so a [.mli]/[.ml] check
          must not treat it as absent. Distinct from {!constructor-Missing}. *)
  | Missing  (** No such source file exists on disk. *)

val source_status :
  root:string -> index:Project_index.t -> Fpath.t -> source_status
(** [source_status ~root ~index file] classifies [file] for typedtree-backed
    analysis: presence from {!Project_index.source_presence}, artefact freshness
    from {!Merlin.Cmt.status}. Rules use it to tell a genuinely absent interface
    from one that merely lacks a fresh artefact, one the compiler refused, or
    one that escaped indexing. *)
