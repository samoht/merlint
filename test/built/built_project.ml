open Merlint

type t = { root : string; reader : Reader.t }

let rec remove path =
  match Unix.lstat path with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | { Unix.st_kind = Unix.S_DIR; _ } ->
      Sys.readdir path |> Array.iter (fun n -> remove (Filename.concat path n));
      Unix.rmdir path
  | _ -> Sys.remove path

let rec ensure_dir path =
  if not (Sys.file_exists path) then begin
    ensure_dir (Filename.dirname path);
    Unix.mkdir path 0o755
  end

let write root (path, contents) =
  let file = Filename.concat root path in
  ensure_dir (Filename.dirname file);
  Out_channel.with_open_bin file (fun oc -> output_string oc contents)

let with_project files f =
  let root = Filename.temp_file "merlint-built" "" in
  Sys.remove root;
  Unix.mkdir root 0o755;
  Fun.protect ~finally:(fun () -> remove root) @@ fun () ->
  List.iter (write root) (("dune-project", "(lang dune 3.21)\n") :: files);
  Eio_main.run @@ fun env ->
  let mgr = Eio.Stdenv.process_mgr env in
  Eio.Process.run mgr
    ~cwd:Eio.Path.(Eio.Stdenv.fs env / root)
    [ "dune"; "build"; "--root"; root; "@check" ];
  Eio.Switch.run @@ fun sw ->
  let reader =
    Reader.of_build ~sw ~fs:(Eio.Stdenv.fs env) mgr ~root:(Fpath.v root)
      ~cache:(Reader.cache_dir Sys.getenv_opt)
  in
  Fun.protect ~finally:(fun () -> Reader.stop reader) @@ fun () ->
  let result = f { root; reader } in
  Option.iter
    (Alcotest.failf "the reader: %a" Reader.pp_error)
    (Reader.unstarted reader);
  result

let root t = t.root
let reader t = t.reader
let file t path = Filename.concat t.root path

let facts t path =
  let file = file t path in
  Reader.facts t.reader
    ~contents:(In_channel.with_open_bin file In_channel.input_all)
    (Fpath.v file)

let artefact t path =
  Filename.concat (Filename.concat t.root "_build/default") path

let parse t ~filename contents =
  Reader.parse t.reader ~contents (Fpath.v (file t filename))
