(** The overlay of [go build -overlay] ([go help build]): the contents a run
    reads for a file in place of the file's own.

    A caller compares two versions of a tree's sources over one build of the
    tree: the second run reads each changed source as the other version holds
    it. *)

type t
(** The type for an overlay. *)

val empty : t
(** [empty] replaces no file. *)

val of_file : string -> (t, string) result
(** [of_file path] is the overlay the JSON document [path] holds,
    [{"Replace": {"PATH": "REPLACEMENT", ...}}]: PATH, absolute or relative to
    the working directory, is read as the file REPLACEMENT holds it, and as
    absent where REPLACEMENT is empty. A document of any other shape, or one
    that cannot be read, is an [Error] naming [path]. *)

val load : t -> (string -> string) -> string -> string
(** [load t read path] is [read] of [path]'s replacement in [t], or of [path]
    when [t] replaces none. A path [t] reads as absent is read as itself: the
    caller leaves it out of the run ({!absent}). *)

val absent : root:string -> t -> string list
(** [absent ~root t] is each path [t] reads as absent, relative to [root] when
    it is below it and absolute otherwise. *)
