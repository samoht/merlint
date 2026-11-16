module Magic = Misc.Magic_number

type t = { version : string; cmt_magic : string }

let v ~version ~cmt_magic = { version; cmt_magic }
let of_config _ = failwith "TODO: implement Compiler.of_config"
let version t = t.version
let cmt_magic t = t.cmt_magic
let pp ppf t = Fmt.pf ppf "OCaml %s (%s)" t.version t.cmt_magic

let equal a b =
  String.equal a.version b.version && String.equal a.cmt_magic b.cmt_magic

(* The typer that reads the trees is merlin-lib's, so the format is its own;
   merlin-lib installs only with the compiler whose format it reads. *)
let merlint =
  {
    version = Sys.ocaml_version;
    cmt_magic = Ocaml_utils.Config.cmt_magic_number;
  }

let header_length = Magic.magic_length

let is_typed_tree raw =
  match Magic.parse raw with
  | Ok { kind = Cmt; _ } -> true
  | Ok _ | Error _ -> false

let foreign t header =
  if String.length header < header_length then None
  else
    let magic = String.sub header 0 header_length in
    if is_typed_tree magic && not (String.equal magic t.cmt_magic) then
      Some magic
    else None

let pp_tree ~magic ppf = function
  | Ok version ->
      Fmt.pf ppf "OCaml %s (%s), the compiler dune builds this tree with"
        version magic
  | Error reason ->
      Fmt.pf ppf
        "a compiler whose typed trees are %s, which dune did not name: %s" magic
        reason

let mismatch t ~artefact ~magic ~tree =
  Fmt.str
    "%a was written by %a, and this merlint reads the typed trees of %a only: \
     lint this tree with the merlint its own compiler builds"
    Fpath.pp artefact (pp_tree ~magic) tree pp t
