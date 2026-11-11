(** Context for rule checking - holds all parameters and data needed by rules *)

let src = Logs.Src.create "merlint.context" ~doc:"Context management"

module Log = (val Logs.src_log src : Logs.LOG)

exception Analysis_error = File_view.Analysis_error

let fail_analysis_error fmt = Fmt.kstr (fun s -> raise (Analysis_error s)) fmt

type 'a memo = { lock : Eio.Mutex.t; value : 'a Lazy.t }

let memo f = { lock = Eio.Mutex.create (); value = lazy (f ()) }

let force_memo memo =
  Eio.Mutex.lock memo.lock;
  Fun.protect
    ~finally:(fun () -> Eio.Mutex.unlock memo.lock)
    (fun () -> Lazy.force memo.value)

type unevaluated = {
  notes_lock : Eio.Mutex.t;
  mutable notes : (string * string) list;
}

let no_unevaluated () = { notes_lock = Eio.Mutex.create (); notes = [] }

type file = {
  filename : Project_index.Path.t;
  config : Config.t;
  project_root : Project_index.Path.t;
  analyze_set : Project_index.Path.t list;
  selected_file : Project_index.Path.t -> bool;
  project_index : Project_index.t option;
  view : File_view.t;
  content : string Lazy.t;
}

type project = {
  config : Config.t;
  project_root : Project_index.Path.t;
  analyze_set : Project_index.Path.t list;
  in_analyze_set : Project_index.Path.t -> bool;
  executable_modules : string list memo;
  lib_modules : string list memo;
  test_modules : string list memo;
  index : Project_index.t memo;
  whole_project_index : Project_index.t memo;
      (** The index over every package the source tree declares, whatever this
          run was asked about. A rule whose question is about the project rather
          than about the files reads this one. It is the same index as {!index}
          when the caller narrowed nothing, and is forced only by a rule that
          reads it. *)
  file_view_cache : Project_index.Path.t -> File_view.t;
  file_views : unit -> File_view.t list;
  released : released;
  file_content_cache : Project_index.Path.t -> string;
  imports_of :
    Project_index.Path.t -> (string list, Merlin.Cmt.Unusable.t) result;
  object_imports_of :
    sources:Project_index.Path.t list ->
    Project_index.Path.t ->
    (string list, Merlin.Cmt.Unusable.t) result;
  unevaluated : unevaluated;
  index_is_partial : bool;
  on_read : (rule:string -> Project_index.Path.t -> unit) option;
  named : Project_index.Path.t list;
  tracked : Project_index.Path.t list;
}

(* The files whose own rules are done, those whose own job is under way, and
   the views of finished files asked for outside any job since, to let go of at
   the next file's end. Guarded by [lock]. *)
and released = {
  lock : Mutex.t;
  finished : (string, unit) Hashtbl.t;
  running : (string, unit) Hashtbl.t;
  mutable late : File_view.t list;
}

let file ~analyze_set ~selected_file ~project_index ~filename ~config
    ~project_root ~load_content =
  {
    filename;
    config;
    project_root;
    analyze_set;
    selected_file;
    project_index;
    view =
      File_view.v
        ~filename:(Project_index.Path.to_string filename)
        ~content:(lazy (load_content ()))
        ~typedtree:(fun () -> Ok None)
        ();
    content = lazy (load_content ());
  }

let file_with_view ~analyze_set ~selected_file ~project_index ~filename ~config
    ~project_root ~view ~load_content =
  {
    filename;
    config;
    project_root;
    analyze_set;
    selected_file;
    project_index;
    view;
    content = lazy (load_content ());
  }

let default_load_content filename () =
  try In_channel.with_open_text filename In_channel.input_all
  with Sys_error msg ->
    fail_analysis_error "Failed to read file %s: %s" filename msg

let default_file_view filename =
  File_view.v ~filename ~content:(lazy "") ~typedtree:(fun () -> Ok None) ()

(* Memoise [make] keyed by file path. The lock guards only the cache table, not
   [make] itself: [make] reads (and parses) a file, and holding the lock across
   that I/O serialised every reader across the executor pool's domains. Two
   domains racing on the same fresh key may both run [make] -- wasteful but
   rare and harmless, since the result is value-equal. *)
let memoize_content make =
  let cache = Hashtbl.create 128 in
  let lock = Eio.Mutex.create () in
  let find key = Eio.Mutex.use_ro lock (fun () -> Hashtbl.find_opt cache key) in
  let store key v =
    Eio.Mutex.use_rw ~protect:false lock (fun () -> Hashtbl.replace cache key v)
  in
  fun filename ->
    let key = Project_index.Path.to_string filename in
    match find key with
    | Some content -> content
    | None ->
        let content = make filename in
        store key content;
        content

(* Memoise [make] keyed by file path, one view per path. A view loads its typed
   tree on first use, under its own lock, so two views of one path would each
   read it: a domain that loses the race to store a fresh key takes the
   winner's view and drops its own, which has read nothing yet. *)
let memoize_file_view make =
  let cache = Hashtbl.create 128 in
  let lock = Eio.Mutex.create () in
  let find key = Eio.Mutex.use_ro lock (fun () -> Hashtbl.find_opt cache key) in
  let store key v =
    Eio.Mutex.use_rw ~protect:false lock (fun () ->
        match Hashtbl.find_opt cache key with
        | Some winner -> winner
        | None ->
            Hashtbl.replace cache key v;
            v)
  in
  let views () =
    Eio.Mutex.use_ro lock (fun () ->
        Hashtbl.fold (fun _ view acc -> view :: acc) cache [])
  in
  ( (fun filename ->
      let key = Project_index.Path.to_string filename in
      match find key with
      | Some view -> view
      | None -> store key (make filename)),
    views )

let resolve (ctx : project) filename =
  Project_index.Path.under ~root:ctx.project_root (Fpath.to_string filename)

let resolve_file (ctx : file) filename =
  Project_index.Path.under ~root:ctx.project_root (Fpath.to_string filename)

let test_module_of_file f =
  if File_kind.is_ml f then
    let basename = Filename.basename f |> Filename.remove_extension in
    if String.starts_with ~prefix:"test_" basename || basename = "test" then begin
      Log.debug (fun m ->
          m "Context: Found test file %s -> module %s" f basename);
      Some basename
    end
    else None
  else None

let source_packages index = Project_index.source_package_list index

let source_libraries index =
  source_packages index |> List.concat_map Project_index.package_libraries

let ml_module_name file =
  let s = Fpath.to_string file in
  if File_kind.is_ml s then Some Fpath.(file |> rem_ext |> basename) else None

let discover_executable_modules ~index =
  source_packages index
  |> List.concat_map Project_index.Package.executable_modules
  |> List.sort_uniq String.compare

let discover_lib_modules ~index =
  let public_libs =
    source_libraries index
    |> List.filter (fun lib ->
        Option.is_some (Project_index.Library.public_name lib))
  in
  let lib_names = List.map Project_index.Library.local_name public_libs in
  let file_modules =
    public_libs
    |> List.concat_map Project_index.Library.files
    |> List.filter_map ml_module_name
  in
  lib_names @ file_modules |> List.sort_uniq String.compare

let discover_test_modules ~index =
  let dune_test_modules =
    source_packages index
    |> List.concat_map Project_index.Package.test_modules
    |> List.sort_uniq String.compare
  in
  let file_test_modules =
    Project_index.source_files index
    |> List.filter_map (fun fp -> test_module_of_file (Fpath.to_string fp))
  in
  let all_test_modules =
    dune_test_modules @ file_test_modules |> List.sort_uniq String.compare
  in
  Log.debug (fun m ->
      m "Context: Total test modules: %d (dune: %d, files: %d)"
        (List.length all_test_modules)
        (List.length dune_test_modules)
        (List.length file_test_modules));
  all_test_modules

let discover_executable_stanzas ~index =
  source_packages index
  |> List.concat_map Project_index.Package.executable_stanzas
  |> List.sort_uniq compare

let discover_test_stanzas ~index =
  source_packages index
  |> List.concat_map Project_index.Package.test_stanzas
  |> List.sort compare

(* The rule whose job the current fibre runs, bound by the engine around each
   rule's run on the domain that runs it. *)
let rule_key : string Eio.Fiber.key = Eio.Fiber.create_key ()
let as_rule code f = Eio.Fiber.with_binding rule_key code f

let project ?file_view ?file_content ?imports ?object_imports
    ?(index_is_partial = false) ?whole_project_index ?on_read ?(named = [])
    ?(tracked = []) ~config ~project_root ~analyze_set ~index () =
  let index_memo = memo (fun () -> Lazy.force index) in
  let whole_index_memo =
    match whole_project_index with
    | None -> index_memo
    | Some whole -> memo (fun () -> Lazy.force whole)
  in
  let analyze_set_tbl = Hashtbl.create (List.length analyze_set) in
  List.iter (fun file -> Hashtbl.replace analyze_set_tbl file ()) analyze_set;
  let in_analyze_set file = Hashtbl.mem analyze_set_tbl file in
  let file_view_cache, file_views =
    let make =
      Option.value file_view ~default:(fun filename ->
          default_file_view (Project_index.Path.to_string filename))
    in
    memoize_file_view make
  in
  let file_content_cache =
    memoize_content (fun filename ->
        match file_content with
        | Some make -> make filename
        | None ->
            default_load_content (Project_index.Path.to_string filename) ())
  in
  {
    config;
    project_root;
    analyze_set;
    in_analyze_set;
    executable_modules =
      memo (fun () ->
          discover_executable_modules ~index:(force_memo index_memo));
    lib_modules =
      memo (fun () -> discover_lib_modules ~index:(force_memo index_memo));
    test_modules =
      memo (fun () -> discover_test_modules ~index:(force_memo index_memo));
    index = index_memo;
    whole_project_index = whole_index_memo;
    file_view_cache;
    file_views;
    released =
      {
        lock = Mutex.create ();
        finished = Hashtbl.create 128;
        running = Hashtbl.create 32;
        late = [];
      };
    file_content_cache;
    imports_of =
      (match imports with
      | Some f -> f
      | None ->
          fun file ->
            Merlin.Cmt.imports
              ~root_dir:(Project_index.Path.to_string project_root)
              (Project_index.Path.to_string file));
    object_imports_of =
      (match object_imports with
      | Some f -> f
      | None ->
          fun ~sources dir ->
            Merlin.Cmt.object_imports
              ~root_dir:(Project_index.Path.to_string project_root)
              ~sources:(List.map Project_index.Path.to_string sources)
              (Project_index.Path.to_string dir));
    unevaluated = no_unevaluated ();
    index_is_partial;
    on_read;
    named;
    tracked;
  }

let index_is_partial ctx = ctx.index_is_partial
let whole_project_index ctx = force_memo ctx.whole_project_index

(* Project rules run concurrently on the executor pool, so the sink takes the
   lock for the append. It is taken per undecidable question, and a run that
   records one at all is a run already reporting less than it was asked for, so
   the contention is not on any path that matters. *)
let cannot_evaluate ctx ~rule question =
  let u = ctx.unevaluated in
  Eio.Mutex.use_rw ~protect:false u.notes_lock (fun () ->
      u.notes <- (rule, question) :: u.notes)

let unevaluated_questions ctx =
  let u = ctx.unevaluated in
  Eio.Mutex.use_ro u.notes_lock (fun () -> u.notes)
  |> List.sort_uniq (fun (r1, q1) (r2, q2) ->
      match String.compare r1 r2 with 0 -> String.compare q1 q2 | n -> n)

let index ctx = force_memo ctx.index
let view ctx = ctx.view
let content ctx = Lazy.force ctx.content
let values ctx = File_view.values ctx.view
let file_path ctx = ctx.filename
let filename ctx = Project_index.Path.to_string ctx.filename

let project_root_string (ctx : file) =
  Project_index.Path.to_string ctx.project_root

let project_relative_file (ctx : file) =
  Project_index.Path.relative_to ~root:ctx.project_root ctx.filename

let analyze_set ctx = ctx.analyze_set
let named ctx = ctx.named
let tracked ctx = ctx.tracked
let project_root ctx = ctx.project_root

let project_relative_path (ctx : project) path =
  Project_index.Path.relative_to ~root:ctx.project_root path

let executable_modules ctx = force_memo ctx.executable_modules
let lib_modules ctx = force_memo ctx.lib_modules
let test_modules ctx = force_memo ctx.test_modules
let executable_stanzas ctx = discover_executable_stanzas ~index:(index ctx)
let test_stanzas ctx = discover_test_stanzas ~index:(index ctx)

let fuzz_dirs ctx =
  executable_stanzas ctx
  |> List.filter_map (fun (exe : Project_index.source_stanza) ->
      if not (String.starts_with ~prefix:"fuzz" exe.name) then None
      else
        List.find_opt
          (fun f -> Fpath.has_ext ".ml" f && File.is_in_fuzz_dir f)
          exe.files
        |> Option.map (fun f -> Project_index.Path.parent (resolve ctx f)))
  |> List.sort_uniq Project_index.Path.compare

let note_read ctx ~rule filename =
  match ctx.on_read with Some f -> f ~rule filename | None -> ()

let noted ctx filename =
  match ctx.on_read with
  | None -> ()
  | Some f -> (
      match Eio.Fiber.get rule_key with
      | Some rule -> f ~rule filename
      | None -> ())

(* The views the current fibre's job asked for, bound by {!job}. *)
let borrowed_key : (string * File_view.t) list ref Eio.Fiber.key =
  Eio.Fiber.create_key ()

let file_view ctx filename =
  noted ctx filename;
  let view = ctx.file_view_cache filename in
  let key = Project_index.Path.to_string filename in
  (match Eio.Fiber.get borrowed_key with
  | Some borrowed -> borrowed := (key, view) :: !borrowed
  | None ->
      let r = ctx.released in
      Mutex.protect r.lock (fun () ->
          if Hashtbl.mem r.finished key then r.late <- view :: r.late));
  view

let finished ctx filename =
  let r = ctx.released in
  let late =
    Mutex.protect r.lock (fun () ->
        Hashtbl.replace r.finished (Project_index.Path.to_string filename) ();
        let late = r.late in
        r.late <- [];
        late)
  in
  File_view.release (ctx.file_view_cache filename);
  List.iter File_view.release late

(* A view stays loaded while its own file's job runs; any other job that read
   it lets go of it at its end, so a project rule reading every unit holds one
   tree per job under way rather than one per unit read. *)
let job ctx ?file f =
  let r = ctx.released in
  let own = Option.map Project_index.Path.to_string file in
  Option.iter
    (fun key ->
      Mutex.protect r.lock (fun () -> Hashtbl.replace r.running key ()))
    own;
  let borrowed = ref [] in
  let release () =
    let others =
      Mutex.protect r.lock (fun () ->
          Option.iter (Hashtbl.remove r.running) own;
          List.filter
            (fun (key, _) -> not (Hashtbl.mem r.running key))
            !borrowed)
    in
    List.iter (fun (_, view) -> File_view.release view) others;
    Option.iter (finished ctx) file
  in
  Fun.protect ~finally:release (fun () ->
      Eio.Fiber.with_binding borrowed_key borrowed f)

let release_all ctx = List.iter File_view.release (ctx.file_views ())

let file_content ctx filename =
  noted ctx filename;
  ctx.file_content_cache filename

let imports ctx filename = ctx.imports_of filename

let object_imports ctx ~sources dir =
  ctx.object_imports_of
    ~sources:(List.map (resolve ctx) sources)
    (resolve ctx dir)

let trees_held ctx =
  List.length (List.filter File_view.holds_tree (ctx.file_views ()))
