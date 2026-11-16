type t = { version : string; cmt_magic : string }

let v ~version ~cmt_magic = { version; cmt_magic }
let version t = t.version
let cmt_magic t = t.cmt_magic
let pp ppf t = Fmt.pf ppf "OCaml %s (%s)" t.version t.cmt_magic

let equal a b =
  String.equal a.version b.version && String.equal a.cmt_magic b.cmt_magic

let merlint = { version = Sys.ocaml_version; cmt_magic = "" }
let header_length = 12
let foreign _ _ = failwith "TODO: implement Compiler.foreign"

let mismatch _ ~artefact:_ ~magic:_ ~tree:_ =
  failwith "TODO: implement Compiler.mismatch"
