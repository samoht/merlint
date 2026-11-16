(** Locations of issues: conversions from compiler locations, whole-file
    locations and the path forms diagnostics print. *)

val of_typed : filename:string -> Ocaml_parsing.Location.t -> Merlin.Location.t
(** [of_typed ~filename loc] converts a compiler location to a Merlin location.
*)

val of_fact : filename:string -> Fact.loc -> Merlin.Location.t
(** [of_fact ~filename loc] is [loc], a range of [filename], as a Merlin
    location. *)

val relative_to : root:Fpath.t -> Fpath.t -> Fpath.t
(** [relative_to ~root path] returns [path] relative to [root] when possible. *)

val current_dir_relative : Fpath.t -> Fpath.t
(** [current_dir_relative path] returns [path] relative to the current directory
    when possible. *)

val in_file : Fpath.t -> Merlin.Location.t
(** [in_file path] is the location at the very start of [path] (line 1, column
    0), for an issue about a whole file rather than a line: the engine's
    per-file exclusion treats it as belonging to that file. *)

val pp : Merlin.Location.t Fmt.t
(** [pp] formats a location as [file:line:column], its start. *)
