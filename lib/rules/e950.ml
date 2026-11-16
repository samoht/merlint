module FV = File_view
module Location = Merlin.Location

type payload = { module_ : string; how : string }

let raising = [ "raise"; "raise_notrace"; "failwith"; "invalid_arg" ]

(* [Fsm.Process], whose steps catch what a callback raises and strand the
   machine on it (the process's defect), or its unit name [Fsm__Process]. *)
let is_process name =
  match FV.Name.prefix name with
  | [ "Fsm"; "Process" ] | [ "Fsm__Process" ] -> true
  | _ -> false

(* The arguments of every call to an [Fsm.Process] constructor. *)
let process_arguments view =
  let args = ref [] in
  FV.iter_applications view (fun call ->
      if is_process (FV.Call.callee call) then
        args := List.map FV.Call.Arg.loc (FV.Call.args call) @ !args);
  !args

(* The names the module's interface exports, or [None] when it has none or
   none was read, so that every value may be called from outside. *)
let exported ctx (m : Protocol_modules.machine_module) =
  let mli = Project_index.Path.(m.file |> rem_ext |> add_ext ".mli") in
  match
    Project_index.source_presence (Context.index ctx)
      (Project_index.Path.fpath mli)
  with
  | Project_index.Absent -> None
  | Project_index.Indexed | Project_index.Unindexed -> (
      match Context.file_view ctx mli with
      | exception Context.Analysis_error _ -> None
      | view when FV.is_resolved view ->
          Some (List.map FV.Item.name (FV.value_items view))
      | _ -> None)

(* Each use of the module-local [name]. *)
let uses refs name =
  List.filter_map
    (fun r ->
      match (FV.Reference.prefix r, FV.Reference.loc r) with
      | [], Some loc when FV.Reference.base r = name -> Some loc
      | _ -> None)
    refs

(* The spans whose raises are the process's defects: a process constructor's
   arguments, and each private binding all of whose uses lie within them or
   within another such binding. The largest such set: a binding with a use
   anywhere else, a direct call that bypasses the process, leaves it. *)
let handled ~exported ~args ~refs view =
  let bindings = ref [] in
  FV.iter_bindings view (fun b ->
      let name = FV.Binding.name b in
      if not (List.mem name exported) then
        bindings := (uses refs name, FV.Binding.loc b) :: !bindings);
  let rec fixpoint set =
    let spans = args @ List.map snd set in
    let within loc = List.exists (fun s -> Location.contains s loc) spans in
    let kept =
      List.filter (fun (uses, _) -> uses <> [] && List.for_all within uses) set
    in
    if List.length kept = List.length set then spans else fixpoint kept
  in
  fixpoint !bindings

let defects ctx m view =
  match (exported ctx m, FV.resolved_identifiers view) with
  | Some exported, Some refs ->
      handled ~exported ~args:(process_arguments view) ~refs view
  | _ -> []

let check (ctx : Context.project) (m : Protocol_modules.machine_module) =
  match Context.file_view ctx m.file with
  | exception Context.Analysis_error _ -> []
  | view ->
      if not (FV.is_resolved view) then []
      else
        let defects = defects ctx m view in
        let issues = ref [] in
        let add ~loc how =
          if not (List.exists (fun s -> Location.contains s loc) defects) then
            issues := Issue.v ~loc { module_ = m.module_name; how } :: !issues
        in
        FV.iter_applications view (fun call ->
            let base = FV.Name.base (FV.Call.callee call) in
            if List.mem base raising then add ~loc:(FV.Call.loc call) base);
        FV.iter_asserts view (fun loc -> add ~loc "assert");
        List.rev !issues

let enumerate ctx = Protocol_modules.protocol_machine_modules ctx

let pp ppf { module_; how } =
  Fmt.pf ppf
    "%s is not total: it raises via %s. A protocol transition rejects bad \
     input by returning an Error value; make a genuinely unreachable case \
     unreachable in the type rather than asserting."
    (String.capitalize_ascii module_)
    how

let rule =
  Rule.v ~code:"E950" ~title:"Total protocol transitions"
    ~category:Rule.Project_structure
    ~hint:
      "A protocol's state machine is total: it returns errors as values, never \
       raises. In a state-machine module, reject bad input with an Error \
       rather than raise / failwith / invalid_arg. See E946-E949 for the rest \
       of the protocol shape."
    ~examples:[] ~pp
    (Project_files
       {
         enumerate;
         files = (fun (m : Protocol_modules.machine_module) -> [ m.file ]);
         check;
       })
