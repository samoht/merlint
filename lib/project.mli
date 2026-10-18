(** Project root discovery *)

val root : string -> string
(** [root path] finds the enclosing Dune root: the nearest [dune-workspace]
    ancestor when present, otherwise the nearest [dune-project]. If [path] is a
    directory, searches from that directory. If [path] is a file, searches from
    its parent directory. Returns the current working directory if no project
    root is found. *)

val config_files : string -> string list
(** [config_files path] returns all [merlint.toml] config file paths from [path]
    up to the workspace root, ordered outermost-first. Closer configs override
    settings from outer ones; exclusions accumulate. *)

type link = {
  checkout : Fpath.t;  (** the checkout's own Dune root *)
  workspace : Fpath.t;  (** the Dune workspace that builds it *)
  path : Fpath.t;  (** the directory that workspace reaches the checkout by *)
}
(** The type for a checkout built from a workspace elsewhere. *)

val workspace_link : string -> (link option, string) result
(** [workspace_link path] is the workspace the checkout enclosing [path]
    declares it is built from, as [workspace = "<path>"] in its [merlint.toml],
    with the directory that workspace reaches the checkout by. A checkout whose
    dependencies resolve only inside a larger workspace must be analysed as that
    workspace knows it, and the declared path is relative to the [merlint.toml]
    that sets it.

    [Ok None] when no declaration exists up to the workspace root, or when the
    declared workspace is the checkout's own Dune root. [Error] says why a
    declaration cannot be honoured; the checkout is then analysed where it
    stands. *)

module Query : sig
  (** Structural queries over the shared {!Project_index.t}. These helpers
      answer project-shape questions for rules without re-reading or re-parsing
      dune files. *)

  type reference = private {
    requester : Project_index.Package.t;
        (** The package whose declaration names this library. *)
    name : string;  (** The raw local or public reference. *)
    library : Project_index.Library.t option;
        (** Its resolution in the requesting package's visibility context. *)
  }

  val re_exports : Project_index.Package.t -> string list -> reference list
  (** [re_exports package names] visits [names] and every explicit re-export
      reachable from them, in declaration order. Each provider's exports are
      followed once, so cycles terminate; repeated references retain their raw
      names and requesting context. Ordinary dependency edges are not followed.
      Missing resolutions remain explicit for each rule's own policy. *)

  val source_libraries : Project_index.t -> Project_index.Library.t list
  (** [source_libraries index] returns every library stanza discovered in the
      source tree. *)

  val library_module_map : Project_index.t -> (string * string list) list
  (** [library_module_map index] maps each [.ml] module basename to the local
      names of source libraries that own it. *)

  val library_module_map_of :
    Project_index.Library.t list -> (string * string list) list
  (** [library_module_map_of libs] is {!library_module_map} restricted to
      [libs], for callers that resolve modules within a single package rather
      than across the whole workspace (bare module names collide between
      unrelated packages). *)

  val resolve_library : Project_index.t -> string -> string
  (** [resolve_library index name] maps a public library reference back to the
      local stanza name when the referenced library is in the source tree.
      Unknown and already-local names pass through unchanged. *)

  val test_file_library : (string * string list) list -> string -> string option
  (** [test_file_library module_map basename] returns the unique source library
      tested by [basename] when [basename] follows the [test_<module>] naming
      convention. *)
end
