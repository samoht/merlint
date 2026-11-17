(** Where Dune writes the typed tree of a source.

    Dune compiles a source [dir/m.ml] into a [.cmt] file of an object directory
    [dir/.STANZA.objs/byte] under each build context ([_build/default] first,
    then the others in name order), named [m.cmt] or [LIB__M.cmt] for a wrapped
    library, and [.cmti] for an interface. A source Dune copies into a build
    context ([(copy_files ...)], a [(select ...)] branch) is compiled from that
    copy, whose leading [# 1 "path"] directive names the source it came from.
    Nothing here reads a typed tree: whether the artefact still describes its
    source is the reader's answer. *)

val cmt : ?root:Fpath.t -> Fpath.t -> (Fpath.t * Fpath.t) option
(** [cmt ?root file] is the Dune root the lookup ran under and the [.cmt] file
    ([.cmti] for a [.mli]) Dune wrote for [file], found in [file]'s directory of
    each build context below [root] and then in its ancestors up to the
    context's root. A [file] already inside a build context is looked up beside
    itself. When [root] is absent, or [file] lies outside it, the lookup runs
    under [file]'s enclosing Dune root. [None] when no build wrote one. *)

val build_context : root:Fpath.t -> Fpath.t -> Fpath.t option
(** [build_context ~root artefact] is the build context below [root] that
    [artefact] is in, such as [root/_build/default], and [None] when it is in
    none. *)

val names : root:Fpath.t -> file:Fpath.t -> Fpath.t -> bool
(** [names ~root ~file path] is [true] when [path], as a compiler recorded it,
    is [file]: an absolute [path] as it is, a relative one against [root] or one
    of its ancestors, since the compiler records paths relative to the Dune
    workspace, which may enclose [root]. *)

val object_units :
  root:Fpath.t ->
  sources:Fpath.t list ->
  Fpath.t ->
  (Fpath.t list, Fact.unusable) result
(** [object_units ~root ~sources dir] is every [.cmt] and [.cmti] file of the
    Dune object directory [dir], spelled under [root] as a source directory is
    ([test/.test.eobjs]), in the first build context that has it: the units of
    the stanza whose source files are [sources], of the modules Dune copies or
    generates into it as well as of [sources]. {!Fact.Absent} when no build
    context has [dir], or when it holds no unit for one of [sources]: a [.mli]
    needs a [.cmti] file of its module, any other source a [.cmt] file. *)

val catalogue_units : root:Fpath.t -> Fpath.t -> Fpath.t Seq.t
(** [catalogue_units ~root file] is the [.cmt] files that may compile [file] as
    a module of a catalogue, in the order a lookup tries them: in each build
    context below [root], those of the object directories of [file]'s directory,
    then of its ancestors up to the context's root, each directory's in name
    order. *)

type copy = {
  root : Fpath.t;  (** The build context the copy is in. *)
  source : Fpath.t;  (** The copy, whose digest the compiler recorded. *)
  cmt : Fpath.t;  (** The [.cmt] or [.cmti] file compiled from it. *)
}
(** A source Dune materialised inside a build context, and its typed tree. *)

val copies : source:Fpath.t -> root:Fpath.t -> Fpath.t -> copy list
(** [copies ~source ~root file] is every copy of [source] materialised at [file]
    in the build contexts below [root] that Dune compiled. [file] is the
    destination under [root], as a [(copy_files# ...)] stanza or a
    [(select ...)] target spells it, and need not exist in the source tree. A
    copy whose leading directive names another file than [source] is left out:
    every branch of a select is materialised at one target, and only the one the
    build picked is what the copy holds. *)

val selected_sources : root:Fpath.t -> Fpath.t -> Fpath.t list
(** [selected_sources ~root file] is the sources named by the leading directives
    of [file]'s copies in the build contexts below [root], sorted and without
    duplicates: the branches a Dune select materialises at [file]. *)

val holds_other : source:Fpath.t -> root:Fpath.t -> Fpath.t -> bool
(** [holds_other ~source ~root file] is [true] when a build context below [root]
    holds a copy at [file] and every such copy's leading directive names another
    file than [source]: the build picked another branch of the select whose
    target [file] is. [false] where no context holds a copy at [file]. *)
