(** Shared helpers for the dep-declaration rules (E941..E944, E961, E962, E965):
    predicates over library / package names that say "treat this as
    out-of-scope". *)

module String_set = Set.Make (String)

(** Top-level libraries shipped by the OCaml distribution -- no opam dep
    required to use them. *)
let ocaml_builtins = String_set.of_list Opam.Package.ocaml_builtins

(** Build-time tools rather than runtime libraries: the OCaml compiler, the dune
    build system, and the [js_of_ocaml] binary used to compile bytecode to
    JavaScript. These do show up in [depends:] for real builds, but the
    dep-declaration rules don't flag them as "missing runtime deps" because dune
    resolves them as tools rather than as [(libraries ...)] entries. *)
let build_tools =
  String_set.of_list
    [
      "ocaml";
      "dune";
      "dune-configurator";
      "js_of_ocaml";
      "js_of_ocaml-compiler";
    ]

(** [conf-*] packages wrap system libraries (e.g. [conf-libssl]); they aren't
    OCaml libraries and don't show up in [(libraries ...)]. *)
let is_conf_pkg name = String.starts_with ~prefix:"conf-" name

let top_namespace name =
  match String.index_opt name '.' with
  | Some i -> String.sub name 0 i
  | None -> name

(** [is_builtin lib] is [true] if [lib] (or its top namespace) is an OCaml
    distribution library: [unix], [str], [threads.posix], etc. *)
let is_builtin lib = String_set.mem (top_namespace lib) ocaml_builtins

(* [%{bin:NAME}] and [%{exe:PATH.exe}] reach the dep rules as one set of names,
   and two spellings say the name is a target this project builds rather than a
   binary some package installs. A name carrying a path separator came from
   [%{exe:...}]: it points at a build target by path, and a [(public_name ...)]
   never contains one. A [.exe] suffix says the same for the same-directory
   spelling, [%{exe:fuzz.exe}], which carries no separator to be recognised by:
   a [(public_name ...)] never ends in [.exe] either, so a name that does is
   this project's own target however it was spelled. Neither is a dependency
   candidate, so "the index names no package providing it" is an answer for
   such a name however narrow this run's scan was. *)
let is_project_target bin =
  String.contains bin '/' || Filename.check_suffix bin ".exe"

(** [own_libs pkg] is the set of libraries declared by [pkg] itself -- a package
    never needs to declare a dep on itself. *)
let own_libs pkg = String_set.of_list (Project_index.Package.library_names pkg)

(** [test_only_libs pkg] is the set of libraries declared by [pkg] whose only
    references in the source tree are from [(test ...)] / [(tests ...)] stanzas
    -- test helpers whose [(libraries ...)] deps belong in [:with-test], not the
    runtime [depends:]. *)
let test_only_libs pkg =
  String_set.of_list (Project_index.Package.test_only_library_names pkg)

(** [opam_loc pkg] is a [Merlin.Location.t] pointing at line 1 column 0 of
    [pkg]'s [.opam] file. Falls back to a bare relative [<pkg>.opam] when the
    index has no source directory for the package. *)
let opam_loc pkg =
  match Project_index.Package.opam_path pkg with
  | Some path -> Loc.in_file (Loc.current_dir_relative path)
  | None -> Loc.in_file (Fpath.v (Project_index.Package.name pkg ^ ".opam"))

(** [resolution_note ctx ~rule] is what a dep rule calls when the index answers
    "no package provides this name". Over a whole-project index that is an
    answer -- every in-tree package was read, and a name from outside would have
    to come from the switch, which is scanned for exactly the names the sources
    reference -- so the note is dropped and the rule's silence means what it
    says. Over a narrowed index it is not an answer: the provider may sit in a
    directory this run never scanned, and the rule reads that the same way it
    reads "the declaration is fine", both being the empty list. So there it is
    recorded under [rule] and the run counts it apart from the findings. *)
let resolution_note ctx ~rule =
  if Context.index_is_partial ctx then Context.cannot_evaluate ctx ~rule
  else fun (_ : string) -> ()

(** [note_unresolved ~note ~package ~what name] hands [note] the sentence for
    one such name -- but only when the name is genuinely undecided, which is the
    case exactly when a package this run did not scan could be the one providing
    it. Otherwise the empty lookup is an answer, the same answer a whole-tree
    run gives, and the rule's silence means what it says. The sentence reaches
    the user through [--json]; the text summary counts the rule. *)
let note_unresolved ~note ~package ~what name =
  let index = Project_index.Package.index package in
  if Project_index.provider_left_unscanned index what name then
    Fmt.kstr note "no package provides %s %s, used by %s"
      (match what with `Library -> "library" | `Binary -> "binary")
      name
      (Project_index.Package.name package)

module P = Project_index.Package

let is_base_marker name = String.starts_with ~prefix:"base-" name

let base_markers libraries =
  List.filter_map
    (fun library ->
      match top_namespace library with
      | ("unix" | "threads" | "bigarray") as top -> Some ("base-" ^ top)
      | _ -> None)
    libraries
  |> String_set.of_list

let provides_libraries package name =
  match Project_index.package (P.index package) name with
  | None -> false
  | Some dep_pkg -> Project_index.package_libraries dep_pkg <> []

let closed_runtime_library_uses package =
  let index = P.index package in
  let libs = Project_index.package_libraries package in
  let name = Project_index.Library.name in
  let own_names = List.rev_map name libs |> String_set.of_list in
  let deps_by_name =
    let tbl = Hashtbl.create 32 in
    List.iter
      (fun lib ->
        Hashtbl.replace tbl (name lib) (Project_index.Library.deps lib))
      libs;
    fun n -> match Hashtbl.find_opt tbl n with None -> [] | Some xs -> xs
  in
  (* A private (package-less) library reached through this package's stanzas --
     even one whose source lives under another package's directory -- is
     compiled into this package's binary, so its [(libraries ...)] are direct
     runtime deps of this package and must be followed. A public library
     resolves to its own opam package, which carries those deps transitively, so
     the closure stops there. *)
  let private_lib_deps n =
    match Project_index.libraries_of_name index n with
    | lib :: _ when Project_index.Library.public_name lib = None ->
        Project_index.Library.deps lib
    | _ -> []
  in
  let uses = P.runtime_library_uses package in
  let reachable = ref String_set.empty in
  let rec visit n =
    if String_set.mem n !reachable then ()
    else begin
      reachable := String_set.add n !reachable;
      if String_set.mem n own_names then List.iter visit (deps_by_name n)
      else List.iter visit (private_lib_deps n)
    end
  in
  List.iter visit uses;
  String_set.elements !reachable

let bin_use_packages package =
  P.bin_uses package
  |> List.filter (fun bin -> not (is_project_target bin))
  |> List.filter_map (Project_index.package_of_binary (P.index package))
  |> List.fold_left (fun acc p -> String_set.add p acc) String_set.empty

let reaches package ~target =
  let index = P.index package in
  let rec visit seen name =
    if String_set.mem name seen then seen
    else
      match Project_index.package index name with
      | Some p when Option.is_some (P.source_dir p) ->
          List.fold_left visit (String_set.add name seen)
            (P.depends p @ P.build_depends p)
      | _ -> seen
  in
  let seen =
    List.fold_left visit String_set.empty
      (P.depends package @ P.build_depends package)
  in
  String_set.mem target seen

(* A package's findings answer for every file its index entry was read from,
   so each is noted as the rule's read: a change to any of them has the rule
   read again. *)
let run_per_package ctx ~rule ~check_package =
  List.concat_map
    (fun pkg ->
      List.iter
        (fun f -> Context.note_read ctx ~rule (Context.resolve ctx f))
        (P.inputs pkg);
      let loc = opam_loc pkg in
      check_package pkg |> List.map (fun p -> Issue.v ~loc p))
    (Project_index.source_package_list (Context.index ctx))
