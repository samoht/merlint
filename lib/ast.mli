(** The parsetree of one source file: what the source says, readable with the
    file on disk and nothing else, so it answers for a file nobody has built. *)

(** The type for a source file's parsetree. *)
type t =
  | Implementation of Parsetree.structure  (** The parsetree of a [.ml]. *)
  | Interface of Parsetree.signature  (** The parsetree of a [.mli]. *)

val pp : t Fmt.t
(** [pp] prints the tree back as the source it parses to. *)

val v :
  ?service:Merlin.Cl_lock.Service.t ->
  filename:string ->
  content:string ->
  unit ->
  t
(** [v ?service ~filename ~content ()] parses [content] as [filename]'s kind: an
    interface when [filename] ends in [.mli], an implementation otherwise.
    Source that does not parse yields an empty tree rather than an error. The
    parser is a compiler-libs entry point and runs under {!Merlin.Cl_lock}: on
    [service]'s domain when given, so the calling fiber suspends instead of its
    domain blocking, and on the calling domain otherwise. *)
