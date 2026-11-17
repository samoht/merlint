let src = Logs.Src.create "merlint.reader" ~doc:"The typed-tree reader"

module Log = (val Logs.src_log src : Logs.LOG)

let file name =
  match List.assoc_opt name Reader_files.files with
  | Some contents -> contents
  | None -> invalid_arg ("merlint carries no reader file " ^ name)

(* A release as the shims and the versions name it: its major and minor
   numbers. *)
let release version =
  let leading_digits s =
    let n = String.length s in
    let rec stop i =
      if i < n && s.[i] >= '0' && s.[i] <= '9' then stop (i + 1) else i
    in
    String.sub s 0 (stop 0)
  in
  match String.split_on_char '.' version with
  | major :: minor :: _ -> (
      match
        (int_of_string_opt major, int_of_string_opt (leading_digits minor))
      with
      | Some major, Some minor -> Some (major, minor)
      | _ -> None)
  | _ -> None

(* [shim_5_4.ml] reads the trees of OCaml 5.4. *)
let shims =
  List.filter_map
    (fun (name, _) ->
      match Astring.String.cut ~sep:"shim_" name with
      | Some ("", rest) ->
          Option.map
            (fun r -> (r, name))
            (release
               (String.map
                  (fun c -> if c = '_' then '.' else c)
                  (Filename.remove_extension rest)))
      | _ -> None)
    Reader_files.files
  |> List.sort compare

let shim_for version =
  match shims with
  | [] -> invalid_arg "merlint carries no reader shim"
  | earliest :: _ -> (
      match release version with
      | None -> earliest
      | Some r ->
          List.fold_left
            (fun chosen ((s, _) as shim) -> if s <= r then shim else chosen)
            earliest shims)

module Source = struct
  type t = { shim : string; files : (string * string) list; digest : string }

  let before_shim =
    [
      "fact.mli";
      "fact.ml";
      "fact_codec.mli";
      "fact_codec.ml";
      "merlint_reader_conv.ml";
    ]

  let v compiler =
    let (major, minor), shim_file = shim_for (Compiler.version compiler) in
    let head =
      List.map (fun name -> (name, file name)) before_shim
      @ [ ("shim.ml", file shim_file) ]
    in
    let main = ("merlint_reader.ml", file "merlint_reader.ml") in
    let digest =
      head @ [ main ]
      |> List.concat_map (fun (name, contents) -> [ name; contents ])
      |> String.concat "\000" |> Digest.string |> Digest.to_hex
    in
    let key = Compiler.cmt_magic compiler ^ "/" ^ digest in
    let identity =
      ("merlint_reader_identity.ml", Fmt.str "let key = %S\n" key)
    in
    {
      shim = Fmt.str "%d.%d" major minor;
      files = head @ [ identity; main ];
      digest;
    }

  let shim t = t.shim
  let files t = t.files
  let digest t = t.digest
end

module Key = struct
  type t = { magic : string; digest : string }

  let v compiler source =
    { magic = Compiler.cmt_magic compiler; digest = Source.digest source }

  let path t = Fpath.(v t.magic / t.digest)
  let to_string t = t.magic ^ "/" ^ t.digest
  let equal a b = String.equal a.magic b.magic && String.equal a.digest b.digest
  let pp ppf t = Fmt.string ppf (to_string t)
end

let cache_dir getenv =
  let absolute var =
    match getenv var with
    | Some dir when dir <> "" && not (Filename.is_relative dir) ->
        Result.to_option (Fpath.of_string dir)
    | _ -> None
  in
  match absolute "XDG_CACHE_HOME" with
  | Some dir -> Some Fpath.(dir / "merlint" / "readers")
  | None ->
      Option.map
        (fun home -> Fpath.(home / ".cache" / "merlint" / "readers"))
        (absolute "HOME")

type error =
  | Unasked of string
  | No_cache
  | Compile of { compiler : Compiler.t; output : string }
  | Broken of { reader : Fpath.t; reason : string }

let pp_error ppf = function
  | Unasked reason ->
      Fmt.pf ppf "the build could not say which compiler it uses: %s" reason
  | No_cache ->
      Fmt.string ppf
        "no directory to keep merlint's readers in: neither XDG_CACHE_HOME nor \
         HOME names an absolute directory"
  | Compile { compiler; output } ->
      Fmt.pf ppf "%a does not compile merlint's reader of its typed trees:@\n%s"
        Compiler.pp compiler (String.trim output)
  | Broken { reader; reason } ->
      Fmt.pf ppf "the reader merlint compiled at %a does not run: %s" Fpath.pp
        reader reason

type compile =
  cwd:Eio.Fs.dir_ty Eio.Path.t ->
  Source.t ->
  output:string ->
  (unit, string) result

let write_files ~cwd source =
  List.iter
    (fun (name, contents) ->
      Eio.Path.save ~create:(`Or_truncate 0o644) Eio.Path.(cwd / name) contents)
    (Source.files source)

let compile mgr ~root ~compiler : compile =
 fun ~cwd source ~output ->
  write_files ~cwd source;
  Result.bind
    (Build.exec ~root mgr [ "ocamlc"; "-config-var"; "native_compiler" ])
  @@ fun native ->
  let program, library =
    if String.trim native = "true" then ("ocamlopt", "ocamlcommon.cmxa")
    else ("ocamlc", "ocamlcommon.cma")
  in
  Log.info (fun m ->
      m "compiling the reader with the %s of %a" program Compiler.pp compiler);
  Build.exec ~cwd ~root mgr
    ([ program; "-w"; "-a"; "-I"; "+compiler-libs"; library ]
    @ List.map fst (Source.files source)
    @ [ "-o"; output ])
  |> Result.map ignore

(* A reader answers [identify] with its key: anything else at its path, a
   reader cut short or of another key, is not it. *)
let identifies mgr reader key =
  match
    Eio.Process.parse_out mgr Eio.Buf_read.take_all
      [ Fpath.to_string reader; "identify" ]
  with
  | out -> String.equal (String.trim out) (Key.to_string key)
  | exception Eio.Io _ -> false

let build_name source =
  Fmt.str ".%s.build-%d-%x" (Source.digest source) (Unix.getpid ())
    (Random.bits ())

let compiled mgr ~compiler ~compile ~key ~reader ~build source =
  match compile ~cwd:build source ~output:"reader" with
  | Error output -> Error (Compile { compiler; output })
  | Ok () ->
      Eio.Path.rename Eio.Path.(build / "reader") reader;
      let path = Fpath.v (snd reader) in
      if identifies mgr path key then Ok path
      else
        Error
          (Broken
             {
               reader = path;
               reason = Fmt.str "it does not identify as %a" Key.pp key;
             })

let install ~fs mgr ~cache ~(compile : compile) compiler source =
  let key = Key.v compiler source in
  let path = Fpath.(cache // Key.path key) in
  if identifies mgr path key then Ok path
  else
    let dir = Eio.Path.(fs / Fpath.(to_string (parent path))) in
    Eio.Path.mkdirs ~exists_ok:true ~perm:0o755 dir;
    let build = Eio.Path.(dir / build_name source) in
    Eio.Path.mkdir ~perm:0o755 build;
    Fun.protect ~finally:(fun () -> Eio.Path.rmtree ~missing_ok:true build)
    @@ fun () ->
    compiled mgr ~compiler ~compile ~key
      ~reader:Eio.Path.(fs / Fpath.to_string path)
      ~build source

(* The readers this merlint compiles for a compiler writing [magic]: one per
   shim, since the compiler's version picks the shim and the version is what
   the lookup does not know. *)
let lookup ~fs ~cache magic =
  List.find_map
    (fun ((major, minor), _) ->
      let compiler =
        Compiler.v ~version:(Fmt.str "%d.%d" major minor) ~cmt_magic:magic
      in
      let path =
        Fpath.(cache // Key.path (Key.v compiler (Source.v compiler)))
      in
      if Eio.Path.is_file Eio.Path.(fs / Fpath.to_string path) then Some path
      else None)
    shims

type process = {
  await : unit -> Eio.Process.exit_status;
  requests : Eio_unix.sink_ty Eio.Resource.t;
  answers : Eio.Buf_read.t;
}

(* The readers of a run: each request takes an idle one and puts it back once
   answered, so as many requests are answered at once as readers run. Readers
   are spawned under the switch of the domain that started the first, and
   only there. *)
type pool = {
  spawn : unit -> process;
  idle : process Eio.Stream.t;
  mutable all : process list;
}

(* A reader that could not start answers every request [Failed], and records
   that one reached it. *)
type state =
  | Running of pool
  | Unstarted of { error : error; asked : bool Atomic.t }

type counts = {
  facts_answered : int Atomic.t;
  unusable_answered : int Atomic.t;
  signatures_answered : int Atomic.t;
}

(* Answers kept for the run, each under the size and modification time of the
   artefact it reads, which a build during the run changes. *)
type 'a kept = {
  lock : Mutex.t;
  table : (string, (float * int) * 'a) Hashtbl.t;
}

type t = {
  state : state;
  root : Fpath.t;
  counts : counts;
  imports_kept : (string list, Fact.unusable) result kept;
  catalogues_kept : Fact.catalogue option kept;
}

let kept () = { lock = Mutex.create (); table = Hashtbl.create 64 }

let stamp artefact =
  match Unix.stat (Fpath.to_string artefact) with
  | { Unix.st_mtime; st_size; _ } -> Some (st_mtime, st_size)
  | exception Unix.Unix_error _ -> None

let keep kept ~artefact key f =
  match stamp artefact with
  | None -> f ()
  | Some stamp -> (
      match
        Mutex.protect kept.lock (fun () -> Hashtbl.find_opt kept.table key)
      with
      | Some (seen, answer) when seen = stamp -> answer
      | Some _ | None ->
          let answer = f () in
          Mutex.protect kept.lock (fun () ->
              Hashtbl.replace kept.table key (stamp, answer));
          answer)

let counts () =
  {
    facts_answered = Atomic.make 0;
    unusable_answered = Atomic.make 0;
    signatures_answered = Atomic.make 0;
  }

let spawn ~sw mgr reader () =
  let stdin, requests = Eio_unix.pipe sw in
  let answers, stdout = Eio_unix.pipe sw in
  let process =
    Eio.Process.spawn ~sw mgr ~stdin ~stdout [ Fpath.to_string reader ]
  in
  Eio.Flow.close stdin;
  Eio.Flow.close stdout;
  {
    await = (fun () -> Eio.Process.await process);
    requests :> Eio_unix.sink_ty Eio.Resource.t;
    answers = Eio.Buf_read.of_flow ~max_size:max_int answers;
  }

let start ~sw mgr ~root reader =
  let spawn = spawn ~sw mgr reader in
  let first = spawn () in
  let idle = Eio.Stream.create max_int in
  Eio.Stream.add idle first;
  {
    state = Running { spawn; idle; all = [ first ] };
    root;
    counts = counts ();
    imports_kept = kept ();
    catalogues_kept = kept ();
  }

let readers t =
  match t.state with Running p -> List.length p.all | Unstarted _ -> 0

let widen t n =
  match t.state with
  | Unstarted _ -> ()
  | Running p ->
      for _ = List.length p.all + 1 to n do
        let process = p.spawn () in
        p.all <- process :: p.all;
        Eio.Stream.add p.idle process
      done

type stats = { facts : int; unusable : int; signatures : int }

let stats t =
  {
    facts = Atomic.get t.counts.facts_answered;
    unusable = Atomic.get t.counts.unusable_answered;
    signatures = Atomic.get t.counts.signatures_answered;
  }

let pp_stats ppf s =
  Fmt.pf ppf "facts=%d unusable=%d signatures=%d" s.facts s.unusable
    s.signatures

(* Each answer a caller receives, counted by its kind. *)
let counted t answer =
  (match answer with
  | Fact.Facts _ -> Atomic.incr t.counts.facts_answered
  | Unusable _ -> Atomic.incr t.counts.unusable_answered
  | Signature _ -> Atomic.incr t.counts.signatures_answered
  | Parsed _ | Failed _ | Imports _ | Catalogue _ | Located _ -> ());
  answer

let unstarted t =
  match t.state with
  | Running _ -> None
  | Unstarted { error; asked } -> if Atomic.get asked then Some error else None

(* One request to one reader, which nothing else asks meanwhile. A request is
   its fields on a line, followed by [contents] when it carries the bytes
   merlint reads for a source, the line then ending with their length. *)
let exchange ?contents p fields =
  let fields =
    match contents with
    | None -> fields
    | Some c -> fields @ [ string_of_int (String.length c) ]
  in
  Eio.Flow.copy_string (String.concat "\t" fields ^ "\n") p.requests;
  Option.iter (fun c -> Eio.Flow.copy_string c p.requests) contents;
  match
    Fact_codec.body_length
      (Eio.Buf_read.take Fact_codec.header_length p.answers)
  with
  | Ok n -> (
      match Fact_codec.decode (Eio.Buf_read.take n p.answers) with
      | Ok answer -> answer
      | Error reason ->
          Failed ("an answer of the reader is malformed: " ^ reason))
  | Error reason -> Fact.Failed reason
  | exception End_of_file -> Fact.Failed "the reader exited"

(* A cancelled request would leave its reader mid-answer, so the exchange
   finishes before the cancellation is seen, as the reader is still running.
   A reader that raised is in no known state and is not asked again. *)
let ask ?contents t fields =
  match t.state with
  | Unstarted { error; asked } ->
      Atomic.set asked true;
      Fmt.kstr (fun s -> Fact.Failed s) "%a" pp_error error
  | Running pool ->
      let p = Eio.Stream.take pool.idle in
      let answer = Eio.Cancel.protect (fun () -> exchange ?contents p fields) in
      Eio.Stream.add pool.idle p;
      answer

let unit_under t ~root ~artefact ~source ~contents =
  ask ~contents t [ "unit"; root; artefact; source ]

let parse t ~contents source =
  ask ~contents t [ "parse"; Fpath.to_string source ]

let signature t artefact =
  counted t (ask t [ "signature"; Fpath.to_string artefact ])

(* The worse of two reasons a candidate could not answer: a partial tree says
   the source does not compile, a stale one that a build would refresh it. *)
let worse a b =
  let rank : Fact.unusable -> int = function
    | Partial -> 2
    | Stale -> 1
    | Absent -> 0
  in
  if rank b > rank a then b else a

let first_answer candidates =
  let rec go reason = function
    | [] -> Fact.Unusable reason
    | ask :: rest -> (
        match ask () with
        | Fact.Unusable r -> go (worse reason r) rest
        | ( Facts _ | Signature _ | Parsed _ | Failed _ | Imports _
          | Catalogue _ | Located _ ) as answer ->
            answer)
  in
  go Absent candidates

(* {1 Imports} *)

let imported = function
  | Fact.Imports names -> Ok names
  | Unusable why -> Error why
  | Facts _ | Signature _ | Parsed _ | Catalogue _ | Located _ | Failed _ ->
      Error Fact.Absent

let imports t ~contents source =
  match Artefact.cmt ~root:t.root source with
  | None -> Error Fact.Absent
  | Some (root, artefact) ->
      let fields =
        [
          "imports";
          Fpath.to_string root;
          Fpath.to_string artefact;
          Fpath.to_string source;
        ]
      in
      keep t.imports_kept ~artefact
        (String.concat "\t" fields ^ "\t"
        ^ Digest.to_hex (Digest.string contents))
        (fun () -> imported (ask ~contents t fields))

let unit_imports t artefact =
  match Artefact.build_context ~root:t.root artefact with
  | None -> Error Fact.Absent
  | Some context ->
      let fields =
        [
          "unit-imports";
          Fpath.to_string t.root;
          Fpath.to_string context;
          Fpath.to_string artefact;
        ]
      in
      keep t.imports_kept ~artefact (String.concat "\t" fields) (fun () ->
          imported (ask t fields))

let object_imports t ~sources dir =
  Result.bind (Artefact.object_units ~root:t.root ~sources dir) (fun units ->
      List.fold_left
        (fun acc unit ->
          Result.bind acc (fun acc ->
              Result.map
                (fun names -> List.rev_append names acc)
                (unit_imports t unit)))
        (Ok []) units
      |> Result.map (List.sort_uniq String.compare))

(* {1 Line directives} *)

let located t ~contents file =
  match ask ~contents t [ "located"; Fpath.to_string file ] with
  | Fact.Located named ->
      List.fold_left
        (fun acc named ->
          Result.bind acc (fun files ->
              match Fpath.of_string named with
              | Error _ as e -> e
              | Ok path ->
                  let path =
                    Fpath.(parent file // path |> normalize |> rem_empty_seg)
                  in
                  if Fpath.equal path file then Ok files
                  else Ok (Fpath.Set.add path files)))
        (Ok Fpath.Set.empty) named
      |> Result.map Fpath.Set.elements
  | Failed reason -> Error (`Msg reason)
  | Facts _ | Unusable _ | Signature _ | Parsed _ | Imports _ | Catalogue _ ->
      Error (`Msg "the reader answered no locations")

(* {1 Catalogues} *)

let catalogue_of t artefact =
  keep t.catalogues_kept ~artefact (Fpath.to_string artefact) (fun () ->
      match ask t [ "catalogue"; Fpath.to_string artefact ] with
      | Fact.Catalogue c -> Some c
      | Facts _ | Unusable _ | Signature _ | Parsed _ | Imports _ | Located _
      | Failed _ ->
          None)

(* The sources a unit compiles as its modules, each resolved against the
   directory of the unit's own source, as the directive naming it is, with
   the module's name. A module located in the unit's own source is a
   submodule of an ordinary unit, which holds nothing on another source's
   behalf. *)
let nested_sources t artefact =
  match catalogue_of t artefact with
  | None | Some { compiled_from = None; _ } -> []
  | Some { compiled_from = Some recorded; nested } -> (
      match Fpath.of_string recorded with
      | Error _ -> []
      | Ok recorded ->
          let recorded = Fpath.normalize recorded in
          List.filter_map
            (fun (n : Fact.Nested.t) ->
              match Fpath.of_string n.source with
              | Error _ -> None
              | Ok path ->
                  let path =
                    Fpath.normalize
                      (if Fpath.is_rel path then Fpath.(parent recorded // path)
                       else path)
                  in
                  if Fpath.equal path recorded then None else Some (path, n.name))
            nested)

(* Structure order decides between two modules claiming one source: the
   earlier is the module the directive opened, a later claim code the
   generator wrote after it without reopening the catalogue. *)
let nested_in t file =
  let names = Artefact.names ~root:t.root ~file in
  Artefact.catalogue_units ~root:t.root file
  |> Seq.find_map (fun artefact ->
      List.find_map
        (fun (path, name) -> if names path then Some (artefact, name) else None)
        (nested_sources t artefact))

let read_file file =
  match
    In_channel.with_open_bin (Fpath.to_string file) In_channel.input_all
  with
  | contents -> Some contents
  | exception Sys_error _ -> None

(* A source Dune generates is in the build context, as its dune file declares
   it. *)
let generated source =
  let dune = Fpath.(parent source / "dune") in
  match Dune.File.of_file (Fpath.to_string dune) with
  | Error _ -> false
  | Ok file ->
      let name =
        String.capitalize_ascii (Fpath.basename (Fpath.rem_ext source))
      in
      List.exists
        (fun g -> String.equal name (String.capitalize_ascii g))
        (Dune.File.generated_modules file)

(* The source a catalogue's unit was compiled from, when the unit describes it
   as it is now and to the end: in the source tree, or in the unit's build
   context for a source Dune generates. *)
let compiled_source t artefact =
  match catalogue_of t artefact with
  | None | Some { compiled_from = None; _ } -> None
  | Some { compiled_from = Some recorded; _ } -> (
      match Fpath.of_string recorded with
      | Error _ -> None
      | Ok recorded ->
          let under root = Fpath.(normalize (root // recorded)) in
          let roots =
            if Sys.file_exists (Fpath.to_string (under t.root)) then [ t.root ]
            else if generated (under t.root) then
              Option.to_list (Artefact.build_context ~root:t.root artefact)
            else []
          in
          List.find_map
            (fun root ->
              let source = under root in
              match read_file source with
              | None -> None
              | Some contents -> (
                  match
                    ask ~contents t
                      [
                        "imports";
                        Fpath.to_string root;
                        Fpath.to_string artefact;
                        Fpath.to_string source;
                      ]
                  with
                  | Fact.Imports _ -> Some source
                  | _ -> None))
            roots)

let catalogue_source t file =
  Option.bind (nested_in t file) (fun (artefact, _) ->
      compiled_source t artefact)

(* The sources a unit compiles as modules that exist: a relative one against
   the root or the nearest ancestor of it that has it. *)
let existing ~root path =
  if Fpath.is_abs path then
    if Sys.file_exists (Fpath.to_string path) then Some path else None
  else
    let rec locate root =
      let candidate = Fpath.(normalize (root // path)) in
      if Sys.file_exists (Fpath.to_string candidate) then Some candidate
      else
        let parent = Fpath.rem_empty_seg (Fpath.parent root) in
        if Fpath.equal parent root then None else locate parent
    in
    locate root

let catalogued t file =
  match Artefact.cmt ~root:t.root file with
  | None -> []
  | Some (_, artefact) -> (
      let sources =
        nested_sources t artefact
        |> List.filter_map (fun (path, _) -> existing ~root:t.root path)
        |> List.sort_uniq Fpath.compare
      in
      match sources with
      | [] -> []
      | first :: _ -> (
          match catalogue_source t first with None -> [] | Some _ -> sources))

(* A catalogue that compiles [file] as one of its modules, and the source it
   was compiled from, which describes it as it is now. *)
let catalogue t ~root ~contents file =
  match nested_in t (Fpath.v file) with
  | None -> []
  | Some (artefact, name) -> (
      match compiled_source t artefact with
      | None -> []
      | Some catalogue ->
          [
            (fun () ->
              ask ~contents t
                [
                  "nested";
                  root;
                  Fpath.to_string artefact;
                  Fpath.to_string catalogue;
                  file;
                  name;
                ]);
          ])

let facts t ?(materialized = []) ~contents source =
  let root = Fpath.to_string t.root in
  let file = Fpath.to_string source in
  let own =
    match Artefact.cmt ~root:t.root source with
    | None -> []
    | Some (root, artefact) ->
        let root = Fpath.to_string root
        and artefact = Fpath.to_string artefact in
        [ (fun () -> unit_under t ~root ~artefact ~source:file ~contents) ]
  in
  let copies =
    List.concat_map (Artefact.copies ~source ~root:t.root) materialized
    |> List.map (fun (copy : Artefact.copy) () ->
        unit_under t
          ~root:(Fpath.to_string copy.root)
          ~artefact:(Fpath.to_string copy.cmt)
          ~source:(Fpath.to_string copy.source)
          ~contents)
  in
  counted t
    (match own @ copies with
    | [] -> first_answer (catalogue t ~root ~contents file)
    | candidates -> first_answer candidates)

let unstarted_reader ~root error =
  {
    state = Unstarted { error; asked = Atomic.make false };
    root;
    counts = counts ();
    imports_kept = kept ();
    catalogues_kept = kept ();
  }

let stop t =
  match t.state with
  | Unstarted _ -> ()
  | Running pool ->
      List.iter
        (fun p ->
          Eio.Flow.close p.requests;
          ignore (p.await ()))
        pool.all

(* A reader the cache holds is the one asked for when its first answer is the
   key its path names; anything else there, a reader cut short or of another
   key, is stopped and compiled again. *)
let cached ~sw ~fs mgr ~root ~cache magic =
  match lookup ~fs ~cache magic with
  | None -> None
  | Some path -> (
      match start ~sw mgr ~root path with
      | exception Eio.Io _ -> None
      | t -> (
          let key = magic ^ "/" ^ Fpath.basename path in
          let identity =
            match t.state with
            | Unstarted _ -> None
            | Running pool -> (
                let p = Eio.Stream.take pool.idle in
                Eio.Flow.copy_string "identify\n" p.requests;
                match Eio.Buf_read.line p.answers with
                | line ->
                    Eio.Stream.add pool.idle p;
                    Some line
                | exception (End_of_file | Eio.Io _ | Failure _) -> None)
          in
          match identity with
          | Some line when String.equal line key ->
              Log.info (fun m -> m "the cache holds the reader %s" key);
              Some t
          | Some _ | None ->
              stop t;
              None))

let of_build ~sw ~fs ?magic mgr ~root ~cache =
  let installed () =
    match cache with
    | None -> Error No_cache
    | Some cache -> (
        match Build.compiler ~root mgr with
        | Error reason -> Error (Unasked reason)
        | Ok compiler ->
            install ~fs mgr ~cache
              ~compile:(compile mgr ~root ~compiler)
              compiler (Source.v compiler))
  in
  match
    Option.bind cache (fun cache ->
        Option.bind magic (cached ~sw ~fs mgr ~root ~cache))
  with
  | Some t -> t
  | None -> (
      match installed () with
      | Ok reader -> start ~sw mgr ~root reader
      | Error error -> unstarted_reader ~root error)
