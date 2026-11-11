type payload = { file : string }

let code = "E959"

let check (ctx : Context.project) =
  let rel p = Context.project_relative_path ctx p in
  let tracked = Hashtbl.create 4096 in
  List.iter (fun p -> Hashtbl.replace tracked (rel p) ()) (Context.tracked ctx);
  Context.named ctx
  |> List.filter_map (fun p ->
      let f = Project_index.Path.fpath p in
      if Script.is_python f then begin
        Context.note_read ctx ~rule:code p;
        if Script.kept ~tracked:(Hashtbl.mem tracked) (rel p) then None
        else
          let loc = Loc.in_file (Loc.current_dir_relative f) in
          Some (Issue.v ~loc { file = rel p })
      end
      else None)

let pp ppf { file } =
  Fmt.pf ppf
    "%s is Python outside an interop oracle, a cram page and a Python package"
    file

let rule =
  Rule.v ~code ~title:"Python file outside a Python package"
    ~hint:
      "A tree's gates, hooks, generators and tools are OCaml executables on \
       its own libraries, so a Python file is either a Python package's (a \
       pyproject.toml or requirements.txt at or above it), an interop oracle's \
       generator under test/interop, or a cram page's fixture. Port anything \
       else to the OCaml executable that owns its subject, keeping its test as \
       the specification."
    ~category:Rule.Project_structure ~examples:[] ~pp (Project check)
