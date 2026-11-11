type payload = { dune_file : string; aliases : string list; dep : string }

(* The executables a rule runs, the files it hands one as arguments and the
   seeds of its corpus are what a runner rule may depend on; any other file it
   declares is one the runner reads. A rule that runs nothing, such as a diff
   of two files, runs no runner. *)
let is_runner_input ~arguments = function
  | Dune.File.Rule.Source_tree ("corpus" | "input") -> true
  | Source_tree _ | Glob _ | Universe -> false
  | File f ->
      String.starts_with ~prefix:"%{" f
      || Filename.check_suffix f ".exe"
      || Filename.check_suffix f ".bc"
      || List.mem f arguments
  | Alias _ | Other -> true

let pp_dep ppf = function
  | Dune.File.Rule.Source_tree d -> Fmt.pf ppf "(source_tree %s)" d
  | File f -> Fmt.string ppf f
  | Glob { pattern; recursive } ->
      Fmt.pf ppf "(%s %s)"
        (if recursive then "glob_files_rec" else "glob_files")
        pattern
  | Alias { name; recursive } ->
      Fmt.pf ppf "(%s %s)" (if recursive then "alias_rec" else "alias") name
  | Universe -> Fmt.string ppf "(universe)"
  | Other -> Fmt.string ppf "(...)"

let check_dir ctx dir =
  let file = Project_index.Path.(dir / "dune") in
  try
    match
      Dune.of_string (Dune.Codec.file ()) (Context.file_content ctx file)
    with
    | Error _ -> []
    | Ok dune ->
        let loc =
          Merlin.Location.v
            ~file:(Project_index.Path.to_string file)
            ~start_line:1 ~start_col:0 ~end_line:1 ~end_col:0
        in
        Dune.File.rules dune
        |> List.concat_map (fun rule ->
            match
              (Dune.File.Rule.aliases rule, Dune.File.Rule.run_actions rule)
            with
            | [], _ | _, [] -> []
            | aliases, runs ->
                let arguments = List.concat runs in
                Dune.File.Rule.deps rule @ Dune.File.Rule.action_deps rule
                |> List.filter (fun dep -> not (is_runner_input ~arguments dep))
                |> List.map (fun dep ->
                    Issue.v ~loc
                      {
                        dune_file = Project_index.Path.to_string file;
                        aliases;
                        dep = Fmt.str "%a" pp_dep dep;
                      }))
  with File_view.Analysis_error _ -> []

let check (ctx : Context.project) =
  List.concat_map (check_dir ctx) (Context.fuzz_dirs ctx)

let pp_alias ppf alias = Fmt.pf ppf "@%s" alias

let pp ppf { dune_file; aliases; dep } =
  Fmt.pf ppf
    "%s: the %a rule depends on %s, which its fuzz runner reads at run time. \
     AFL and crow run the runner from the workspace root, out of a build that \
     holds it alone, so it fails there. Build the bytes into the runner \
     (eio-fs-crunch) and drop the dependency."
    dune_file
    Fmt.(list ~sep:(any ", ") pp_alias)
    aliases dep

let rule =
  Rule.v ~code:"E728" ~title:"Fuzz Runner Reads A File" ~category:Testing
    ~hint:
      "A fuzz runner reads no file but the input it is given: AFL and crow run \
       it from the workspace root, out of a build that holds the executable \
       alone, and its seeds are written by a copy of it in an empty directory. \
       A rule that runs it may depend on executables and on its corpus or \
       input directory only. Build a fixture's bytes into the runner with an \
       eio-fs-crunch rule and read them with Eio_fs.Crunch.find."
    ~examples:[] ~pp (Project check)
