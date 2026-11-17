let exists path = Sys.file_exists (Fpath.to_string path)

let is_dir path =
  match Sys.is_directory (Fpath.to_string path) with
  | is -> is
  | exception Sys_error _ -> false

let entries dir =
  match Sys.readdir (Fpath.to_string dir) with
  | entries -> Array.to_list entries
  | exception Sys_error _ -> []

let module_name file =
  String.capitalize_ascii (Fpath.basename (Fpath.rem_ext file))

let typed_ext file = if Fpath.has_ext ".mli" file then ".cmti" else ".cmt"

let normalized path =
  let path =
    if Fpath.is_rel path then Fpath.(v (Sys.getcwd ()) // path) else path
  in
  Fpath.(rem_empty_seg (normalize path))

(* The segments of [dir] below [root], both made absolute: [Some []] when they
   are one directory, [None] when [dir] is not below [root]. *)
let below ~root dir =
  let segs p = List.filter (fun s -> s <> "") (Fpath.segs (normalized p)) in
  let rec strip root dir =
    match (root, dir) with
    | [], dir -> Some dir
    | r :: root, d :: dir when String.equal r d -> strip root dir
    | _ -> None
  in
  strip (segs root) (segs dir)

let under dir segs = List.fold_left Fpath.add_seg dir segs

let enclosing file =
  Dune.Root.invoked_dir (Dune.Root.invocation ()) (Fpath.to_string file)
  |> Option.map Fpath.v

(* A wrapped library prefixes its units' names with the library's, so the unit
   of [m.ml] is [m.cmt] or [LIB__M.cmt]. *)
let in_byte_dir byte modname ext =
  let own = Fpath.(byte / (String.lowercase_ascii modname ^ ext)) in
  if exists own then Some own
  else
    let suffix = "__" ^ modname ^ ext in
    entries byte
    |> List.find_map (fun entry ->
        if String.ends_with ~suffix entry then Some Fpath.(byte / entry)
        else None)

let in_build_dir build_dir modname ext =
  entries build_dir
  |> List.find_map (fun entry ->
      if entry = "" || entry.[0] <> '.' then None
      else
        let byte = Fpath.(build_dir / entry / "byte") in
        if exists byte then in_byte_dir byte modname ext else None)

let build_contexts root =
  let build = Fpath.v (Dune.Root.build_dir (Fpath.to_string root)) in
  let others =
    entries build
    |> List.filter (fun name ->
        name <> "default" && name <> "install"
        && name.[0] <> '.'
        && is_dir Fpath.(build / name))
    |> List.sort String.compare
    |> List.map (Fpath.add_seg build)
  in
  Fpath.(build / "default") :: others

(* Each build context with [file]'s directory in it. *)
let build_dirs ~root file =
  match below ~root (Fpath.parent file) with
  | None -> []
  | Some segs ->
      List.map
        (fun context -> (context, under context segs))
        (build_contexts root)

let parent_within ~context dir =
  let dir = normalized dir in
  let parent = Fpath.rem_empty_seg (Fpath.parent dir) in
  if Fpath.equal parent dir || Fpath.equal (normalized context) dir then None
  else
    match below ~root:context parent with Some _ -> Some parent | None -> None

let rec cmt_upward ~context build_dir modname ext =
  match in_build_dir build_dir modname ext with
  | Some _ as found -> found
  | None -> (
      match parent_within ~context build_dir with
      | Some parent -> cmt_upward ~context parent modname ext
      | None -> None)

let cmt_in_root ~root file =
  let modname = module_name file and ext = typed_ext file in
  build_dirs ~root file
  |> List.find_map (fun (context, build_dir) ->
      cmt_upward ~context build_dir modname ext)

(* A source Dune materialised in a build context has its object directory
   beside it, not below a second nested [_build/default]. *)
let cmt_beside ~root file =
  cmt_upward ~context:root (Fpath.parent file) (module_name file)
    (typed_ext file)

(* Outside any Dune root: the nearest ancestor with a default build context
   holding the unit. *)
let cmt_walking_up file =
  let modname = module_name file and ext = typed_ext file in
  let dir = normalized (Fpath.parent file) in
  let build_dir root =
    let context =
      Fpath.v (Dune.Root.default_context_dir (Fpath.to_string root))
    in
    under context (Option.value ~default:[] (below ~root dir))
  in
  let rec walk root =
    match in_build_dir (build_dir root) modname ext with
    | Some cmt -> Some (root, cmt)
    | None ->
        let parent = Fpath.rem_empty_seg (Fpath.parent root) in
        if Fpath.equal parent root then None else walk parent
  in
  walk dir

let cmt ?root file =
  let in_root root =
    let root = normalized root in
    Option.map (fun cmt -> (root, cmt)) (cmt_in_root ~root file)
  in
  let beside root =
    Option.map (fun cmt -> (normalized root, cmt)) (cmt_beside ~root file)
  in
  let enclosing () = Option.map normalized (enclosing file) in
  let first = List.find_map (fun f -> f ()) in
  match root with
  | Some root ->
      first
        [
          (fun () -> in_root root);
          (fun () -> beside root);
          (fun () ->
            match enclosing () with
            | Some enclosing when not (Fpath.equal enclosing (normalized root))
              ->
                in_root enclosing
            | Some enclosing -> beside enclosing
            | None -> None);
        ]
  | None -> (
      match enclosing () with
      | Some enclosing ->
          first [ (fun () -> beside enclosing); (fun () -> in_root enclosing) ]
      | None ->
          first
            [
              (fun () -> cmt_walking_up file);
              (fun () -> beside (Fpath.v (Sys.getcwd ())));
            ])

type copy = { root : Fpath.t; source : Fpath.t; cmt : Fpath.t }

(* The path a copy's leading [# 1 "path"] directive names, if it has one. *)
let directive_source copy =
  match
    In_channel.with_open_bin (Fpath.to_string copy) In_channel.input_line
  with
  | exception Sys_error _ -> None
  | None -> None
  | Some line -> (
      match Scanf.sscanf_opt line "# 1 %S%!" Fun.id with
      | None -> None
      | Some named -> Result.to_option (Fpath.of_string named))

(* A directive's relative path is relative to the Dune workspace root, which
   may be [root] or an ancestor of it, so each anchor is tried in turn. *)
let names_source ~root ~file named =
  let file = normalized file in
  if Fpath.is_abs named then Fpath.equal (normalized named) file
  else
    let rec from root =
      Fpath.equal (normalized Fpath.(root // named)) file
      ||
      let parent = Fpath.rem_empty_seg (Fpath.parent root) in
      (not (Fpath.equal parent root)) && from parent
    in
    from (normalized root)

(* A copy with no directive is a plain copy of whatever was copied there; one
   with a directive is [source]'s only when the directive names it. *)
let holds ~root ~source copy =
  match directive_source copy with
  | None -> true
  | Some named -> names_source ~root ~file:source named

let copies ~source ~root file =
  let modname = module_name file and ext = typed_ext file in
  build_dirs ~root file
  |> List.filter_map (fun (context, build_dir) ->
      let copy = Fpath.(build_dir / Fpath.basename file) in
      if not (exists copy) then None
      else if not (holds ~root ~source copy) then None
      else
        cmt_upward ~context build_dir modname ext
        |> Option.map (fun cmt -> { root = context; source = copy; cmt }))

let held_copies ~root file =
  build_dirs ~root file
  |> List.filter_map (fun (_, build_dir) ->
      let copy = Fpath.(build_dir / Fpath.basename file) in
      if exists copy then Some copy else None)

let selected_sources ~root file =
  held_copies ~root file
  |> List.filter_map directive_source
  |> List.map (fun source ->
      Fpath.(root // source |> normalize |> rem_empty_seg))
  |> List.sort_uniq Fpath.compare

let holds_other ~source ~root file =
  let held = held_copies ~root file in
  held <> [] && not (List.exists (holds ~root ~source) held)
