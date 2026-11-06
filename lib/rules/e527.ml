type payload = { dune : string; modules : string list; program : string }

let dune_files index =
  Project_index.dune_dirs index
  |> List.map (fun dir -> Fpath.add_seg dir "dune")

let content ctx path =
  try Some (Context.file_content ctx (Context.resolve ctx path))
  with Sys_error _ | File_view.Analysis_error _ -> None

let is_module target =
  Filename.check_suffix target ".ml" || Filename.check_suffix target ".mli"

let variable = function
  | `Bin name -> Fmt.str "%%{bin:%s}" name
  | `Exe path -> Fmt.str "%%{exe:%s}" path

(* Each program a rule that writes a module names without running it. *)
let waits dune =
  Dune.File.rules dune
  |> List.concat_map (fun rule ->
      match List.filter is_module (Dune.File.Rule.targets rule) with
      | [] -> []
      | modules ->
          List.map
            (fun p -> (modules, variable p))
            (Dune.File.Rule.unrun_programs rule))

let check_dune path contents =
  let display_path = Loc.current_dir_relative path in
  match Dune.of_string (Dune.Codec.file ()) contents with
  | Error _ -> []
  | Ok dune ->
      List.map
        (fun (modules, program) ->
          Issue.v ~loc:(Loc.in_file display_path)
            { dune = Fpath.to_string display_path; modules; program })
        (waits dune)

let check (ctx : Context.project) =
  dune_files (Context.index ctx)
  |> List.concat_map (fun path ->
      match content ctx path with
      | None -> []
      | Some contents -> check_dune path contents)

let pp ppf { dune; modules; program } =
  Fmt.pf ppf
    "%s writes %a from a rule that names %s without running it, so every \
     compile of the module waits for that program's build and link"
    dune
    Fmt.(list ~sep:comma string)
    modules program

let rule =
  Rule.v ~code:"E527"
    ~title:"Generated module waits for a program it does not run"
    ~category:Rule.Project_structure
    ~hint:
      "%{bin:NAME} and %{exe:PATH} make the program a dependency of the rule \
       that names them, so a module written from its path cannot compile \
       before the program is built and linked, natively: dune build @check of \
       the directory, which runs nothing, builds it. Write the path the build \
       lays out instead (\"../../bin/main.exe\") and depend on the program in \
       the rules that run it (a test's or a cram's (deps ...))."
    ~examples:[] ~pp (Project check)
