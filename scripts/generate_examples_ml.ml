let read_file path =
  let path = Fpath.to_string path in
  if Sys.file_exists path then (
    let ic = open_in path in
    let content = really_input_string ic (in_channel_length ic) in
    close_in ic;
    Some content)
  else None

(* Extract error code from directory name, e.g., "e105.t" -> "E105" *)
let extract_error_code dir_name =
  if String.length dir_name > 2 && String.ends_with ~suffix:".t" dir_name then
    let code = String.sub dir_name 0 (String.length dir_name - 2) in
    Some (String.uppercase_ascii code)
  else None

let identifier_of_filename filename =
  (* Replace dots and non-alphanumeric chars with underscore *)
  let buf = Buffer.create (String.length filename) in
  String.iter
    (fun c ->
      if
        (c >= 'a' && c <= 'z')
        || (c >= 'A' && c <= 'Z')
        || (c >= '0' && c <= '9')
        || c = '_'
      then Buffer.add_char buf c
      else Buffer.add_char buf '_')
    filename;
  Buffer.contents buf

let is_directory path = Sys.is_directory (Fpath.to_string path)

let classify_entry base_dir current_path entry =
  let entry_path = Fpath.(normalize (current_path / entry)) in
  let full_entry_path = Fpath.(base_dir // entry_path) in
  if is_directory full_entry_path then
    if entry = "_build" then `Skip else `Recurse entry_path
  else if
    Filename.check_suffix entry ".ml" || Filename.check_suffix entry ".mli"
  then `File (entry_path, full_entry_path)
  else `Skip

let rec collect_files_recursively base_dir current_path =
  let full_path = Fpath.(normalize (base_dir // current_path)) in
  if Sys.file_exists (Fpath.to_string full_path) && is_directory full_path then
    let entries = Sys.readdir (Fpath.to_string full_path) |> Array.to_list in
    List.fold_left
      (fun acc entry ->
        match classify_entry base_dir current_path entry with
        | `Skip -> acc
        | `Recurse entry_path ->
            acc @ collect_files_recursively base_dir entry_path
        | `File file -> file :: acc)
      [] entries
    |> List.sort (fun (a, _) (b, _) -> Fpath.compare a b)
  else []

let test_directories cram_dir =
  Sys.readdir (Fpath.to_string cram_dir)
  |> Array.to_list
  |> List.filter (fun e ->
      Filename.check_suffix e ".t" && is_directory Fpath.(cram_dir / e))
  |> List.sort String.compare

let group_files_by_directory files =
  let by_dir = Hashtbl.create 10 in
  List.iter
    (fun (rel_path, full_path) ->
      let dir = Fpath.(to_string (rem_empty_seg (parent rel_path))) in
      let basename = Fpath.basename rel_path in
      let existing = try Hashtbl.find by_dir dir with Not_found -> [] in
      Hashtbl.replace by_dir dir ((basename, full_path) :: existing))
    files;
  Hashtbl.fold (fun k v acc -> (k, v) :: acc) by_dir []
  |> List.sort (fun (a, _) (b, _) -> String.compare a b)

let sanitize_module_name dir =
  let name = String.capitalize_ascii dir in
  String.map
    (fun c ->
      if
        (c >= 'A' && c <= 'Z')
        || (c >= 'a' && c <= 'z')
        || (c >= '0' && c <= '9')
        || c = '_'
      then c
      else '_')
    name

(* Emit the implementation (examples.ml) or the matching interface
   (examples.mli). Both are generated from the same fixture scan in the same
   order, so the interface always matches the structure. *)
type kind = Ml | Mli

let kind () = match Sys.argv with [| _; "mli" |] -> Mli | _ -> Ml

let print_file_content kind indent filename full_path =
  match read_file full_path with
  | Some content -> (
      let var_name = identifier_of_filename filename in
      match kind with
      | Ml -> Fmt.pr "%s  let %s = {|%s|}\n" indent var_name content
      | Mli ->
          (* E405 wants every public value documented; E410 wants the doc to
             open with [name] and close with a period. *)
          Fmt.pr "%s  val %s : string\n" indent var_name;
          Fmt.pr "%s  (** [%s] is the source of the [%s] fixture. *)\n\n" indent
            var_name filename)
  | None -> ()

let print_module_open kind indent module_name =
  match kind with
  | Ml -> Fmt.pr "%smodule %s = struct\n" indent module_name
  | Mli -> Fmt.pr "%smodule %s : sig\n" indent module_name

let process_directory kind (dir, dir_files) =
  if dir = "." then
    List.iter
      (fun (filename, full_path) ->
        print_file_content kind "" filename full_path)
      (List.rev dir_files)
  else
    (* Subdirectory - create nested module *)
    let module_name = sanitize_module_name dir in
    print_module_open kind "  " module_name;
    List.iter
      (fun (filename, full_path) ->
        print_file_content kind "  " filename full_path)
      (List.rev dir_files);
    Fmt.pr "  end\n"

let process_test_directory kind cram_dir dir_name =
  let test_dir = Fpath.(cram_dir / dir_name) in
  match extract_error_code dir_name with
  | Some error_code ->
      let files = collect_files_recursively test_dir (Fpath.v ".") in
      if files <> [] then (
        print_module_open kind "" error_code;
        let sorted_dirs = group_files_by_directory files in
        List.iter (process_directory kind) sorted_dirs;
        Fmt.pr "end\n\n")
  | None -> Fmt.epr "Warning: Invalid directory name %s\n" dir_name

let generate kind =
  let cram_dir = Fpath.v "test/cram" in
  let test_dirs = test_directories cram_dir in

  Fmt.pr "(** Auto-generated examples from test/cram/*.t/\n";
  Fmt.pr "    DO NOT EDIT - Run [dune build @gen] to regenerate *)\n\n";

  List.iter (process_test_directory kind cram_dir) test_dirs

let () = generate (kind ())
