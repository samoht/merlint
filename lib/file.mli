(** File processing utilities. *)

val is_in_examples : string -> bool
(** [is_in_examples path] returns [true] if [path] is in an examples directory.
*)

val is_fuzz_dir : Fpath.t -> bool
(** [is_fuzz_dir dir] returns [true] if [dir] is a directory named [fuzz] or
    lies below one. This is the directory-level form {!is_in_fuzz_dir} is
    defined from, for callers that hold the directory itself rather than a file
    in it. *)

val is_in_fuzz_dir : Fpath.t -> bool
(** [is_in_fuzz_dir file] is [true] if [file] is below a directory named [fuzz],
    at any depth, so [fuzz/eio/fuzz_chaos.ml] counts as much as
    [fuzz/fuzz_chaos.ml]. The path should be relative to the analyzed project
    root, as for {!is_test}. *)

val is_in_test_dir : Fpath.t -> bool
(** [is_in_test_dir file] returns [true] if [file] is in a test directory. *)

val is_test : string -> bool
(** [is_test filename] returns [true] if [filename] names a test module or is
    below a [test] or [tests] directory. The path should be relative to the
    analyzed project root when checking project-local conventions. *)

val is_unit_companion_module : string -> bool
(** [is_unit_companion_module basename] returns [true] when [basename] is a
    companion implementation module such as [foo_intf]. These files belong to
    the same unit as [foo.ml]/[foo.mli], rather than defining a separate
    module-level API or test suite. *)

val is_in_private_library : Project_index.t -> Fpath.t -> bool
(** [is_in_private_library index file] returns [true] if [file] belongs to a
    private library (no public_name). *)

val is_entrypoint : Project_index.source_stanza list -> Fpath.t -> bool
(** [is_entrypoint stanzas file] is [true] when [file] is the implementation or
    interface named as an executable or test entry point by a stanza that owns
    it. Helper modules of that stanza keep their module role. Paths are absolute
    source paths from the project index. *)

val process_lines_with_location :
  string ->
  string ->
  (int -> string -> Merlin.Location.t -> 'a option) ->
  'a list
(** [process_lines_with_location filename content f] processes lines with
    location information. *)
