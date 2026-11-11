type payload = { ml_file : string; expected_mli : string }

module Path_set = Set.Make (struct
  type t = Project_index.Path.t

  let compare = Project_index.Path.compare
end)

type env = { index : Project_index.t; libs : Path_set.t; virtuals : Path_set.t }
type work = { env : env; file : Project_index.Path.t }

let path_set xs =
  List.fold_left (fun acc x -> Path_set.add x acc) Path_set.empty xs

let is_virtual_impl_file index file =
  let file = Project_index.Path.fpath file in
  Project_index.libraries_of_file index file
  |> List.exists Project_index.Library.is_virtual_implementation

let missing_mli_issue index ml_file =
  let mli_path = Project_index.Path.(ml_file |> rem_ext |> add_ext ".mli") in
  (* Classify with the index rather than stat-ing the filesystem: [Unindexed]
     means the .mli is on disk but escaped indexing (e.g. a file-scoped scan
     under --no-build), so only [Absent] is a genuinely missing interface. *)
  match
    Project_index.source_presence index (Project_index.Path.fpath mli_path)
  with
  | Project_index.Indexed | Project_index.Unindexed -> None
  | Project_index.Absent ->
      let ml_file = Project_index.Path.to_string ml_file in
      let expected_mli = Project_index.Path.to_string mli_path in
      let loc =
        Merlin.Location.v ~file:ml_file ~start_line:1 ~start_col:0 ~end_line:1
          ~end_col:0
      in
      Some (Issue.v ~loc { ml_file; expected_mli })

let check_file ~library_files ~virtual_impl_files ~index ml_file =
  if not (Project_index.Path.has_ext ".ml" ml_file) then None
  else if not (Path_set.mem ml_file library_files) then None
  else
    let module_name = Project_index.Path.(ml_file |> rem_ext |> basename) in
    let is_companion = File.is_unit_companion_module module_name in
    if is_companion then None
    else if Path_set.mem ml_file virtual_impl_files then None
    else missing_mli_issue index ml_file

let enumerate ctx =
  let files = Context.analyze_set ctx in
  let ml_files = List.filter (Project_index.Path.has_ext ".ml") files in
  let index = Context.index ctx in
  let library_files =
    Project_index.library_source_files index
    |> List.map (Context.resolve ctx)
    |> path_set
  in
  let virtual_files =
    List.filter (is_virtual_impl_file index) ml_files |> path_set
  in
  let env = { index; libs = library_files; virtuals = virtual_files } in
  List.map (fun file -> { env; file }) ml_files

let check_unit { env; file } =
  match
    check_file ~library_files:env.libs ~virtual_impl_files:env.virtuals
      ~index:env.index file
  with
  | None -> []
  | Some issue -> [ issue ]

let check ctx = enumerate ctx |> List.concat_map check_unit

let pp ppf { ml_file; expected_mli } =
  Fmt.pf ppf "Library module %s is missing interface file %s" ml_file
    expected_mli

let rule =
  Rule.v ~code:"E505" ~title:"Missing MLI File" ~category:Project_structure
    ~hint:
      "Library modules should have corresponding .mli files for proper \
       encapsulation and API documentation. Create interface files to hide \
       implementation details and provide a clean API."
    ~examples:
      [ Example.bad Examples.E505.bad_ml; Example.good Examples.E505.good_mli ]
    ~pp (Project check)
