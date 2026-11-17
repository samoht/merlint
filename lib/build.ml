(** Shell out to [dune build] for the artefacts typedtree-backed rules need. See
    {!Build.mli}. *)

let src = Logs.Src.create "merlint.build" ~doc:"Build helpers"

module Log = (val Logs.src_log src : Logs.LOG)

type unbuilt = Contended of string | Broken of string | Unscoped of string

let message = function
  | Contended msg ->
      Fmt.str
        "another dune session holds this build root, so the build has not run: \
         %s"
        msg
  | Broken msg -> Fmt.str "the project does not build: %s" msg
  | Unscoped msg -> msg

(* Dune answers a busy root and code that does not compile with the same exit
   code, and says which on stderr. These are the shapes it prints when the build
   never started; anything else is read as the project not building. *)
let contention_markers =
  [
    "error kind: Code_error";
    "Connection_dead";
    "Server returned error";
    "lock the build directory";
    "Another instance of dune";
  ]

let classify msg =
  if
    List.exists
      (fun affix -> Astring.String.is_infix ~affix msg)
      contention_markers
  then Contended msg
  else Broken msg

let err_outside_root ~root scope =
  Fmt.kstr
    (fun s -> Error (Unscoped s))
    "%a is outside the dune root %a, so it has no [@@check] alias there"
    Fpath.pp scope Fpath.pp root

let log_command cmd =
  match Logs.level () with
  | Some (Logs.Info | Logs.Debug) ->
      Fmt.epr "Running: %s@.    cwd: %s@." cmd (Sys.getcwd ())
  | _ -> ()

(* How dune names [path], relative to the dune root, on its command line: under
   the default context's directory [context_prefix] when that is below the
   root, and as the source path otherwise. *)
let request_path ~context_prefix path =
  let path =
    match context_prefix with
    | None -> path
    | Some prefix -> Fpath.(prefix // path)
  in
  Fpath.(normalize path |> rem_empty_seg)

(* The [check] alias of the directory [rel]. *)
let alias_of_rel ~context_prefix rel =
  Fmt.str "@@%a/check" Fpath.pp (request_path ~context_prefix rel)

let root_alias ~context_prefix =
  match context_prefix with
  | None -> "@check"
  | Some prefix -> alias_of_rel ~context_prefix:None prefix

(* The [check] alias to ask [dune build] for on behalf of [scope]: the bare one
   at [root] itself, the directory's own below it. A scope [root] does not
   contain has no alias here. *)
let check_alias ~root ~context_prefix scope =
  let scope = Fpath.(to_dir_path (normalize scope)) in
  if not (Fpath.is_prefix root scope) then err_outside_root ~root scope
  else
    match Fpath.relativize ~root scope with
    | None -> err_outside_root ~root scope
    | Some rel when Fpath.equal rel (Fpath.v "./") ->
        Ok (root_alias ~context_prefix)
    | Some rel -> Ok (alias_of_rel ~context_prefix rel)

(* One alias per scope, in the order given and without repeats, so two files of
   one directory name that directory once. *)
let check_aliases ~root ~context_prefix scopes =
  let rec collect acc = function
    | [] -> Ok (List.rev acc)
    | scope :: rest -> (
        match check_alias ~root ~context_prefix scope with
        | Error msg -> Error msg
        | Ok alias when List.mem alias acc -> collect acc rest
        | Ok alias -> collect (alias :: acc) rest)
  in
  collect [] scopes

let target_of_path ~root ~context_prefix target =
  let target = Fpath.(normalize target |> rem_empty_seg) in
  if not (Fpath.is_prefix root target) then err_outside_root ~root target
  else
    match Fpath.relativize ~root target with
    | None -> err_outside_root ~root target
    | Some rel -> Ok (Fpath.to_string (request_path ~context_prefix rel))

let target_args ~root ~context_prefix targets =
  let rec collect acc = function
    | [] -> Ok (List.rev acc)
    | target :: rest -> (
        match target_of_path ~root ~context_prefix target with
        | Error msg -> Error msg
        | Ok target when List.mem target acc -> collect acc rest
        | Ok target -> collect (target :: acc) rest)
  in
  collect [] targets

(* INSIDE_DUNE tells a dune that it runs as an action of another dune, and
   [dune exec] sets it for the program it starts. Such a dune keeps every rule
   out of the shared cache and digests that choice into each rule, so it
   rebuilds from source what the cache and the build directory hold. merlint's
   build is a build of its own root and no other dune's action. *)
let own_build env =
  Array.of_list
    (List.filter
       (fun entry -> not (Astring.String.is_prefix ~affix:"INSIDE_DUNE=" entry))
       (Array.to_list env))

let ensure_project_built ?(env = Unix.environment ()) ~root ~scopes ~targets mgr
    =
  let root = Fpath.(to_dir_path (normalize root)) in
  (* The directory the typedtree readers read ({!Dune.Root.build_dir}), passed
     to the child dune, which would otherwise take [DUNE_BUILD_DIR] for a root
     that is not this process's own. *)
  let build_dir =
    Fpath.(v (Dune.Root.build_dir (to_string root)) |> normalize |> to_dir_path)
  in
  let build_dir_argument =
    Option.value ~default:build_dir (Fpath.rem_prefix root build_dir)
  in
  let context_prefix = Fpath.rem_prefix root Fpath.(build_dir / "default") in
  match
    ( check_aliases ~root ~context_prefix scopes,
      target_args ~root ~context_prefix targets )
  with
  | Error msg, _ | _, Error msg -> Error msg
  | Ok aliases, Ok targets -> (
      let requests =
        match aliases @ targets with
        | [] -> [ root_alias ~context_prefix ]
        | requests -> requests
      in
      let cmd =
        Fmt.str "dune build --root %s --build-dir %s %s"
          (Filename.quote (Fpath.to_string root))
          (Filename.quote Fpath.(to_string (rem_empty_seg build_dir_argument)))
          (String.concat " " (List.map Filename.quote requests))
      in
      log_command cmd;
      match Command.run ~env:(own_build env) mgr cmd with
      | Ok _ -> Ok ()
      | Error msg -> Error (classify msg))

let exec ?(env = Unix.environment ()) ?cwd ~root mgr argv =
  Fmt.str "dune exec --root %s -- %s"
    (Filename.quote (Fpath.to_string root))
    (String.concat " " (List.map Filename.quote argv))
  |> Command.run ~env:(own_build env) ?cwd mgr

(* [dune exec] runs the compiler of [root]'s context, from the switch, the
   workspace or a lock directory alike. *)
let compiler ?env ~root mgr =
  Result.bind (exec ?env ~root mgr [ "ocamlc"; "-config" ]) Compiler.of_config

(* Dune's build lock: an [flock] on [_build/.lock], in which dune writes its
   process id once it holds it. *)
let await_unlocked ~fs ~root ~on_wait =
  let path = Eio.Path.(fs / Fpath.(to_string (root / "_build" / ".lock"))) in
  let holder () =
    match Eio.Path.load path with
    | contents -> int_of_string_opt (String.trim contents)
    | exception Eio.Io _ -> None
  in
  let waited = ref false in
  let answer () = if !waited then `Released else `Free in
  match
    Eio_fs_unix.Lease.with_exclusive ~block:`Yes ~create:`Never
      ~on_wait:(fun () ->
        waited := true;
        on_wait (holder ()))
      path ignore
  with
  | () -> answer ()
  | exception Eio.Io (Eio.Fs.E (Eio.Fs.Not_found _), _) -> answer ()

(* [.cmt]/[.cmti] for [file] with what it can answer for the current source.
   Whether an artefact still describes its source is {!Merlin.Cmt}'s to answer,
   so a rebuild decision here and a rule's reading of the same artefact cannot
   disagree about which files a run actually examined. *)
let typed_tree ~root file =
  match Artefact.cmt ~root:(Fpath.v root) file with
  | Some (_, cmt) when Sys.file_exists (Fpath.to_string cmt) -> Some cmt
  | Some _ | None -> None

let cmt_artefact ~root file =
  Option.map
    (fun cmt ->
      ( Fpath.to_string cmt,
        Merlin.Cmt.status ~root_dir:root (Fpath.to_string file) ))
    (typed_tree ~root file)

let materialized_artefacts ~root ~index file =
  Project_index.materialized_source_files index (Fpath.v file)
  |> List.concat_map (fun materialized ->
      Artefact.copies ~source:(Fpath.v file) ~root:(Fpath.v root) materialized)
  |> List.map (fun (copy : Artefact.copy) ->
      ( Fpath.to_string copy.cmt,
        Merlin.Cmt.status
          ~root_dir:(Fpath.to_string copy.root)
          (Fpath.to_string copy.source) ))

type source_status =
  | Compiled
  | Not_compiled
  | Uncompilable
  | Skipped
  | Missing

(* A source the compiler refused is not a variety of [Not_compiled]. The
   artefact left for it looks current while describing only the part typed before
   the error, and no build clears it. *)
let source_status ~root ~index file =
  match Project_index.source_presence index file with
  | Project_index.Absent -> Missing
  | Project_index.Unindexed -> Skipped
  | Project_index.Indexed ->
      let artefacts =
        Option.to_list (cmt_artefact ~root file)
        @ materialized_artefacts ~root ~index (Fpath.to_string file)
      in
      if List.exists (fun (_, status) -> Result.is_ok status) artefacts then
        Compiled
      else if
        List.exists
          (function _, Error Merlin.Cmt.Unusable.Partial -> true | _ -> false)
          artefacts
      then Uncompilable
      else Not_compiled
