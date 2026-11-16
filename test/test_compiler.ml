(* A typed tree starts with its compiler's magic number, the [cmt_magic_number]
   that [ocamlc -config] prints: OCaml 5.4.0, 5.4.1 and the LTO 5.4.1 print
   Caml1999T036, OCaml 5.5.1 prints Caml1999T037. The vectors below are those
   values. *)

module Compiler = Merlint.Compiler

let ocaml_541 = Compiler.v ~version:"5.4.1" ~cmt_magic:"Caml1999T036"

(* What follows the magic number in a [.cmt] is the marshalled typed tree;
   [foreign] reads the header only. *)
let header magic = magic ^ "\132\149\166\190"
let magic = Alcotest.(option string)

(* An artefact OCaml 5.5.1 wrote, read by a merlint built with 5.4.1: the
   mismatch the run is refused on. A [foreign] that compares a prefix shorter
   than the version digits, or answers [None] for every header, fails here. *)
let test_newer () =
  Alcotest.check magic "5.5.1's tree" (Some "Caml1999T037")
    (Compiler.foreign ocaml_541 (header "Caml1999T037"))

let test_older () =
  Alcotest.check magic "5.3.0's tree" (Some "Caml1999T035")
    (Compiler.foreign ocaml_541 (header "Caml1999T035"))

(* 5.4.0 and 5.4.1 write one format, so one merlint reads both. *)
let test_same_format () =
  Alcotest.check magic "5.4.0's tree" None
    (Compiler.foreign ocaml_541 (header "Caml1999T036"))

(* An interface's magic number, or bytes no compiler wrote, are not a typed
   tree: what reads them is the artefact reader, not this check. *)
let test_not_a_tree () =
  Alcotest.check magic "a .cmi" None
    (Compiler.foreign ocaml_541 (header "Caml1999I037"));
  Alcotest.check magic "a short file" None (Compiler.foreign ocaml_541 "Caml");
  Alcotest.check magic "text" None
    (Compiler.foreign ocaml_541 "let x = 1\nlet y = 2\n")

(* The merlint under test reads its own compiler's trees: a [merlint] whose
   magic number is not its compiler's refuses every tree it is given. *)
let test_merlint () =
  Alcotest.(check string)
    "version" Sys.ocaml_version
    (Compiler.version Compiler.merlint);
  Alcotest.check magic "its own tree" None
    (Compiler.foreign Compiler.merlint
       (header (Compiler.cmt_magic Compiler.merlint)))

let contains ~affix s =
  if not (Astring.String.is_infix ~affix s) then
    Alcotest.failf "%S does not contain %S" s affix

let artefact = Fpath.v "_build/default/lib/.p.objs/byte/p.cmt"

let test_names_both () =
  let s =
    Compiler.mismatch ocaml_541 ~artefact ~magic:"Caml1999T037"
      ~tree:(Ok "5.5.1")
  in
  List.iter
    (fun affix -> contains ~affix s)
    [
      "OCaml 5.4.1";
      "Caml1999T036";
      "OCaml 5.5.1";
      "Caml1999T037";
      "_build/default/lib/.p.objs/byte/p.cmt";
    ]

(* When the build's compiler cannot be asked, the refusal still names the
   format the tree was written in and why the version is unknown. *)
let test_names_unknown () =
  let s =
    Compiler.mismatch ocaml_541 ~artefact ~magic:"Caml1999T037"
      ~tree:(Error "dune: no ocamlc")
  in
  List.iter
    (fun affix -> contains ~affix s)
    [ "OCaml 5.4.1"; "Caml1999T037"; "dune: no ocamlc" ]

let suite =
  ( "compiler",
    [
      Alcotest.test_case "a newer compiler's tree" `Quick test_newer;
      Alcotest.test_case "an older compiler's tree" `Quick test_older;
      Alcotest.test_case "one format, two versions" `Quick test_same_format;
      Alcotest.test_case "not a typed tree" `Quick test_not_a_tree;
      Alcotest.test_case "merlint's own compiler" `Quick test_merlint;
      Alcotest.test_case "a mismatch names both" `Quick test_names_both;
      Alcotest.test_case "an unnamed tree compiler" `Quick test_names_unknown;
    ] )
