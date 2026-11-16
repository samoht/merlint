(** Catalogues: units that compile other sources as nested modules.

    A catalogue embeds each source behind the line directive that names it, so
    the sources it holds are read off its typed tree. Reading one is a whole
    unmarshal, and the text of a unit says whether there is anything to read. *)

val embeds : string -> bool
(** [embeds text] is [true] iff a line of [text] starts with a line directive:
    [#] in the first column, a line number and a quoted file name, with optional
    blanks between them. No other text names another source to the compiler. *)

val owners : read:(Fpath.t -> string option) -> Fpath.t list -> Fpath.t list
(** [owners ~read files] is the [files] whose typed tree may hold other sources,
    in the order given: those whose text {!embeds} one, and those [read] has no
    text for, such as a generated target the source tree does not hold. [read]
    is called once per file. *)
