(** Shared helpers for the dep-declaration rules (E941..E944, E961, E962, E965):
    predicates over library / package names that say "treat this as
    out-of-scope". *)

module String_set : Set.S with type elt = string

val build_tools : String_set.t
(** [build_tools] is the set of opam packages dune resolves as build tools
    rather than via [(libraries ...)] -- ocaml, dune, dune-configurator,
    js_of_ocaml, js_of_ocaml-compiler. The dep-declaration rules don't flag them
    as missing runtime deps even when absent from [depends:], nor as
    misclassified runtime deps just because their only consumer is a private
    executable. *)

val is_conf_pkg : string -> bool
(** [is_conf_pkg name] is [true] for [conf-*] packages -- system-library
    wrappers that don't expose OCaml libraries. *)

val is_builtin : string -> bool
(** [is_builtin lib] is [true] for libraries shipped with the OCaml distribution
    (unix, str, threads, etc.). *)

val is_project_target : string -> bool
(** [is_project_target name] is [true] when [name], drawn from
    {!Project_index.bin_uses}, is a target this project builds rather than a
    binary some opam package installs. [%{bin:NAME}] and [%{exe:PATH.exe}]
    arrive as one set of names, and two spellings mark the second: a path
    separator, which a [(public_name ...)] never contains, and a [.exe] suffix,
    which a [(public_name ...)] never ends in -- the only mark left on the
    same-directory spelling [%{exe:fuzz.exe}]. Such a name is not a dependency
    candidate, so "no package provides it" is an answer for it however narrow
    this run's scan was, and it is never handed to {!note_unresolved}. *)

val own_libs : Project_index.Package.t -> String_set.t
(** [own_libs pkg] is the set of libraries declared by [pkg]. *)

val test_only_libs : Project_index.Package.t -> String_set.t
(** [test_only_libs pkg] is the set of libraries declared by [pkg] whose only
    references in the source tree are from [(test ...)] / [(tests ...)] stanzas.
*)

val opam_loc : Project_index.Package.t -> Merlin.Location.t
(** [opam_loc pkg] is a [Merlin.Location.t] pointing at the start of [pkg]'s
    [.opam] file. *)

val resolution_note : Context.project -> rule:string -> string -> unit
(** [resolution_note ctx ~rule question] is the sink a dep rule hands its
    unresolved names to, partially applied to the calling rule's code. Over a
    whole-project index it discards them: every in-tree package was read, so "no
    package provides this name" is an answer. Over a narrowed one
    ({!Context.index_is_partial}) it records them through
    {!Context.cannot_evaluate}, because there the same lookup cannot tell a name
    nothing provides from one whose provider this run never scanned. *)

val note_unresolved :
  note:(string -> unit) ->
  package:Project_index.Package.t ->
  what:[ `Library | `Binary ] ->
  string ->
  unit
(** [note_unresolved ~note ~package ~what name] hands [note] one sentence -- no
    package provides [name], and [package] uses it -- when, and only when, the
    index says a package this run left unscanned could be the one providing it
    ({!Project_index.provider_left_unscanned}). The lookup answers "nothing
    provides it" both when nothing does and when this run never read whatever
    does; that test is what tells the two apart, so a name it clears is one the
    rule has decided rather than one it gave up on. Pass
    {!Context.cannot_evaluate} partially applied to the calling rule's code. *)

val is_base_marker : string -> bool
(** [is_base_marker name] is [true] for the [base-*] packages opam installs with
    every compiler ([base-unix], [base-threads], ...): virtual markers that
    provide no library of their own. *)

val base_markers : string list -> String_set.t
(** [base_markers libraries] is the set of markers [libraries] justify:
    [base-unix] when one of them is [unix] or below it, and likewise
    [base-threads] and [base-bigarray]. A declared marker is used exactly when a
    stanza links its library. *)

val provides_libraries : Project_index.Package.t -> string -> bool
(** [provides_libraries pkg name] is [true] when the index of [pkg] knows a
    package [name] that provides at least one library. A package that provides
    only binaries is run by name from rules and cram tests that need not say so,
    so a rule reporting a dependency nothing uses leaves it alone. *)

val closed_runtime_library_uses : Project_index.Package.t -> string list
(** [closed_runtime_library_uses pkg] is every library [pkg]'s runtime stanzas
    name ({!Project_index.Package.runtime_library_uses}), closed over the
    [(libraries ...)] of [pkg]'s own libraries and of each private library they
    reach, whichever package's directory holds it: a private library is compiled
    into [pkg]'s artefacts, while a public one carries its own dependencies. *)

val bin_use_packages : Project_index.Package.t -> String_set.t
(** [bin_use_packages pkg] is the set of packages providing a binary [pkg]'s
    dune files run as [%{bin:NAME}]. A tool runs at build or test time and is
    never linked, so such a package is a test-scope use of [pkg]. *)

val reaches : Project_index.Package.t -> target:string -> bool
(** [reaches pkg ~target] is [true] when [target] is among the source packages
    [pkg]'s runtime and [{build}] depends reach, transitively: the packages
    [opam install pkg] installs first. A package the index did not scan is not
    followed. *)

val run_per_package :
  Context.project ->
  rule:string ->
  check_package:(Project_index.Package.t -> 'a list) ->
  'a Issue.t list
(** [run_per_package ctx ~rule ~check_package] applies [check_package] to every
    {!Project_index.source_package_list} of [ctx]'s index, attaches an
    {!opam_loc} to each payload, and concatenates the results. It notes each of
    a package's {!Project_index.Package.inputs} as read by [rule]
    ({!Context.note_read}): its findings change with any of them. *)
