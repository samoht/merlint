(** Source rewrites a finding carries.

    An edit replaces a byte range of one file with new text. A rule attaches the
    edits that resolve a finding to its {!Issue.t}, and [merlint --fix] applies
    them. *)

type t
(** The type for one edit: the bytes of a file from offset {!val-start} up to,
    not including, offset {!val-stop}, and the text that replaces them. *)

val v : file:Fpath.t -> start:int -> stop:int -> string -> t
(** [v ~file ~start ~stop text] replaces the bytes from offset [start] up to,
    not including, offset [stop] of [file] with [text].

    @raise Invalid_argument if [start < 0] or [stop < start]. *)

val file : t -> Fpath.t
(** [file e] is the file [e] rewrites. *)

val start : t -> int
(** [start e] is the offset of the first byte [e] replaces. *)

val stop : t -> int
(** [stop e] is the offset just past the last byte [e] replaces. *)

val text : t -> string
(** [text e] is the text [e] puts in place of its range. *)

val overlaps : t -> t -> bool
(** [overlaps a b] is [true] when [a] and [b] rewrite the same file and their
    ranges share a byte, or both insert at the same offset, so that the result
    of applying both would depend on their order. *)

val select : ('a * t list) list -> ('a * t list) list * 'a list
(** [select findings] is [(applied, refused)]. A finding is applied when it
    carries at least one edit and none of its edits overlaps an edit of a
    finding applied before it, in the order of [findings]; any other finding is
    refused. Both lists keep the order of [findings]. *)

val by_file : t list -> (Fpath.t * t list) list
(** [by_file edits] is [edits] grouped by {!file}, files in {!Fpath.compare}
    order and each group in the order of [edits]. *)

val apply : t list -> string -> (string, string) result
(** [apply edits content] is [content] with every edit of [edits] applied, the
    offsets of each edit referring to [content] as given. It is [Error msg] when
    two edits overlap or a range ends past [content]. The {!file} of each edit
    is not read. *)

val pp : t Fmt.t
(** [pp] prints an edit as [FILE:START-STOP: "TEXT"]. *)

val equal : t -> t -> bool
(** [equal a b] is [true] when [a] and [b] have the same file, range and text.
*)

val compare : t -> t -> int
(** [compare a b] orders edits by file, then start, then stop, then text. *)
