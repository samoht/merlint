(** What E958 and E959 read of a file they judge by its name: whether it is a
    script, and whether it sits where a script is kept by construction. *)

val is_script : Fpath.t -> bool
(** [is_script p] is [true] when [p]'s extension is [.py], [.sh], [.bash] or
    [.js]. *)

val is_python : Fpath.t -> bool
(** [is_python p] is [true] when [p]'s extension is [.py]. *)

val kept : tracked:(string -> bool) -> string -> bool
(** [kept ~tracked rel] is [true] when the file at [rel], relative to the
    repository's root, is a script by construction: inside a cram page's
    directory (a segment ending in [.t]), inside an interop oracle (a segment
    [interop]), or inside a Python package, a directory at or above it holding a
    [pyproject.toml] or a [requirements.txt] that [tracked] names. *)

val judged : enabled:(string -> bool) -> Fpath.t -> bool
(** [judged ~enabled p] is [true] when a rule [enabled] answers for its code
    judges the file [p] by its name: E960 every file, E958 and E959 a script,
    E924 a Markdown or odoc page. *)
