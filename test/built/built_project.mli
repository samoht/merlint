(** Dune projects built in a temporary directory, read through the reader of the
    compiler that built them. *)

type t
(** The type for a built project and the reader of its compiler. *)

val with_project : (string * string) list -> (t -> 'a) -> 'a
(** [with_project files f] writes [files], as paths relative to a new temporary
    directory and their contents, beside a [dune-project], builds the
    directory's [@check] alias, starts the reader of the compiler Dune builds it
    with, and is [f] of the result. The directory is removed when [f] returns.
*)

val reader : t -> Merlint.Reader.t
(** [reader t] is the reader of the compiler that built [t]. *)

val root : t -> string
(** [root t] is the project's directory. *)

val file : t -> string -> string
(** [file t path] is [path], relative to {!root}, as an absolute path. *)

val facts : t -> string -> Merlint.Fact.answer
(** [facts t path] is the reader's answer for the source [path], relative to
    {!root}. *)

val parse : t -> filename:string -> string -> Merlint.Fact.answer
(** [parse t ~filename contents] is the reader's parse of [contents] as the
    source [filename], relative to {!root}, which need not exist. *)

val artefact : t -> string -> string
(** [artefact t path] is the absolute path of [path], relative to the build
    directory of the project's default context, such as
    [".lib.objs/byte/lib.cmti"]. *)
