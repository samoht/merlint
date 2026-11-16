(** Classify a cross-module type as abstract or transparent by reading the
    signature its declaring module's [.cmti] interface exports, so polymorphic
    comparison can be flagged only on types whose representation is hidden. *)

type t =
  | Abstract  (** declared [type t] with no public manifest *)
  | Transparent of Fact.Type.t list
      (** a variant, record, or manifest alias - including a private one, whose
          representation is still readable - carrying the member types to
          compare in turn (an alias's target, a record's fields, a variant's
          arguments) so a transparent type that contains an abstract one is
          still rejected *)
  | Unknown  (** the declaring interface or the type could not be resolved *)

val pp : t Fmt.t
(** [pp] prints the classification name (for debugging). *)

type locals
(** The modules and module types one compilation unit defines itself. A module
    bound in a source file is not a compilation unit and has no interface on
    disk - a functor applied there writes no artefact at all - so a type it
    names ([Streams.key] for a local [Map.Make (Counted)]) resolves only from
    the module type the typechecker recorded for the binding. *)

val locals : Fact.tree option -> locals
(** [locals tree] reads the top-level module and module-type bindings of
    [tree]'s compilation unit, empty for [None]. A nested module needs no entry
    of its own: it is reached by navigating the enclosing binding's module type.
*)

val names_local : locals option -> string -> bool
(** [names_local locals path] is [true] when [path]'s head is one of the modules
    [locals] records, so {!classify} will read [path] out of that binding. A
    caller uses it to decide whether a resolved type's members are written in
    this unit's scope (they are, when it holds) or in the scope of the interface
    they were read from (when it does not). *)

val mangle_lib : string -> string
(** [mangle_lib m] maps the first component of a type path to its library's
    compilation-unit prefix: it lowercases an ordinary module ([X509] ->
    ["x509"]), keeps a compiler-mangled suffix ([Eio__File] -> ["eio__File"]),
    and strips a trailing namespace marker ([Eio__] -> ["eio"]). *)

val collapse_underscores : string -> string
(** [collapse_underscores s] folds any run of three or more underscores back to
    two, since a compilation-unit name never has three in a row (joining a
    ["Eio__"] wrapper with a submodule yields ["eio____File"] -> ["eio__File"]).
*)

val library_of : ?enclosing:string -> string -> string
(** [library_of ?enclosing path] names the library [path]'s head belongs to. A
    wrapped sub-unit head names its library before the ["__"]
    (["Cascade__Css.t"] -> ["cascade"]); a bare head is a short sibling alias
    when [enclosing] is set (taking that library) or a library of its own
    otherwise (["Re.t"] -> ["re"]). *)

val classify :
  signature:(Fpath.t -> Fact.Module_type.signature option) ->
  root:string ->
  ?locals:locals ->
  ?lib:string ->
  path:string ->
  unit ->
  t
(** [classify ~signature ~root ~path ()] resolves the fully qualified type
    [path] against the project's built interfaces under [root], memoised. The
    interfaces are read from [root]'s default build context first (what
    [dune build @check] leaves for an in-tree package), then its install layout,
    then the opam switch, and the first that holds a unit is the one read. A
    unit name that two libraries of the default context both define resolves to
    {!constructor-Unknown}. Follows module aliases, reads a type re-exported via
    [include module type of], and reads a [.cmt] implementation for modules with
    no [.mli]. [?lib] retries a short sibling reference as a sub-unit of library
    [lib]; [?locals] resolves a path headed by one of the citing unit's own
    modules from the typechecker's recorded module type. [signature artefact] is
    the signature the unit of the [.cmti] or [.cmt] file [artefact] exports, as
    the reader reads it ({!File_view.signature}). *)

val has_value :
  signature:(Fpath.t -> Fact.Module_type.signature option) ->
  root:string ->
  ?locals:locals ->
  path:string ->
  unit ->
  bool
(** [has_value ~signature ~root ~path ()] checks that a value is exported by the
    resolved module signature. Shares {!classify}'s pure interface traversal and
    local module resolution. A missing or unreadable declaration returns
    [false]. *)
