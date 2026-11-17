(* A typed tree starts with its compiler's magic number, the [cmt_magic_number]
   that [ocamlc -config] prints: OCaml 5.4.0, 5.4.1 and the LTO 5.4.1 print
   Caml1999T036, OCaml 5.5.1 prints Caml1999T037. The vectors below are those
   values. *)

module Compiler = Merlint.Compiler

let magic = Alcotest.(option string)

(* Lines of what OCaml 5.5.1's [ocamlc -config] prints, among others: the
   compiler is its version and its typed-tree magic number, wherever they
   sit. A parser that takes [cmi_magic_number] for the typed trees' fails. *)
let config_551 =
  "version: 5.5.1\n\
   standard_library: /opt/ocaml/lib/ocaml\n\
   cmi_magic_number: Caml1999I037\n\
   cmt_magic_number: Caml1999T037\n\
   native_compiler: true\n"

let test_of_config () =
  match Compiler.of_config config_551 with
  | Error e -> Alcotest.fail e
  | Ok c ->
      Alcotest.(check string) "version" "5.5.1" (Compiler.version c);
      Alcotest.(check string) "magic" "Caml1999T037" (Compiler.cmt_magic c)

let test_of_config_missing () =
  match Compiler.of_config "version: 5.5.1\n" with
  | Ok _ -> Alcotest.fail "a config with no magic number was read"
  | Error e ->
      Alcotest.(check bool)
        "names the line" true
        (Astring.String.is_infix ~affix:"cmt_magic_number" e)

(* {1 The format of an artefact} *)

(* An artefact as [read] answers it: [len] bytes at [off], [None] past its
   end. *)
let read artefact off len =
  if off + len > String.length artefact then None
  else Some (String.sub artefact off len)

(* A value as [output_value] frames it, in the small format: the magic
   0x8495A6BE, the data's length, then three counts merlint does not read. *)
let framed data =
  let b = Buffer.create 20 in
  Buffer.add_string b "\x84\x95\xa6\xbe";
  Buffer.add_int32_be b (Int32.of_int (String.length data));
  Buffer.add_string b (String.make 12 '\000');
  Buffer.add_string b data;
  Buffer.contents b

(* The same in the big format: the magic 0x8495A6BF, four reserved bytes, the
   data's length on eight bytes, then two counts. *)
let framed_big data =
  let b = Buffer.create 32 in
  Buffer.add_string b "\x84\x95\xa6\xbf";
  Buffer.add_string b (String.make 4 '\000');
  Buffer.add_int64_be b (Int64.of_int (String.length data));
  Buffer.add_string b (String.make 16 '\000');
  Buffer.add_string b data;
  Buffer.contents b

(* The same compressed, as OCaml 5 writes an interface: the magic 0x8495A6BD,
   the header's length in the low six bits of the next byte, then the
   compressed data's length and four more counts, each a big-endian base-128
   number whose bytes but the last have their high bit set. *)
let framed_compressed data =
  let n = String.length data in
  let b = Buffer.create 16 in
  Buffer.add_string b "\x84\x95\xa6\xbd";
  Buffer.add_char b (Char.chr 11);
  Buffer.add_char b (Char.chr (0x80 lor (n lsr 7)));
  Buffer.add_char b (Char.chr (n land 0x7f));
  Buffer.add_string b "\x01\x02\x03\x04";
  Buffer.add_string b data;
  Buffer.contents b

(* A [.cmt] or [.cmti] starts with its unit's interface when the compiler
   wrote one with it: the interface's magic and values, then the typed tree's
   magic. Taking the first twelve bytes would read the interface's format,
   which is not the typed tree's. *)
let test_format () =
  let tree = "Caml1999T036" ^ framed "tree" in
  Alcotest.check magic "a typed tree alone" (Some "Caml1999T036")
    (Compiler.typed_tree_magic (read tree));
  let with_interface =
    "Caml1999I036" ^ framed "sign" ^ framed "crcs" ^ framed_big "flags" ^ tree
  in
  let compressed =
    "Caml1999I036"
    ^ framed_compressed (String.make 200 'z')
    ^ framed "crcs" ^ tree
  in
  Alcotest.check magic "after a compressed interface" (Some "Caml1999T036")
    (Compiler.typed_tree_magic (read compressed));
  Alcotest.check magic "after the interface" (Some "Caml1999T036")
    (Compiler.typed_tree_magic (read with_interface));
  Alcotest.check magic "an interface alone" None
    (Compiler.typed_tree_magic (read ("Caml1999I036" ^ framed "sign")));
  Alcotest.check magic "a value cut short" None
    (Compiler.typed_tree_magic
       (read ("Caml1999I036" ^ String.sub (framed "sign") 0 10)));
  Alcotest.check magic "not an artefact" None
    (Compiler.typed_tree_magic (read "let x = 1\nlet y = 2\n"))

let suite =
  ( "compiler",
    [
      Alcotest.test_case "of ocamlc -config" `Quick test_of_config;
      Alcotest.test_case "of a config lacking a line" `Quick
        test_of_config_missing;
      Alcotest.test_case "an artefact's format" `Quick test_format;
    ] )
