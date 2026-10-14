module FV = File_view

type payload = { module_ : string; how : string }

let raising = [ "raise"; "raise_notrace"; "failwith"; "invalid_arg" ]

let check (ctx : Context.project) (m : Protocol_modules.machine_module) =
  match Context.file_view ctx m.file with
  | exception Context.Analysis_error _ -> []
  | view ->
      if not (FV.is_resolved view) then []
      else
        let issues = ref [] in
        let add ~loc how =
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
