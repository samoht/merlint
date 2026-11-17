(** The program that reads a tree's typed artefacts for merlint.

    merlint reads no compiler's typed trees itself: a [.cmt] file is its
    compiler's marshalled typed tree, and only that compiler's [compiler-libs]
    read it. merlint carries the source of a reader, a program that links
    [compiler-libs] and nothing else, compiles it with the compiler that built
    the tree it lints, and asks it for the {!Fact} of each unit.

    A compiled reader is kept in a cache, keyed by the compiler's typed-tree
    format and by the reader's source, so the first run on a tree's compiler
    compiles it and the next ones start it. *)

(** {1:source The reader's source} *)

(** The source of the reader one compiler compiles.

    The reader is one program for every compiler but for its shim: the module
    that reads what the compilers' typed trees spell differently. Each shim
    names the first release it reads; a compiler compiles the shim of the latest
    release not after its own. *)
module Source : sig
  type t
  (** The type for the reader's source as one compiler compiles it. *)

  val v : Compiler.t -> t
  (** [v compiler] is the reader's source for [compiler]: the shim of the latest
      release not after [compiler]'s version, or of the earliest release a shim
      reads when [compiler] precedes them all. *)

  val shim : t -> string
  (** [shim t] is the release [t]'s shim reads, such as ["5.4"]. *)

  val files : t -> (string * string) list
  (** [files t] is [t]'s files, as their names and contents, in the order the
      compiler takes them. *)

  val digest : t -> string
  (** [digest t] is the hexadecimal digest of {!files}. *)
end

(** {1:cache The cache} *)

(** Where a compiled reader is kept. *)
module Key : sig
  type t
  (** The type for a compiled reader's identity: the typed-tree format of the
      compiler that compiled it, and the digest of the source it compiled. *)

  val v : Compiler.t -> Source.t -> t
  (** [v compiler source] is the key of [source] compiled by [compiler]. Two
      compilers that write one format share a reader: it reads the typed trees
      of both. *)

  val path : t -> Fpath.t
  (** [path t] is where the cache keeps [t]'s reader, relative to the cache:
      [MAGIC/DIGEST], such as [Caml1999T036/0f3a...]. *)

  val to_string : t -> string
  (** [to_string t] is the line a reader of key [t] prints when asked
      [identify]. *)

  val equal : t -> t -> bool
  (** [equal a b] is [true] when [a] and [b] name one reader. *)

  val pp : t Fmt.t
  (** [pp] prints a key as {!to_string}. *)
end

val cache_dir : (string -> string option) -> Fpath.t option
(** [cache_dir getenv] is the directory readers are kept in:
    [$XDG_CACHE_HOME/merlint/readers] when [XDG_CACHE_HOME] is set to an
    absolute path, [$HOME/.cache/merlint/readers] otherwise, and [None] when
    neither names an absolute directory. *)

(** The type for why no reader is available. *)
type error =
  | Unasked of string
      (** The build could not say which compiler it uses: why. *)
  | No_cache  (** No directory to keep readers in: see {!cache_dir}. *)
  | Compile of { compiler : Compiler.t; output : string }
      (** The compiler refused the reader's source: what it said. *)
  | Broken of { reader : Fpath.t; reason : string }
      (** A reader just compiled does not identify as the one asked for. *)

val pp_error : error Fmt.t
(** [pp_error] prints an error as a sentence naming the compiler or the reader.
*)

type compile =
  cwd:Eio.Fs.dir_ty Eio.Path.t ->
  Source.t ->
  output:string ->
  (unit, string) result
(** The type for compiling the reader: [compile ~cwd source ~output] writes the
    files of [source] in [cwd], compiles them there into the executable
    [output], a name in [cwd], and is [Error] with what the compiler said when
    it refuses them. *)

val compile :
  _ Eio.Process.mgr -> root:Fpath.t -> compiler:Compiler.t -> compile
(** [compile mgr ~root ~compiler] compiles with [compiler], the compiler Dune
    builds [root] with, through [dune exec]: its [ocamlopt] when it has a native
    code compiler, its [ocamlc] otherwise, against its own [compiler-libs]. *)

val install :
  fs:Eio.Fs.dir_ty Eio.Path.t ->
  _ Eio.Process.mgr ->
  cache:Fpath.t ->
  compile:compile ->
  Compiler.t ->
  Source.t ->
  (Fpath.t, error) result
(** [install ~fs mgr ~cache ~compile compiler source] is the path of a reader of
    {!Key.v}[ compiler source] under [cache]. A reader the cache holds is used
    when it identifies as that key; any other file at its path, a reader cut
    short or of another key, is replaced. A reader is compiled in a directory of
    its own beside its path and renamed onto it, so a run concurrent with this
    one finds a whole reader or none, and two runs that both compile leave one
    of their two equal readers. *)

val lookup :
  fs:Eio.Fs.dir_ty Eio.Path.t -> cache:Fpath.t -> string -> Fpath.t option
(** [lookup ~fs ~cache magic] is the reader [cache] holds for typed trees that
    start with [magic]: the path of the key {!Key.v}[ c (Source.v c)] of a
    compiler [c] writing [magic], when a file is there. It runs nothing and asks
    no build which compiler it uses: whether the file is a whole reader of that
    key is for the reader to answer. *)

(** {1:run Running a reader} *)

type t
(** The type for the readers of a run: processes of one reader, each asked one
    unit at a time. *)

val start : sw:Eio.Switch.t -> _ Eio.Process.mgr -> root:Fpath.t -> Fpath.t -> t
(** [start ~sw mgr ~root reader] starts one process of the reader at [reader]
    for the project at [root], against which it resolves the source a unit
    records. Its processes stop when [sw] finishes or {!stop} is called. *)

val widen : t -> int -> unit
(** [widen t n] starts processes of [t]'s reader until [n] run. A request takes
    a process nothing else is asking, so [n] requests made at once are answered
    at once. It runs on the domain that started [t], whose switch the processes
    run under, and does nothing to a reader that did not start. *)

val readers : t -> int
(** [readers t] is the number of processes [t] runs: [0] when it did not start.
*)

val parse : t -> contents:string -> Fpath.t -> Fact.answer
(** [parse t ~contents source] is the {!Fact.Parsed} parse of [contents], the
    bytes merlint reads for [source], with the grammar [source]'s extension
    names: an interface for [.mli], an implementation otherwise. It needs no
    build: the reader parses with its compiler's parser. *)

val signature : t -> Fpath.t -> Fact.answer
(** [signature t artefact] is the reader's answer for the [.cmti] or [.cmt] file
    [artefact]: the {!Fact.Signature} its unit exports, whatever source it
    records. *)

val facts :
  t -> ?materialized:Fpath.t list -> contents:string -> Fpath.t -> Fact.answer
(** [facts t ~materialized ~contents source] is the facts of [source], a path
    under [t]'s root whose bytes merlint reads as [contents], from the first of
    these the build wrote that answers for it:
    - the [.cmt] or [.cmti] file of [source]'s own unit, when it records
      [source] and compiled [contents] to the end: [.cmti] for an interface,
      [.cmt] otherwise;
    - the unit of a copy of [source] Dune made at one of [materialized], the
      targets of the rules that copy it (default [[]]), when it compiled
      [contents], behind the directive a copy may start with;
    - when neither exists, the module of a catalogue that compiles [source]
      behind a [# 1] directive naming it, when the catalogue's unit describes
      the catalogue as it is now and the catalogue holds [contents]. Its
      locations are in [source]'s own lines and bytes.

    When none answers, the reason is the worst of theirs: {!Fact.Partial}, then
    {!Fact.Stale}, then {!Fact.Absent}, which is also the answer when the build
    wrote none. *)

val of_build :
  sw:Eio.Switch.t ->
  fs:Eio.Fs.dir_ty Eio.Path.t ->
  ?magic:string ->
  _ Eio.Process.mgr ->
  root:Fpath.t ->
  cache:Fpath.t option ->
  t
(** [of_build ~sw ~fs ?magic mgr ~root ~cache] is the reader of [root]'s typed
    trees, {!start}ed. [magic] is their format, read from one of them, when the
    build wrote any: the reader [cache] holds for it ({!lookup}) starts without
    asking Dune anything, once its first answer identifies it as that key.
    Otherwise it is the reader of the compiler Dune builds [root] with
    ({!Build.compiler}), {!install}ed in [cache] with {!compile}. [cache] is
    {!cache_dir} of the environment.

    When no reader can be started, because there is no cache, Dune cannot say
    which compiler it uses or that compiler refuses the reader, the result
    answers every request {!Fact.Failed} with why, and {!unstarted} says why
    once a request has reached it: a run in which no rule asks for facts needs
    no reader. *)

val unstarted : t -> error option
(** [unstarted t] is why [t] could not start, once a request has reached it, and
    [None] while it runs or while no request has. *)

type stats = {
  facts : int;  (** {!facts} answers that were {!Fact.Facts}. *)
  unusable : int;  (** {!facts} answers that were {!Fact.Unusable}. *)
  signatures : int;  (** {!signature} answers that were {!Fact.Signature}. *)
}
(** The type for how many answers a reader gave its callers, by kind. *)

val stats : t -> stats
(** [stats t] is how many answers [t] has given since it was made. *)

val pp_stats : stats Fmt.t
(** [pp_stats] prints stats as [facts=F unusable=U signatures=S]. *)

val stop : t -> unit
(** [stop t] closes the reader's input and waits for it to exit. It does nothing
    to a reader that did not start. *)
