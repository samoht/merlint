type payload = {
  expected_module : string;
  unscanned : string list;
      (** Library sources whose [.cmt]/[.cmti] no longer describes them, sorted.
          Empty when the reference scan read every source of the libraries the
          test links, which is what makes an absence a fact rather than a guess.
      *)
}

let log_src = Logs.Src.create "merlint.rules.e610" ~doc:"E610 rule diagnostics"

module Log = (val Logs.src_log log_src : Logs.LOG)
module String_set = Set.Make (String)

(** Find "test/" in path, handling both absolute (/test/) and relative (test/)
    paths. Returns the index after "test/" if found. *)
let test_prefix path =
  match Re.exec_opt Re.(compile (str "/test/")) path with
  | Some g -> Some (Re.Group.start g 0 + 6)
  | None -> if String.starts_with ~prefix:"test/" path then Some 5 else None

(** Find "lib/" in path, handling both absolute (/lib/) and relative (lib/)
    paths. Returns the index after "lib/" if found. *)
let lib_prefix path =
  match Re.exec_opt Re.(compile (str "/lib/")) path with
  | Some g -> Some (Re.Group.start g 0 + 5)
  | None -> if String.starts_with ~prefix:"lib/" path then Some 4 else None

(** Extract the relative path from test/ directory. e.g., "test/foo/test_x.ml"
    -> "foo/x.ml" "test/test_x.ml" -> "x.ml" *)
let expected_lib_path test_file =
  let path = Fpath.to_string test_file in
  (* Find "test/" in the path and extract what comes after *)
  match test_prefix path with
  | Some idx ->
      let after_test =
        Fpath.v (String.sub path idx (String.length path - idx))
      in
      (* Replace test_x.ml with x.ml *)
      let basename = Fpath.basename after_test in
      if String.starts_with ~prefix:"test_" basename then
        let lib_basename = String.sub basename 5 (String.length basename - 5) in
        Some Fpath.(to_string (normalize (parent after_test / lib_basename)))
      else None
  | None ->
      (* Fallback: just use basename *)
      let basename = Fpath.(test_file |> rem_ext |> basename) in
      if String.starts_with ~prefix:"test_" basename then
        Some (String.sub basename 5 (String.length basename - 5) ^ ".ml")
      else None

(* THE INDEX THIS RULE READS IS THE PROJECT'S, NOT THE RUN'S.

   "Does any package provide the library module this test names" is a question
   about the tree. Asked of an index scoped to the files the run was asked
   about, a package next door is never walked and every module it provides
   reads as a module nobody provides -- so a test whose library module lives in
   a SIBLING package was reported as having no library module at all, and the
   finding was about the scope the question was asked in. The analysis set is
   untouched: what this rule REPORTS on is still the run's own files. *)
let index ctx = Context.whole_project_index ctx

let library_module_path ctx file =
  let file = Context.resolve ctx file in
  let rel_file = Fpath.v (Context.project_relative_path ctx file) in
  (* [.mll] (ocamllex) and [.mly] (ocamlyacc/menhir) generate a [.ml] module of
     the same name at build time, so they provide the library module a test
     exercises just as a [.ml] source does. Normalise them to [.ml] so the
     test<->module pairing matches. *)
  let provides_module =
    Fpath.has_ext ".ml" rel_file
    || Fpath.has_ext ".mll" rel_file
    || Fpath.has_ext ".mly" rel_file
  in
  if not provides_module then None
  else
    let rel_file = Fpath.set_ext ".ml" rel_file in
    let path = Fpath.to_string rel_file in
    match lib_prefix path with
    | Some idx ->
        let result = String.sub path idx (String.length path - idx) in
        Log.debug (fun m -> m "E610: lib path %s -> %s" path result);
        Some result
    | None ->
        Log.debug (fun m -> m "E610: lib path %s (no lib/ prefix)" path);
        Some path

let library_module_paths ctx libraries =
  List.concat_map
    (fun lib ->
      List.filter_map (library_module_path ctx)
        (Project_index.Library.files lib))
    libraries

let library_source_files ctx libraries =
  List.concat_map
    (fun lib ->
      List.filter_map
        (fun file ->
          if Fpath.has_ext ".ml" file || Fpath.has_ext ".mli" file then
            Some (Context.resolve ctx file)
          else None)
        (Project_index.Library.files lib))
    libraries

type env = {
  library_module_paths : string list;
  production_units : String_set.t;
      (** Exact object names of production libraries this test can exercise. *)
  referenced_modules : String_set.t;
  unscanned : string list;
      (** The library sources the reference scan could not read. *)
  provided_basenames : String_set.t;
      (** Lower-cased [<module>.ml] basenames of the modules the test's own
          declared libraries provide. A test in a non-mirroring directory (an
          imported [legacy/] suite) or one for a library's namesake wrapper
          module -- which nothing references by name -- still has a real library
          module behind it; "Test Without Library" must not fire then. *)
}

type work = { env : env; file : Project_index.Path.t; rel_file : Fpath.t }

let module_path_matches ~expected_path lib_path =
  let expected_lc = String.lowercase_ascii expected_path in
  let expected_dir = String.lowercase_ascii (Filename.dirname expected_path) in
  let expected_base =
    String.lowercase_ascii (Filename.basename expected_path)
  in
  let lib_lc = String.lowercase_ascii lib_path in
  let lib_base = String.lowercase_ascii (Filename.basename lib_path) in
  lib_lc = expected_lc
  || lib_base = expected_base
     && (expected_dir = "."
        || String.starts_with ~prefix:(expected_dir ^ "/") lib_lc
        || (expected_dir = "" && lib_lc = lib_base)
        || Astring.String.is_infix
             ~affix:("/" ^ expected_dir ^ "/" ^ expected_base)
             lib_lc
        (* A flat library module (no subdirectory) matches a same-named test
           however deep its directory: a sub-library whose test executable
           needs extra deps lives in test/<x>/ while the module stays at lib
           root. *)
        || lib_lc = lib_base)

let missing_library_issue ~unscanned file expected_path =
  let loc =
    Merlin.Location.v
      ~file:(Project_index.Path.to_string file)
      ~start_line:1 ~start_col:0 ~end_line:1 ~end_col:0
  in
  Issue.v ~loc { expected_module = expected_path; unscanned }

type scan = { names : String_set.t; unread : string list }

(* A source no artefact is expected for -- a platform- or config-gated stanza
   the host does not build, an mdx prelude dune compiles no unit for -- is
   legitimately unreadable here and names no defect the user can act on. *)
let artefact_free_source ctx =
  let norm path = Fpath.(v path |> normalize |> to_string) in
  let artefact_free =
    Project_index.artefact_free_source_files (index ctx)
    |> List.map (fun p -> norm (Fpath.to_string p))
    |> String_set.of_list
  in
  fun path ->
    String_set.mem (norm (Project_index.Path.to_string path)) artefact_free

(* The reference scan is the only artefact-backed evidence this rule holds: a
   module defined inside another compilation unit is named nowhere but that
   unit's typedtree. A library source whose [.cmt] no longer describes it
   withholds the references it carries, so an absence read off the remainder is
   a guess. Record those sources and let the finding say which reading it is. *)
let scan_library_file ctx ~artefact_free acc path =
  if
    not
      (Project_index.Path.has_ext ".ml" path
      || Project_index.Path.has_ext ".mli" path)
  then acc
  else
    let unread () =
      if artefact_free path then acc
      else
        {
          acc with
          unread = Context.project_relative_path ctx path :: acc.unread;
        }
    in
    match
      let view = Context.file_view ctx path in
      if File_view.is_resolved view then
        Some (File_view.referenced_module_names view)
      else None
    with
    | exception Context.Analysis_error _ -> unread ()
    | None -> unread ()
    | Some names ->
        {
          acc with
          names =
            List.fold_left
              (fun acc name -> String_set.add name acc)
              acc.names names;
        }

(* Each source is read in a job of its own, so its typed tree goes once its
   names are taken: the scan holds one tree, not one per library source. *)
let scan_libraries ctx library_source_files =
  let artefact_free = artefact_free_source ctx in
  let scan =
    List.fold_left
      (fun acc path ->
        Context.job ctx (fun () ->
            scan_library_file ctx ~artefact_free acc path))
      { names = String_set.empty; unread = [] }
      library_source_files
  in
  { scan with unread = List.sort_uniq String.compare scan.unread }

(* Whether the index alone answers for the test at [rel_file]: its library
   module is a file of some library, or one its stanza's own libraries
   provide. Only a test the index does not settle sends the rule to the
   reference scan, so this is also what decides whether the scan is made. *)
let settled_by_index ~library_module_paths ~provided_basenames rel_file =
  match expected_lib_path rel_file with
  | None -> true
  | Some expected_path ->
      List.exists (module_path_matches ~expected_path) library_module_paths
      || String_set.mem
           (String.lowercase_ascii (Filename.basename expected_path))
           provided_basenames

let check_test_file ~library_module_paths ~referenced_modules ~unscanned
    ~provided_basenames ~file ~rel_file =
  let test_module = Fpath.(rel_file |> rem_ext |> basename) in
  if
    (not (Fpath.has_ext ".ml" rel_file))
    || (not (String.starts_with ~prefix:"test_" test_module))
    || File.is_in_examples (Fpath.to_string rel_file)
  then None
  else
    match expected_lib_path rel_file with
    | None -> None
    | Some expected_path ->
        Log.debug (fun m ->
            m "E610: test %a expects lib %s" Project_index.Path.pp file
              expected_path);
        let settled =
          settled_by_index ~library_module_paths ~provided_basenames rel_file
        in
        let module_name =
          Filename.remove_extension (Filename.basename expected_path)
        in
        let cap_name = String.capitalize_ascii module_name in
        let referenced =
          (not settled) && String_set.mem cap_name referenced_modules
        in
        Log.debug (fun m ->
            m "E610: settled=%b referenced=%b" settled referenced);
        if settled || referenced then None
        else Some (missing_library_issue ~unscanned file expected_path)

(* Lower-cased [<module>.ml] basenames provided by [stanza]'s own declared
   libraries -- the modules a test in this stanza is entitled to exercise even
   when the source directory does not mirror the test directory. *)
let stanza_provided_basenames ctx (stanza : Project_index.source_stanza) =
  let index = index ctx in
  stanza.libraries
  |> List.concat_map (Project_index.libraries_of_name index)
  |> List.concat_map Project_index.Library.files
  |> List.filter_map (fun f ->
      let s = Fpath.to_string f in
      if
        Filename.check_suffix s ".ml"
        || Filename.check_suffix s ".mli"
        || Filename.check_suffix s ".mll"
        || Filename.check_suffix s ".mly"
      then
        Some
          (String.lowercase_ascii
             (Filename.remove_extension (Filename.basename s))
          ^ ".ml")
      else None)
  |> String_set.of_list

(* The libraries [stanzas] expose to their tests: those they name and those
   these re-export, each once, as dune puts them in scope. A module one of
   them names is one a test of theirs can exercise; a library it reaches
   only through another's implementation is not in its scope. *)
let linked_libraries ctx (stanzas : Project_index.source_stanza list) =
  let index = index ctx in
  let key lib =
    Project_index.Package.name (Project_index.Library.package lib)
    ^ "/"
    ^ Project_index.Library.name lib
  in
  let re_exported lib =
    let exported = Project_index.Library.re_exports lib in
    List.filter
      (fun dep ->
        List.mem (Project_index.Library.name dep) exported
        || List.exists
             (fun name -> Project_index.Library.public_name dep = Some name)
             exported)
      (Project_index.Library.dep_libraries lib)
  in
  let rec go seen acc = function
    | [] -> List.rev acc
    | lib :: rest when String_set.mem (key lib) seen -> go seen acc rest
    | lib :: rest ->
        go (String_set.add (key lib) seen) (lib :: acc) (re_exported lib @ rest)
  in
  go String_set.empty []
    (List.concat_map
       (fun (stanza : Project_index.source_stanza) ->
         List.concat_map
           (Project_index.libraries_of_name index)
           stanza.libraries)
       stanzas)

(* The test files of [stanza] this run is about. *)
let stanza_units ctx (stanza : Project_index.source_stanza) =
  stanza.files
  |> List.filter_map (fun file ->
      let file = Context.resolve ctx file in
      let rel_file = Fpath.v (Context.project_relative_path ctx file) in
      let path = Fpath.to_string rel_file in
      if
        ctx.Context.in_analyze_set file
        && File_kind.is_ml path
        && String.starts_with ~prefix:"test_"
             Fpath.(rel_file |> rem_ext |> basename)
        && not (File.is_in_examples path)
      then Some (file, rel_file)
      else None)

(* The test stanzas with a unit in them, listed from the run's own index: a run
   with none has nothing to check, so it never asks for the project's index
   and reads no library source. *)
let units ctx =
  Context.test_stanzas ctx
  |> List.filter_map (fun stanza ->
      match stanza_units ctx stanza with
      | [] -> None
      | files -> Some (stanza, files))

(* A composed test's name describes a scenario, not a source module. Its
   compiler imports can instead prove that it reads production code. Resolve
   declared libraries in the package's visibility context and use the index's
   wrapped object names; source basenames would credit an unrelated [Engine].
   Test-only private helpers and libraries of another package do not establish
   that this package's production code is exercised. *)
let production_units ctx (stanza : Project_index.source_stanza) =
  match Project_index.package (index ctx) stanza.package with
  | None -> String_set.empty
  | Some pkg ->
      let helpers = Project_index.Package.test_only_library_names pkg in
      Project.Query.re_exports pkg stanza.libraries
      |> List.filter_map (fun (r : Project.Query.reference) -> r.library)
      |> List.filter (fun lib ->
          String.equal
            (Project_index.Package.name (Project_index.Library.package lib))
            stanza.package
          && (Option.is_some (Project_index.Library.public_name lib)
             || not (List.mem (Project_index.Library.name lib) helpers)))
      |> List.concat_map Project_index.Library.unit_names
      |> String_set.of_list

type plan = {
  library_module_paths : string list;
  stanzas :
    (String_set.t * String_set.t * (Project_index.Path.t * Fpath.t) list) list;
      (** Each stanza's provided basenames, production object names and tests.
      *)
  scanned : Project_index.Library.t list;
      (** The libraries the stanzas of the units the index does not settle link,
          whose sources the reference scan reads; empty when the index settles
          every unit. *)
}

(* What this run will do for E610, from the project's index and nothing
   read: [None] when it holds no unit, so the index is never asked. *)
let plan ctx =
  match units ctx with
  | [] -> None
  | units ->
      let libraries = Project.Query.source_libraries (index ctx) in
      let library_module_paths = library_module_paths ctx libraries in
      Log.debug (fun m ->
          m "E610: library_module_paths = %a"
            Fmt.(list ~sep:comma string)
            library_module_paths);
      let stanzas =
        List.map
          (fun (stanza, files) ->
            (stanza, stanza_provided_basenames ctx stanza, files))
          units
      in
      let unsettled (_, provided_basenames, files) =
        List.exists
          (fun (_, rel_file) ->
            not
              (settled_by_index ~library_module_paths ~provided_basenames
                 rel_file))
          files
      in
      let scanned =
        List.filter unsettled stanzas
        |> List.map (fun (stanza, _, _) -> stanza)
        |> linked_libraries ctx
      in
      Some
        {
          library_module_paths;
          stanzas =
            List.map
              (fun (s, p, files) -> (p, production_units ctx s, files))
              stanzas;
          scanned;
        }

let reads ctx =
  match plan ctx with
  | Some { scanned; _ } ->
      library_source_files ctx scanned |> List.map Project_index.Path.fpath
  | None -> []

let enumerate ctx =
  match plan ctx with
  | None -> []
  | Some { library_module_paths; stanzas; scanned } ->
      let scan = scan_libraries ctx (library_source_files ctx scanned) in
      Log.debug (fun m ->
          m "E610: unscanned = %a" Fmt.(list ~sep:comma string) scan.unread);
      stanzas
      |> List.concat_map (fun (provided_basenames, production_units, files) ->
          let env =
            {
              library_module_paths;
              production_units;
              referenced_modules = scan.names;
              unscanned = scan.unread;
              provided_basenames;
            }
          in
          List.map (fun (file, rel_file) -> { env; file; rel_file }) files)

let check_unit ctx { env; file; rel_file } =
  match
    check_test_file ~library_module_paths:env.library_module_paths
      ~referenced_modules:env.referenced_modules ~unscanned:env.unscanned
      ~provided_basenames:env.provided_basenames ~file ~rel_file
  with
  | None -> []
  | Some issue -> (
      match Context.imports ctx file with
      | Ok imports
        when List.exists
               (fun name -> String_set.mem name env.production_units)
               imports ->
          []
      | Ok _ | Error _ -> [ issue ])

let pp_unscanned ppf = function
  | [] -> ()
  | [ file ] -> Fmt.string ppf file
  | file :: rest ->
      Fmt.pf ppf "%s and %d more library source%s" file (List.length rest)
        (if List.compare_length_with rest 1 = 0 then "" else "s")

let pp ppf { expected_module; unscanned } =
  match unscanned with
  | [] ->
      Fmt.pf ppf
        "Test file exists but corresponding library module '%s' not found"
        expected_module
  | _ :: _ ->
      Fmt.pf ppf
        "Missing or stale .cmt/.cmti for %a, so library module '%s' is either \
         present and unread or genuinely absent. Run [dune build @check] \
         before merlint so the build artefacts are present and up to date."
        pp_unscanned unscanned expected_module

let rule =
  Rule.v ~code:"E610" ~title:"Test Without Library" ~category:Testing
    ~hint:
      "A test module must name an existing library module or import a linked \
       production unit of its package. Composed scenarios need no namesake \
       module; test-only helpers and unrelated imports do not prove production \
       coverage."
    ~examples:[] ~reads ~pp
    (Project_units { enumerate; check = check_unit })
