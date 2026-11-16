module Source = struct
  type t = { shim : string; files : (string * string) list; digest : string }

  let v _ = failwith "TODO: implement Reader.Source.v"
  let shim t = t.shim
  let files t = t.files
  let digest t = t.digest
end

module Key = struct
  type t = { magic : string; digest : string }

  let v _ _ = failwith "TODO: implement Reader.Key.v"
  let path _ = failwith "TODO: implement Reader.Key.path"
  let to_string _ = failwith "TODO: implement Reader.Key.to_string"
  let equal a b = String.equal a.magic b.magic && String.equal a.digest b.digest
  let pp ppf t = Fmt.pf ppf "%s/%s" t.magic t.digest
end

let cache_dir _ = failwith "TODO: implement Reader.cache_dir"

type error =
  | Compile of { compiler : Compiler.t; output : string }
  | Broken of { reader : Fpath.t; reason : string }

let pp_error _ _ = failwith "TODO: implement Reader.pp_error"

type compile =
  cwd:Eio.Fs.dir_ty Eio.Path.t ->
  Source.t ->
  output:string ->
  (unit, string) result

let compile _ ~root:_ ~compiler:_ = failwith "TODO: implement Reader.compile"

let install ~fs:_ _ ~cache:_ ~compile:_ _ _ =
  failwith "TODO: implement Reader.install"

type t = unit

let start ~sw:_ _ _ = failwith "TODO: implement Reader.start"
let unit _ ~artefact:_ ~source:_ = failwith "TODO: implement Reader.unit"
let stop _ = failwith "TODO: implement Reader.stop"
