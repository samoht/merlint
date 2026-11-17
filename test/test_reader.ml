(* The reader merlint compiles with a tree's compiler, and the cache it keeps
   compiled readers in. The magic numbers are those [ocamlc -config] prints as
   [cmt_magic_number]: Caml1999T035 for OCaml 5.3.0, Caml1999T036 for 5.4.0
   and 5.4.1, Caml1999T037 for 5.5.1. *)

module Reader = Merlint.Reader
module Compiler = Merlint.Compiler

let ocaml_530 = Compiler.v ~version:"5.3.0" ~cmt_magic:"Caml1999T035"
let ocaml_540 = Compiler.v ~version:"5.4.0" ~cmt_magic:"Caml1999T036"
let ocaml_541 = Compiler.v ~version:"5.4.1" ~cmt_magic:"Caml1999T036"
let ocaml_551 = Compiler.v ~version:"5.5.1" ~cmt_magic:"Caml1999T037"

(* {1 The source} *)

(* Each compiler compiles the shim of the latest release not after its own, so
   a release the shims predate still gets one. *)
let test_shim () =
  let shim version =
    Reader.Source.(shim (v (Compiler.v ~version ~cmt_magic:"Caml1999T099")))
  in
  Alcotest.(check string) "5.3.0" "5.3" (shim "5.3.0");
  Alcotest.(check string) "5.4.1" "5.4" (shim "5.4.1");
  Alcotest.(check string) "5.4.1+options" "5.4" (shim "5.4.1+options");
  Alcotest.(check string) "5.5.1" "5.5" (shim "5.5.1");
  Alcotest.(check string) "5.6.0, after every shim" "5.5" (shim "5.6.0");
  Alcotest.(check string) "5.2.0, before every shim" "5.3" (shim "5.2.0")

(* The program is the fact definitions, the converters, one shim and the main
   module, in the order the compiler takes them; its identity is the last file
   the main module reads. *)
let test_files () =
  let names = List.map fst (Reader.Source.files (Reader.Source.v ocaml_541)) in
  Alcotest.(check (list string))
    "files"
    [
      "fact.mli";
      "fact.ml";
      "fact_codec.mli";
      "fact_codec.ml";
      "merlint_reader_conv.ml";
      "shim.ml";
      "merlint_reader_identity.ml";
      "merlint_reader.ml";
    ]
    names

(* The digest is of the files: the 5.4 and 5.5 programs differ by their shim. *)
let test_digest () =
  let digest c = Reader.Source.(digest (v c)) in
  Alcotest.(check string)
    "5.4.0 and 5.4.1" (digest ocaml_540) (digest ocaml_541);
  Alcotest.(check bool)
    "5.4 and 5.5" false
    (String.equal (digest ocaml_541) (digest ocaml_551))

(* {1 The key} *)

let key c = Reader.Key.v c (Reader.Source.v c)

(* Two releases that write one format share a reader; two formats never do,
   even when their programs had the same source. *)
let test_key () =
  Alcotest.(check bool)
    "5.4.0 and 5.4.1" true
    (Reader.Key.equal (key ocaml_540) (key ocaml_541));
  Alcotest.(check bool)
    "5.3.0 and 5.4.1" false
    (Reader.Key.equal (key ocaml_530) (key ocaml_541));
  let source = Reader.Source.v ocaml_541 in
  Alcotest.(check bool)
    "one source, two formats" false
    (Reader.Key.equal
       (Reader.Key.v ocaml_541 source)
       (Reader.Key.v ocaml_551 source))

let test_key_path () =
  let source = Reader.Source.v ocaml_541 in
  let digest = Reader.Source.digest source in
  let key = Reader.Key.v ocaml_541 source in
  Alcotest.(check string)
    "path" ("Caml1999T036/" ^ digest)
    (Fpath.to_string (Reader.Key.path key));
  Alcotest.(check string)
    "identity" ("Caml1999T036/" ^ digest) (Reader.Key.to_string key);
  (* The program carries its identity, so a reader says which it is. *)
  let identity =
    List.assoc "merlint_reader_identity.ml" (Reader.Source.files source)
  in
  Alcotest.(check bool)
    "the program names its key" true
    (Astring.String.is_infix ~affix:(Reader.Key.to_string key) identity)

(* {1 The cache directory} *)

let test_cache_dir () =
  let dir env =
    Option.map Fpath.to_string
      (Reader.cache_dir (fun v -> List.assoc_opt v env))
  in
  Alcotest.(check (option string))
    "XDG_CACHE_HOME" (Some "/x/merlint/readers")
    (dir [ ("XDG_CACHE_HOME", "/x"); ("HOME", "/h") ]);
  Alcotest.(check (option string))
    "relative XDG_CACHE_HOME is ignored" (Some "/h/.cache/merlint/readers")
    (dir [ ("XDG_CACHE_HOME", "x"); ("HOME", "/h") ]);
  Alcotest.(check (option string))
    "HOME" (Some "/h/.cache/merlint/readers")
    (dir [ ("HOME", "/h") ]);
  Alcotest.(check (option string)) "neither" None (dir [ ("HOME", "h") ])

(* {1 Installing} *)

(* A compile that writes a reader answering [identify] with [says], counting
   its calls. A real reader prints its key the same way. *)
let fake_compile ?(says = fun key -> key) ~calls key : Reader.compile =
 fun ~cwd _source ~output ->
  incr calls;
  Eio.Path.save ~create:(`Or_truncate 0o755)
    Eio.Path.(cwd / output)
    (Fmt.str "#!/bin/sh\necho '%s'\n" (says key));
  Ok ()

let with_cache f =
  Eio_main.run @@ fun env ->
  let fs = Eio.Stdenv.fs env in
  let mgr = Eio.Stdenv.process_mgr env in
  let tmp = Filename.get_temp_dir_name () in
  let cache =
    Fpath.(
      v tmp
      / Fmt.str "merlint-reader-test-%d-%d" (Unix.getpid ()) (Random.bits ()))
  in
  Fun.protect
    ~finally:(fun () ->
      Eio.Path.rmtree ~missing_ok:true Eio.Path.(fs / Fpath.to_string cache))
    (fun () -> f ~fs ~mgr ~cache)

let entries ~fs dir =
  match Eio.Path.read_dir Eio.Path.(fs / Fpath.to_string dir) with
  | entries -> List.sort String.compare entries
  | exception Eio.Io _ -> []

let installed = function
  | Ok path -> path
  | Error e -> Alcotest.failf "install: %a" Reader.pp_error e

(* The first run on a compiler compiles its reader; the next one finds it
   whole and compiles nothing. The directory holds the reader and nothing the
   build left: a count of files would miss a reader compiled in place. *)
let test_install_once () =
  with_cache @@ fun ~fs ~mgr ~cache ->
  let source = Reader.Source.v ocaml_541 in
  let key = Reader.Key.v ocaml_541 source in
  let calls = ref 0 in
  let compile = fake_compile ~calls (Reader.Key.to_string key) in
  let first =
    installed (Reader.install ~fs mgr ~cache ~compile ocaml_541 source)
  in
  Alcotest.(check string)
    "path"
    (Fpath.to_string Fpath.(cache // Reader.Key.path key))
    (Fpath.to_string first);
  Alcotest.(check int) "compiled once" 1 !calls;
  let second =
    installed (Reader.install ~fs mgr ~cache ~compile ocaml_541 source)
  in
  Alcotest.(check string)
    "same reader" (Fpath.to_string first) (Fpath.to_string second);
  Alcotest.(check int) "not compiled again" 1 !calls;
  Alcotest.(check (list string))
    "nothing beside it"
    [ Reader.Source.digest source ]
    (entries ~fs (Fpath.parent first))

(* A reader cut short by a crash, or overwritten by anything, does not
   identify: it is compiled again and replaced. *)
let test_corrupt () =
  with_cache @@ fun ~fs ~mgr ~cache ->
  let source = Reader.Source.v ocaml_541 in
  let key = Reader.Key.v ocaml_541 source in
  let calls = ref 0 in
  let compile = fake_compile ~calls (Reader.Key.to_string key) in
  let path =
    installed (Reader.install ~fs mgr ~cache ~compile ocaml_541 source)
  in
  Eio.Path.save ~create:(`Or_truncate 0o755)
    Eio.Path.(fs / Fpath.to_string path)
    "\000\001garbage";
  let again =
    installed (Reader.install ~fs mgr ~cache ~compile ocaml_541 source)
  in
  Alcotest.(check int) "compiled again" 2 !calls;
  Alcotest.(check string)
    "replaced in place" (Fpath.to_string path) (Fpath.to_string again);
  Alcotest.(check string)
    "the replacement is a reader" "#!/bin/sh"
    (List.hd
       (String.split_on_char '\n'
          (Eio.Path.load Eio.Path.(fs / Fpath.to_string again))))

(* A reader of another key at the path, which a stale install or another
   merlint left, is replaced by this one. *)
let test_stale () =
  with_cache @@ fun ~fs ~mgr ~cache ->
  let source = Reader.Source.v ocaml_541 in
  let key = Reader.Key.to_string (Reader.Key.v ocaml_541 source) in
  let calls = ref 0 in
  let stale = fake_compile ~says:(fun _ -> "Caml1999T036/stale") ~calls key in
  (* A broken compile installs the stale reader and reports it. *)
  (match Reader.install ~fs mgr ~cache ~compile:stale ocaml_541 source with
  | Error (Reader.Broken _) -> ()
  | Ok _ -> Alcotest.fail "a reader of another key was accepted"
  | Error e -> Alcotest.failf "unexpected: %a" Reader.pp_error e);
  let compile = fake_compile ~calls key in
  let _ = installed (Reader.install ~fs mgr ~cache ~compile ocaml_541 source) in
  Alcotest.(check int) "the stale reader was replaced" 2 !calls

(* A compiler that refuses the reader is reported with what it said, and leaves
   nothing in the cache. *)
let test_compile_error () =
  with_cache @@ fun ~fs ~mgr ~cache ->
  let source = Reader.Source.v ocaml_551 in
  let compile : Reader.compile =
   fun ~cwd:_ _ ~output:_ ->
    Error "File \"shim.ml\", line 1: Error: Unbound module"
  in
  (match Reader.install ~fs mgr ~cache ~compile ocaml_551 source with
  | Error (Reader.Compile { compiler; output }) ->
      Alcotest.(check bool)
        "the compiler" true
        (Compiler.equal compiler ocaml_551);
      Alcotest.(check bool)
        "what it said" true
        (Astring.String.is_infix ~affix:"Unbound module" output)
  | Ok _ -> Alcotest.fail "a refused compile installed a reader"
  | Error e -> Alcotest.failf "unexpected: %a" Reader.pp_error e);
  Alcotest.(check (list string))
    "nothing left" []
    (entries ~fs Fpath.(cache / "Caml1999T037"))

(* Two runs that both find no reader both compile one; each renames its own
   onto the path, so the path holds a whole reader whichever wins. *)
let test_concurrent () =
  with_cache @@ fun ~fs ~mgr ~cache ->
  let source = Reader.Source.v ocaml_541 in
  let key = Reader.Key.to_string (Reader.Key.v ocaml_541 source) in
  let calls = ref 0 in
  let compile : Reader.compile =
   fun ~cwd source ~output ->
    Eio.Fiber.yield ();
    fake_compile ~calls key ~cwd source ~output
  in
  let a, b =
    Eio.Fiber.pair
      (fun () -> Reader.install ~fs mgr ~cache ~compile ocaml_541 source)
      (fun () -> Reader.install ~fs mgr ~cache ~compile ocaml_541 source)
  in
  let a = installed a and b = installed b in
  Alcotest.(check string) "one path" (Fpath.to_string a) (Fpath.to_string b);
  Alcotest.(check (list string))
    "one reader, no build left"
    [ Reader.Source.digest source ]
    (entries ~fs (Fpath.parent a))

(* {1 A reader that could not start} *)

(* A run starts its reader before any rule runs, and a rule that reads no facts
   must not be refused for a reader nobody asks. A reader that could not start
   records why; it says so once a request has reached it, and answers that
   request [Failed]. A source with no typed tree sends no request, so it leaves
   the reader unasked. *)
let test_unstarted () =
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let fs = Eio.Stdenv.fs env in
  let mgr = Eio.Stdenv.process_mgr env in
  let root = Fpath.v (Filename.get_temp_dir_name ()) in
  let reader = Reader.of_build ~sw ~fs mgr ~root ~cache:None in
  let unstarted () =
    Option.map (Fmt.str "%a" Reader.pp_error) (Reader.unstarted reader)
  in
  Alcotest.(check (option string)) "unasked" None (unstarted ());
  (match Reader.facts reader ~contents:"" Fpath.(root / "no-such-unit.ml") with
  | Merlint.Fact.Unusable Absent -> ()
  | _ -> Alcotest.fail "a source with no typed tree was asked of the reader");
  Alcotest.(check (option string)) "no request reached it" None (unstarted ());
  (match Reader.signature reader Fpath.(root / "lib.cmti") with
  | Merlint.Fact.Failed _ -> ()
  | _ -> Alcotest.fail "a reader that did not start answered");
  Alcotest.(check (option string))
    "asked"
    (Fmt.kstr Option.some "%a" Reader.pp_error Reader.No_cache)
    (unstarted ());
  Reader.stop reader

(* {1 Finding a reader by format} *)

(* A run reads the format of its typed trees from their first bytes, and finds
   the reader the cache holds for that format without asking the build which
   compiler it uses: the reader is the one this merlint compiles for a
   compiler writing that format. *)
let test_lookup () =
  with_cache @@ fun ~fs ~mgr ~cache ->
  Alcotest.(check (option string))
    "an empty cache" None
    (Option.map Fpath.to_string (Reader.lookup ~fs ~cache "Caml1999T036"));
  let source = Reader.Source.v ocaml_541 in
  let key = Reader.Key.v ocaml_541 source in
  let calls = ref 0 in
  let compile = fake_compile ~calls (Reader.Key.to_string key) in
  let path =
    installed (Reader.install ~fs mgr ~cache ~compile ocaml_541 source)
  in
  Alcotest.(check (option string))
    "the format's reader"
    (Some (Fpath.to_string path))
    (Option.map Fpath.to_string (Reader.lookup ~fs ~cache "Caml1999T036"));
  Alcotest.(check (option string))
    "another format" None
    (Option.map Fpath.to_string (Reader.lookup ~fs ~cache "Caml1999T037"))

(* {1 Readers in parallel} *)

(* A reader that answers each request [Failed "ok"] once [gate] exists, after
   recording, as a file named by its process id, that a request reached it. *)
let gated_reader ~fs dir =
  let answer = Merlint.Fact_codec.encode (Merlint.Fact.Failed "ok") in
  Eio.Path.save ~create:(`Or_truncate 0o644)
    Eio.Path.(fs / Fpath.(to_string (dir / "answer")))
    answer;
  let reader = Fpath.(dir / "reader") in
  Eio.Path.save ~create:(`Or_truncate 0o755)
    Eio.Path.(fs / Fpath.to_string reader)
    (Fmt.str
       "#!/bin/sh\n\
        while read line; do\n\
       \  touch '%a/got.'$$\n\
       \  while [ ! -e '%a/gate' ]; do sleep 0.01; done\n\
       \  cat '%a/answer'\n\
        done\n"
       Fpath.pp dir Fpath.pp dir Fpath.pp dir);
  reader

let got ~fs dir =
  List.filter
    (fun name -> Astring.String.is_prefix ~affix:"got." name)
    (entries ~fs dir)

(* A run as wide as [n] domains runs [n] readers, and [n] requests made at once
   each reach a reader before any is answered: one reader asked by every
   domain, as a lock around one process does, would hold all but the first
   until the first is answered, and the gate below would never open. *)
let test_widen () =
  with_cache @@ fun ~fs ~mgr ~cache ->
  Eio.Path.mkdirs ~perm:0o755 Eio.Path.(fs / Fpath.to_string cache);
  let n = 3 in
  let reader = gated_reader ~fs cache in
  Eio.Switch.run @@ fun sw ->
  let t = Reader.start ~sw mgr ~root:cache reader in
  Alcotest.(check int) "one reader started" 1 (Reader.readers t);
  Reader.widen t n;
  Alcotest.(check int) "as many readers as domains" n (Reader.readers t);
  let answers, () =
    Eio.Fiber.pair
      (fun () ->
        Eio.Fiber.List.map
          (fun i -> Reader.signature t Fpath.(cache / Fmt.str "u%d.cmti" i))
          (List.init n Fun.id))
      (fun () ->
        let deadline = Unix.gettimeofday () +. 5. in
        let rec wait () =
          if List.length (got ~fs cache) >= n then ()
          else if Unix.gettimeofday () > deadline then ()
          else (
            Eio_unix.sleep 0.01;
            wait ())
        in
        wait ();
        (* The gate opens whatever happened, so a request held behind
           another is answered and the case fails rather than hangs. *)
        Eio.Path.save ~create:(`Or_truncate 0o644)
          Eio.Path.(fs / Fpath.(to_string (cache / "gate")))
          "")
  in
  Alcotest.(check int)
    "each request reached its own reader" n
    (List.length (got ~fs cache));
  List.iter
    (function
      | Merlint.Fact.Failed "ok" -> ()
      | _ -> Alcotest.fail "a request was not answered by a reader")
    answers;
  Reader.stop t

(* {1 Units}

   What the reader reads of a built tree's units besides their facts, with the
   compiler that built the tree: the units a unit imports and the files a
   source's line directives name. *)

let library =
  [
    ("lib/dune", "(library (name lib))\n");
    ("lib/a.ml", "let x = B.y + 1\n");
    ("lib/b.ml", "let y = 2\n");
  ]

let read p path =
  In_channel.with_open_bin (Built_project.file p path) In_channel.input_all

let imports p ?contents path =
  let contents = match contents with Some c -> c | None -> read p path in
  Reader.imports (Built_project.reader p) ~contents
    (Fpath.v (Built_project.file p path))

let unusable =
  Alcotest.testable
    (Fmt.of_to_string (function
      | Merlint.Fact.Absent -> "absent"
      | Stale -> "stale"
      | Partial -> "partial"))
    ( = )

let names = Alcotest.(result (list string) unusable)

(* A unit of the wrapped library [lib] reads its sibling through the alias
   [Lib__B], the linker-level name the compiler records. A reading that
   returned another unit's imports, or none, would miss [Lib__B] in [a] or find
   it in [b]. *)
let test_imports () =
  Built_project.with_project library @@ fun p ->
  match (imports p "lib/a.ml", imports p "lib/b.ml") with
  | Ok a, Ok b ->
      Alcotest.check Alcotest.bool "a imports its sibling" true
        (List.mem "Lib__B" a);
      Alcotest.check Alcotest.bool "a imports the standard library" true
        (List.mem "Stdlib" a);
      Alcotest.check Alcotest.bool "b does not import a" false
        (List.mem "Lib__A" b)
  | Error _, _ | _, Error _ -> Alcotest.fail "a built unit has no imports"

(* The unit describes the bytes merlint reads: other bytes are other source. *)
let test_imports_of_other_bytes () =
  Built_project.with_project library @@ fun p ->
  Alcotest.check names "edited" (Error Merlint.Fact.Stale)
    (imports p ~contents:"let x = 3\n" "lib/a.ml");
  Alcotest.check names "no unit" (Error Merlint.Fact.Absent)
    (imports p ~contents:"" "lib/c.ml")

(* An object directory's imports are its units', each read against the source
   it records, whatever source file asked. *)
let test_object_imports () =
  Built_project.with_project library @@ fun p ->
  let reader = Built_project.reader p in
  let dir = Fpath.v (Built_project.file p "lib/.lib.objs") in
  let sources =
    List.map
      (fun f -> Fpath.v (Built_project.file p f))
      [ "lib/a.ml"; "lib/b.ml" ]
  in
  match Reader.object_imports reader ~sources dir with
  | Ok imported ->
      Alcotest.check Alcotest.bool "a unit's sibling" true
        (List.mem "Lib__B" imported);
      Alcotest.check Alcotest.bool "sorted, once each" true
        (List.sort_uniq String.compare imported = imported)
  | Error _ -> Alcotest.fail "a built object directory has no imports"

let test_object_imports_of_an_unbuilt_source () =
  Built_project.with_project library @@ fun p ->
  let reader = Built_project.reader p in
  let dir = Fpath.v (Built_project.file p "lib/.lib.objs") in
  Alcotest.check names "a source the directory holds no unit of"
    (Error Merlint.Fact.Absent)
    (Reader.object_imports reader
       ~sources:[ Fpath.v (Built_project.file p "lib/c.ml") ]
       dir)

(* OCaml manual, Lexical conventions, Line number directives: the lexer
   changes locations only for a directive, never for its spelling inside a
   string or a comment. *)
let test_located () =
  Built_project.with_project [] @@ fun p ->
  let file = Fpath.v "/project/lib/catalogue.ml" in
  let contents =
    {|let literal = "# 1 \"false.ml\""
(* # 1 "comment.ml" *)
module First = struct
# 1 "inputs/first.ml"
let value = 1
end
module Second = struct
# 1 "inputs/second.ml"
let value = 2
end
|}
  in
  match Reader.located (Built_project.reader p) ~contents file with
  | Ok paths ->
      Alcotest.check
        Alcotest.(list string)
        "only lexer locations, resolved beside the owner"
        [ "/project/lib/inputs/first.ml"; "/project/lib/inputs/second.ml" ]
        (List.map Fpath.to_string paths)
  | Error (`Msg e) -> Alcotest.failf "located: %s" e

let suite =
  ( "reader",
    [
      Alcotest.test_case "shim" `Quick test_shim;
      Alcotest.test_case "files" `Quick test_files;
      Alcotest.test_case "digest" `Quick test_digest;
      Alcotest.test_case "key" `Quick test_key;
      Alcotest.test_case "key path" `Quick test_key_path;
      Alcotest.test_case "cache dir" `Quick test_cache_dir;
      Alcotest.test_case "install once" `Quick test_install_once;
      Alcotest.test_case "corrupt" `Quick test_corrupt;
      Alcotest.test_case "stale" `Quick test_stale;
      Alcotest.test_case "compile error" `Quick test_compile_error;
      Alcotest.test_case "concurrent" `Quick test_concurrent;
      Alcotest.test_case "unstarted" `Quick test_unstarted;
      Alcotest.test_case "lookup" `Quick test_lookup;
      Alcotest.test_case "widen" `Quick test_widen;
      Alcotest.test_case "imports" `Quick test_imports;
      Alcotest.test_case "imports of other bytes" `Quick
        test_imports_of_other_bytes;
      Alcotest.test_case "object imports" `Quick test_object_imports;
      Alcotest.test_case "object imports of an unbuilt source" `Quick
        test_object_imports_of_an_unbuilt_source;
      Alcotest.test_case "located" `Quick test_located;
    ] )
