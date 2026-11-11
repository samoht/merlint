type payload = { file : string; shape : string }

let code = "E960"

(* The shapes an OS sandbox's or a secret scanner's deny list gives a private
   key, each with what it reads as. *)
let suffixes =
  [
    (".p12", "*.p12, a PKCS#12 key store");
    (".pfx", "*.pfx, a PKCS#12 key store");
  ]

let prefixes =
  [
    ("id_rsa", "id_rsa*, an SSH private key");
    ("id_ed25519", "id_ed25519*, an SSH private key");
    ("id_ecdsa", "id_ecdsa*, an SSH private key");
  ]

let shape basename =
  let b = String.lowercase_ascii basename in
  match List.find_opt (fun (s, _) -> String.ends_with ~suffix:s b) suffixes with
  | Some (_, says) -> Some says
  | None ->
      List.find_map
        (fun (p, says) ->
          if String.starts_with ~prefix:p b then Some says else None)
        prefixes

let check (ctx : Context.project) =
  Context.named ctx
  |> List.filter_map (fun p ->
      let f = Project_index.Path.fpath p in
      Context.note_read ctx ~rule:code p;
      match shape (Fpath.basename f) with
      | None -> None
      | Some shape ->
          let loc = Loc.in_file (Loc.current_dir_relative f) in
          Some
            (Issue.v ~loc { file = Context.project_relative_path ctx p; shape }))

let pp ppf { file; shape } = Fmt.pf ppf "%s is named %s" file shape

let rule =
  Rule.v ~code ~title:"Path named like a private credential"
    ~hint:
      "An OS sandbox, a secret scanner or a reviewer reads a file by its name: \
       ossl.p12 is a private key and its chain to each of them, whatever its \
       bytes, and a sandbox that denies reads of such a path refuses every \
       checkout of the tree that holds it. Rename the file to what it is (a \
       test vector ossl.p12 becomes ossl.der). The rule reads the basename, so \
       a directory named pkcs12 or a source whose name contains id_rsa \
       elsewhere is not judged."
    ~category:Rule.Security_safety ~examples:[] ~pp (Project check)
