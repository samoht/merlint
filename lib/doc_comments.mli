(** The doc comments of one source file, keyed by the declaration each attaches
    to. Read off a parse of the file on disk, so they are available for a file
    nobody has compiled. *)

type comment = {
  text : string;  (** The comment's body, trimmed. *)
  loc : Merlin.Location.t;
      (** Where the comment itself is, for reporting on it. *)
  offset : int;
      (** The byte offset in the file at which {!field-text} starts, so that an
          offset into {!field-text} plus [offset] is one into the file. *)
}
(** The type for one doc comment. *)

type t
(** The type for a file's doc comments. *)

val v : filename:string -> Ast.t -> t
(** [v ~filename ast] is the doc comments [ast] attaches to its declarations,
    with [filename] naming the file in each comment's location. Source that does
    not parse has none: {!Ast.v} yields an empty tree for it, and a rule that
    reads doc comments then has nothing to say about the file. *)

val find : t -> start:int -> stop:int -> comment option
(** [find t ~start ~stop] is the doc comment attached to the declaration
    spanning byte offsets [start] to [stop], and [None] when that declaration
    carries none. The offsets are those of the declaration, not of the comment.
*)
