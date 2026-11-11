module P = Project_index.Package

type payload = { package : string }

let opam_path pkg =
  match P.opam_path pkg with
  | Some path -> Fpath.to_string (Loc.current_dir_relative path)
  | None -> P.name pkg ^ ".opam"

let check_package pkg =
  if
    (not (Protocol_modules.is_protocol_pkg pkg))
    || Protocol_modules.exposes_state_machine pkg
  then []
  else
    let opam = opam_path pkg in
    [ Issue.v ~loc:(Loc.in_file (Fpath.v opam)) { package = P.name pkg } ]

let check (ctx : Context.project) =
  Context.index ctx |> Project_index.source_package_list
  |> List.concat_map check_package

let pp ppf { package } =
  Fmt.pf ppf
    "%s is tagged protocol but exposes no state-machine module. A protocol is \
     a codec plus an I/O-free state machine; put it in a State module (or a \
     role pair -- Client/Server, Sender/Receiver, ... -- for asymmetric \
     protocols)."
    package

let rule =
  Rule.v ~code:"E946" ~title:"Protocol state machine"
    ~category:Rule.Project_structure
    ~hint:
      "A protocol package (tagged protocol) is a codec plus an I/O-free state \
       machine. Expose that state machine as a State module, or a role pair \
       (Client/Server, Sender/Receiver, Initiator/Responder, \
       Requester/Responder) for asymmetric protocols. A package whose machines \
       use other names lists them in allowed_states in merlint.toml, which \
       replaces the default vocabulary. Purity of the core is E930; AST/codec \
       layering is E945."
    ~examples:[] ~pp (Project check)
