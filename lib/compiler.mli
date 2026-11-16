(** The compiler whose typed trees merlint reads.

    merlint reads [.cmt] and [.cmti] files with the typer of the compiler it was
    built with, and that typer reads its own compiler's format and no other. A
    tree another compiler built is read by the merlint that compiler builds;
    this one names the mismatch instead of reading the tree as source errors. *)

type t
(** A compiler, as its version and the magic number of the typed trees it
    writes. *)

val v : version:string -> cmt_magic:string -> t
(** [v ~version ~cmt_magic] is the compiler [version] whose typed trees start
    with [cmt_magic], such as ["Caml1999T036"]. *)

val of_config : string -> (t, string) result
(** [of_config config] is the compiler whose [ocamlc -config] printed [config],
    read from its lines [version: V] and [cmt_magic_number: M]. [Error] names
    the line [config] lacks. *)

val version : t -> string
(** [version t] is [t]'s version, such as ["5.4.1"]. *)

val cmt_magic : t -> string
(** [cmt_magic t] is the magic number of [t]'s typed trees. *)

val pp : t Fmt.t
(** [pp] formats a compiler as its version and its typed-tree magic number. *)

val equal : t -> t -> bool
(** [equal a b] is [true] when [a] and [b] have one version and one format. *)

val merlint : t
(** [merlint] is the compiler this merlint was built with, whose typed trees it
    reads. *)

val header_length : int
(** [header_length] is the number of leading bytes of an artefact that
    {!foreign} reads. *)

val typed_tree_magic : (int -> int -> string option) -> string option
(** [typed_tree_magic read] is the magic number of the typed tree an artefact
    holds, such as ["Caml1999T036"], where [read off len] is the artefact's
    [len] bytes at offset [off] and [None] past its end. A [.cmt] or [.cmti]
    that starts with its unit's interface has the typed tree after it. It is
    [None] when the artefact holds no typed tree. *)

val foreign : t -> string -> string option
(** [foreign t header] is the magic number of the typed tree whose first bytes
    are [header] when another compiler than [t] wrote it, and [None] when [t]
    did or [header] starts no typed tree. *)

val mismatch :
  t ->
  artefact:Fpath.t ->
  magic:string ->
  tree:(string, string) result ->
  string
(** [mismatch t ~artefact ~magic ~tree] is the sentence that refuses a run whose
    [artefact] another compiler wrote, its typed tree carrying [magic]: it names
    [t] and the tree's compiler, [Ok version] as the build resolves it or
    [Error reason] when that could not be asked. *)
