(** The doc comments of one source file, keyed by the declaration each attaches
    to, from the reader's parse of the source: they are available for a file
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

val v : filename:string -> Fact.Doc.t list -> t
(** [v ~filename docs] is the doc comments [docs] of a parse of [filename], with
    [filename] naming the file in each comment's location. *)

val find : t -> start:int -> stop:int -> comment option
(** [find t ~start ~stop] is the doc comment attached to the declaration
    spanning byte offsets [start] to [stop], and [None] when that declaration
    carries none. The offsets are those of the declaration, not of the comment.
*)
