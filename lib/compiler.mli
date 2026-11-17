(** The compiler that built a tree.

    A [.cmt] or [.cmti] file is the typed tree of one compiler, marshalled in
    its format, which no other compiler reads. merlint reads none itself: the
    reader the tree's own compiler builds reads them ({!Reader}), and the
    compiler is what that reader is compiled with and cached by. *)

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

val typed_tree_magic : (int -> int -> string option) -> string option
(** [typed_tree_magic read] is the magic number of the typed tree an artefact
    holds, such as ["Caml1999T036"], where [read off len] is the artefact's
    [len] bytes at offset [off] and [None] past its end. A [.cmt] or [.cmti]
    that starts with its unit's interface has the typed tree after it. It is
    [None] when the artefact holds no typed tree. *)
