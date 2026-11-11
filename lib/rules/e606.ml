type payload = { test_module : string; library_name : string }

let ml_module file =
  if Fpath.has_ext ".ml" file then Some Fpath.(file |> rem_ext |> basename)
  else None

let issue_for_file mod_to_libs resolved file =
  match ml_module file with
  | None -> None
  | Some basename -> (
      match Project.Query.test_file_library mod_to_libs basename with
      | Some lib when not (List.mem lib resolved) ->
          let loc =
            Merlin.Location.v ~file:(Fpath.to_string file) ~start_line:1
              ~start_col:0 ~end_line:1 ~end_col:0
          in
          Some (Issue.v ~loc { test_module = basename; library_name = lib })
      | _ -> None)

let check_test_info package mod_to_libs
    (test_stanza : Project_index.source_stanza) =
  let libraries = test_stanza.libraries in
  if libraries = [] then []
  else
    let resolved =
      Project.Query.re_exports package libraries
      |> List.filter_map (fun (reference : Project.Query.reference) ->
          match reference.library with
          | Some library
            when String.equal
                   (Project_index.Package.name
                      (Project_index.Library.package library))
                   (Project_index.Package.name package) ->
              Some (Project_index.Library.local_name library)
          | Some _ | None -> None)
    in
    test_stanza.files |> List.filter_map (issue_for_file mod_to_libs resolved)

(* Resolve a test file's tested module against its own package's libraries
   only: bare module names collide between unrelated packages (e.g. [Raw] in
   both a sql and a dockerfile library), so a workspace-wide map would flag a
   test as belonging to a foreign package that merely shares the name. *)
let check (ctx : Context.project) =
  let index = Context.index ctx in
  Project_index.source_package_list index
  |> List.concat_map (fun pkg ->
      let mod_to_libs =
        Project.Query.library_module_map_of
          (Project_index.package_libraries pkg)
      in
      Project_index.Package.test_stanzas pkg
      |> List.concat_map (check_test_info pkg mod_to_libs))

let pp ppf { test_module; library_name } =
  Fmt.pf ppf
    "Test file '%s.ml' tests library '%s' which is not explicitly declared in \
     the test's dune file"
    test_module library_name

let rule =
  Rule.v ~code:"E606" ~title:"Test File in Wrong Directory" ~category:Testing
    ~hint:
      "Test files for different libraries should not be mixed in the same test \
       directory. Organize test files so that each test directory contains \
       tests for only one library to maintain clear test organization."
    ~examples:
      [
        Example.bad Examples.E606.Bad.test_utils_ml;
        Example.good Examples.E606.Good.parser_ml;
      ]
    ~pp (Project check)
