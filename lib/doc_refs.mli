(** The references a document makes to the tree it sits in.

    A Markdown or odoc page points at files in two ways: a link, whose
    destination a renderer follows, and a path or citation written as code
    ([`lib/foo.ml`], [`lib/foo.ml:120`], [`lib/foo.ml:decode`]), which a reader
    follows by hand. Both rot silently when the file moves. This module reads
    them out of a page's text; resolving them against the tree is the caller's.

    Text inside a fenced code block or an HTML comment is not read: a command in
    a fence may create the path it names. Nor is a path that titles a fenced
    block, as a heading that is the path alone with only blank lines before the
    fence ([### `test/cram/dune`]): the page shows that file as an example, so
    the path names the example wherever the page writes it, not a file of the
    tree. *)

(** The type for the document formats read: [.md] and [.mld]. *)
type kind = Markdown | Odoc

val kind_of_file : string -> kind option
(** [kind_of_file f] is the format of [f] by its extension, [None] for a file
    that is neither. *)

(** The type for a citation into a file. *)
type cite =
  | Lines of int * int  (** [path:N] or [path:N-M]. *)
  | Name of string  (** [path:name], a definition in the file. *)

(** The type for a page's references. *)
type t =
  | Link of { line : int; dest : string }
      (** A link or image destination, or a reference definition's, as written.
      *)
  | Path of { line : int; path : string; cite : cite option }
      (** A relative path written as inline code, with a [/] in it, and the
          citation after its [:] if any. *)

val pp : t Fmt.t
(** [pp] formats a reference as [LINE: link DEST] or [LINE: path PATH], with its
    citation. *)

val refs : kind -> string -> t list
(** [refs kind text] is every reference in [text], in order. Lines count from 1.
*)

val split_dest : string -> (string * string) option
(** [split_dest d] is the path and the fragment of a link destination [d], the
    fragment without its [#] and percent-decoded, or [None] when [d] is not a
    path of this tree: it has a scheme ([https:], [mailto:]) or starts with [//]
    or [/]. A destination that is a fragment alone has the path [""]. *)

val anchors : string -> string list
(** [anchors text] is every fragment a Markdown document defines, lowercased:
    the slug of each heading as GitHub derives it (a repeated slug gets [-1],
    [-2]...), each HTML [id] or [name] attribute and each [{#id}]. *)

module Anchors : sig
  type t
  (** The anchors of the pages a run links into, each page's computed once. *)

  val v : unit -> t
  (** [v ()] holds no page. *)

  val find : t -> Fpath.t -> (unit -> string option) -> string list option
  (** [find t page text] is the {!anchors} of [page], whose text is [text ()],
      or [None] when [page] has no text. [text] is called on the first lookup of
      [page] and on no later one. *)
end

val slug : string -> string
(** [slug heading] is GitHub's fragment for a heading's text: link destinations,
    HTML tags, backticks and emphasis dropped, lowercased, every character that
    is not a letter, digit, [_], [-] or space dropped, and each space a [-]. *)

val fragment : string -> string
(** [fragment f] is the link fragment [f] as {!anchors} spells one: lowercased,
    symbols and emoji dropped. *)

val defines : ocaml:bool -> name:string -> string -> bool
(** [defines ~ocaml ~name text] is whether [text] defines [name]: for OCaml
    source ([ocaml]), as a value, type, module, exception, external, class,
    constructor or record field; otherwise wherever [name] appears as a word. *)

val line_count : string -> int
(** [line_count text] is the number of lines of [text], a final newline ending
    the last rather than starting another. *)
