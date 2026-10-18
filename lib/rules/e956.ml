type payload = { stanza : string; library : string }

let pp ppf { stanza; library } =
  Fmt.pf ppf
    "%s is linked by stanza %s but never imported: no compilation unit of %s \
     appears in the stanza's .cmt imports. Remove it from (libraries ...)."
    library stanza library

module String_set = Set.Make (String)

(* Union of the imports of every unit in [files]; [None] when any unit's
   artefact is missing, no longer describes its source, or is the truncated one
   the compiler leaves when the unit does not compile -- the stanza is skipped,
   not judged. Deciding a dependency is dead from an artefact built before the
   import was written, or from one that stops at the line the compiler gave up
   on, would have this rule recommend removing a library the code goes on to
   call. The imports are read through [ctx], whose reader shares the
   backend's [.cmt] cache with the typed-tree reads. *)
let stanza_imports ctx files =
  List.fold_left
    (fun acc file ->
      match acc with
      | None -> None
      | Some set -> (
          match Context.imports ctx file with
          | Error _ -> None
          | Ok units ->
              Some
                (List.fold_left (fun set u -> String_set.add u set) set units)))
    (Some String_set.empty) files

(* One buildable stanza with a [(libraries ...)] field, whatever its kind. *)
type stanza = {
  name : string;
  dune : Fpath.t;
  files : Fpath.t list;
  libs : string list;
  links_all : bool;
  stubs : bool;
}

let library_stanzas pkg =
  Project_index.package_libraries pkg
  |> List.filter_map (fun lib ->
      match Project_index.Library.source_dir lib with
      | None -> None
      | Some dir ->
          if Project_index.Library.gated lib then None
          else
            (* A [(re_export X)] entry exposes X to this library's own
               dependents; an umbrella library never imports it. *)
            let re_exports = Project_index.Library.re_exports lib in
            Some
              {
                name = Project_index.Library.local_name lib;
                dune = Fpath.(dir / "dune");
                files = Project_index.Library.files lib;
                libs =
                  Project_index.Library.deps lib
                  |> List.filter (fun l -> not (List.mem l re_exports));
                links_all = Project_index.Library.links_all lib;
                stubs = Project_index.Library.has_foreign_stubs lib;
              })

(* [(executables (names a b))] records one source_stanza per name over the
   same directory, files and libraries; judge that stanza once. *)
let source_stanzas pkg =
  Project_index.Package.executable_stanzas pkg
  @ Project_index.Package.test_stanzas pkg
  |> List.filter (fun (s : Project_index.source_stanza) ->
      s.enabled && not s.gated)
  |> List.fold_left
       (fun (seen, acc) (s : Project_index.source_stanza) ->
         let key = (s.dir, s.files, s.libraries) in
         if List.mem key seen then (seen, acc)
         else
           ( key :: seen,
             {
               name = s.name;
               dune = Fpath.(s.dir / "dune");
               files = s.files;
               libs = s.libraries;
               links_all = s.links_all;
               stubs = s.has_foreign_stubs;
             }
             :: acc ))
       ([], [])
  |> snd |> List.rev

let code = "E956"

type usage = Used | Unused | Unknown

let combine_usage a b =
  match (a, b) with
  | Used, _ | _, Used -> Used
  | Unknown, _ | _, Unknown -> Unknown
  | Unused, Unused -> Unused

let library_usage ~imports ~stubs_stanza lib =
  if
    Project_index.Library.is_virtual_implementation lib
    || Project_index.Library.linked_whole lib
    || (stubs_stanza && Project_index.Library.has_foreign_stubs lib)
  then Used
  else
    let units = Project_index.Library.unit_names lib in
    if List.exists (fun unit -> String_set.mem unit imports) units then Used
    else if units = [] then Unknown
    else Unused

(* Resolve each export in its provider's visibility context. Ordinary library
   dependencies do not expose their units to the provider's consumers. *)
let dependency_usage ~note ~pkg ~imports ~stubs_stanza name =
  let visited = Hashtbl.create 16 in
  let rec visit pkg name =
    if Dep_deps.is_builtin name then Used
    else
      match Project_index.library_used_by pkg name with
      | None ->
          Dep_deps.note_unresolved ~note ~package:pkg ~what:`Library name;
          Unknown
      | Some lib ->
          let owner = Project_index.Library.package lib in
          let key =
            (Project_index.Package.name owner, Project_index.Library.name lib)
          in
          if Hashtbl.mem visited key then Unused
          else (
            Hashtbl.add visited key ();
            exports owner
              (library_usage ~imports ~stubs_stanza lib)
              (Project_index.Library.re_exports lib))
  and exports pkg usage = function
    | [] -> usage
    | exported :: rest -> (
        match usage with
        | Used -> Used
        | Unused | Unknown ->
            exports pkg (combine_usage usage (visit pkg exported)) rest)
  in
  visit pkg name

let dead_dep ~note ~pkg ~imports ~stubs_stanza name =
  match dependency_usage ~note ~pkg ~imports ~stubs_stanza name with
  | Used | Unknown -> None
  | Unused -> Some name

let check_stanza ~note ctx ~resolve_pkg s =
  if s.links_all || s.files = [] then []
  else
    match stanza_imports ctx (List.map (Context.resolve ctx) s.files) with
    | None -> []
    | Some imports ->
        s.libs
        |> List.filter_map
             (dead_dep ~note ~pkg:resolve_pkg ~imports ~stubs_stanza:s.stubs)
        |> List.map (fun library ->
            let loc = Loc.in_file (Loc.current_dir_relative s.dune) in
            Issue.v ~loc { stanza = s.name; library })

(* THE STANZAS ARE THE RUN'S, THE LIBRARY NAMES ARE THE TREE'S.

   "Is this linked entry dead" is a question about the provider: the units the
   linker names for that library, which the compiler records in no consumer
   artefact. Asked of an index scoped to the files the run was given, a provider
   outside that scope resolves from the provider census by name alone and
   carries no units, so [unit_names] answers [] -- the same answer an unknown
   library gives -- and the entry reads as not dead. The two scopes then
   disagree about one stanza. Resolving the entries against the project's own
   index makes the narrower scope answer for the stanzas it was given; which
   stanzas are judged is the run's: those that compile one of its files. *)
let enumerate ctx =
  let index = Context.index ctx in
  let resolution_index = Context.whole_project_index ctx in
  Project_index.source_package_list index
  |> List.concat_map (fun pkg ->
      let resolve_pkg =
        match
          Project_index.package resolution_index
            (Project_index.Package.name pkg)
        with
        | Some p -> p
        | None -> pkg
      in
      library_stanzas pkg @ source_stanzas pkg
      |> List.map (fun s ->
          (resolve_pkg, s, List.map (Context.resolve ctx) (s.dune :: s.files))))

let check ctx (resolve_pkg, s, _) =
  let note = Dep_deps.resolution_note ctx ~rule:code in
  check_stanza ~note ctx ~resolve_pkg s

let rule =
  Rule.v ~code ~title:"Dead library dependency"
    ~hint:
      "A stanza's [(libraries ...)] entry is dead when no compilation unit of \
       that library or its reachable re-exports appears in the imports the \
       compiler recorded in the stanza's [.cmt] files. Imports are matched by \
       object name (an internal [wire.ml] of library [spy] is [Spy__Wire], \
       never [Wire]), so doc comments and source-basename collisions cannot \
       mask a dead entry. Remove the entry or use the library. [(re_export \
       ...)] entries, stanzas with [-linkall], libraries built with [-linkall] \
       in their [(library_flags ...)], C-shipping libraries under \
       [(foreign_stubs ...)] stanzas, virtual-library implementations, and \
       stanzas with missing, stale or partial artefacts (the truncated ones a \
       failed compilation leaves) are not flagged."
    ~category:Rule.Project_structure ~examples:[] ~pp
    (Project_files { enumerate; files = (fun (_, _, files) -> files); check })
