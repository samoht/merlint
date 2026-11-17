(** Locations of issues: ranges of a source file, whole-file locations and the
    path forms diagnostics print. *)

type position = { line : int; col : int }
(** The type for positions in a source file: a 1-based line and a 0-based
    column. *)

type t = { file : string; start : position; end_ : position }
(** The type for ranges of a source file. *)

val v :
  file:string ->
  start_line:int ->
  start_col:int ->
  end_line:int ->
  end_col:int ->
  t
(** [v ~file ~start_line ~start_col ~end_line ~end_col] is the range of [file]
    from [start_line], [start_col] to [end_line], [end_col]. *)

val file : t -> string
(** [file l] is the source file of [l]. *)

val start_line : t -> int
(** [start_line l] is the line [l] starts on. *)

val compare : t -> t -> int
(** [compare l0 l1] orders locations by file, then start, then end. *)

val equal : t -> t -> bool
(** [equal l0 l1] is [compare l0 l1 = 0]. *)

val contains : t -> t -> bool
(** [contains outer inner] is whether [inner] lies within [outer], in the same
    file, its boundaries included. *)

val of_fact : filename:string -> Fact.loc -> t
(** [of_fact ~filename loc] is [loc], a range of [filename]. *)

val relative_to : root:Fpath.t -> Fpath.t -> Fpath.t
(** [relative_to ~root path] returns [path] relative to [root] when possible. *)

val current_dir_relative : Fpath.t -> Fpath.t
(** [current_dir_relative path] returns [path] relative to the current directory
    when possible. *)

val in_file : Fpath.t -> t
(** [in_file path] is the location at the very start of [path] (line 1, column
    0), for an issue about a whole file rather than a line: the engine's
    per-file exclusion treats it as belonging to that file. *)

val pp : t Fmt.t
(** [pp] formats a location as [file:line:column], its start. *)
