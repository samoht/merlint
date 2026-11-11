(** Centralized configuration for all merlint rules. *)

type t = {
  max_complexity : int;
  max_function_length : int;
  max_module_length : int;
  max_nesting : int;
  exempt_data_definitions : bool; (* Don't check length for pure data *)
  max_underscores_in_name : int;
  min_name_length_underscore : int;
  allowed_words : string list;
      (** Words treated as atomic by naming rules (e.g. EdDSA, ECDSA). *)
  topics : string list;
      (** Canonical opam tag vocabulary; E915 rejects any tag not in it. *)
  allowed_states : string list;
      (** State-machine module basenames replacing the default role vocabulary
          for the protocol rules (E946-E949) when set. *)
  allowed_names : string list;
      (** Value names exempt from the naming rules, e.g. E955's ban on the [']
          verb suffix. *)
  disallowed_modules : string list;
      (** Module paths whose use E221 flags; empty by default. *)
  disallowed_libraries : string list;
      (** Library / opam-package names E942 flags; empty by default. *)
  allow_obj_magic : bool;
  allow_str_module : bool;
  allow_catch_all_exceptions : bool;
  require_ocamlformat_file : bool;
  require_mli_files : bool;
  exclusions : Rule_config.t;
}

val default : t
(** [default] configuration with recommended settings. *)

val allows : t -> bare:string -> qualified:string -> bool
(** [allows t ~bare ~qualified] is whether {!allowed_words} exempts a name,
    matching either its bare form ([create]) or its module-qualified form
    ([Container.create]). A qualified entry exempts only that one binding. *)

val equal : t -> t -> bool
(** [equal a b] returns true if [a] and [b] are equal. *)

val compare : t -> t -> int
(** [compare a b] returns a comparison result between [a] and [b]. *)

val pp : t Fmt.t
(** [pp] is a pretty-printer for the configuration. *)

(** Configuration file loading. *)

val file : string -> string option
(** [file path] finds the outermost merlint.toml config file from the given
    path. *)

val load : string -> t
(** [load path] loads and merges all merlint.toml config files from [path] up to
    the workspace root. Settings from closer files override outer ones; rule
    exclusions accumulate.

    @raise Failure
      on a key merlint does not know, naming the key, its file and the known key
      closest to it. *)

val for_file : string -> t
(** [for_file file] returns the config that applies to [file], merging
    merlint.toml files from [file]'s directory up to the workspace root.
    Settings from closer files override outer ones; rule exclusions accumulate.

    @raise Failure on an unknown key, as {!load} does. *)
