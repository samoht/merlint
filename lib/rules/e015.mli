(** E015: Long Modules. *)

val lines : string -> int
(** [lines content] is the number of lines of [content], as [wc -l] counts them
    for a file that ends with a newline: the newlines, plus one for a last line
    that lacks its own. *)

val rule : Rule.t
(** [rule] is the E015 rule definition. It reads a [.ml] file's bytes only, so
    it needs no typed tree. A module a dune rule generates is skipped. A
    finding's measure is the module's line count: a gate that compares two
    readings of a change counts a long module the change lengthens as a new
    finding, and one it shortens or leaves as long as not. *)
