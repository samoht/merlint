(* The bytes of an answer on the reader's output, as Fact_codec.encode's
   documentation lays them out. A codec that only round-trips would pass on
   any layout, so each vector is written out byte by byte. *)

module F = Merlint.Fact
module Codec = Merlint.Fact_codec

(* [Failed "x"]: constructor 2 of [answer], the string as its length 1 and its
   byte, then the empty table of type nodes. Its header is the magic, then the
   body's length, 4, in sixteen hexadecimal digits. *)
let failed_x = "\x02\x01x\x00"
let failed_x_header = "merlint-facts-20000000000000004"

let test_encode_failed () =
  Alcotest.(check string)
    "bytes"
    (failed_x_header ^ failed_x)
    (Codec.encode (F.Failed "x"))

(* A range from line 1, column 0, to line 1, column 0: the integers 1, 0, 0 in
   zigzag form are 2, 0, 0, twice, then [false]. *)
let loc_bytes = "\x02\x00\x00\x02\x00\x00\x00"

(* [Facts] (0) of source "a", no import, an implementation (0) of one item:
   [Eval] (0) of the expression [Unreachable] (29) at [loc], of type node 7,
   with no attribute, the item's attributes and its range. Then the table: one
   node, 7, described as [Nil] (7). *)
let unreachable_body table =
  "\x00\x01a\x00\x00\x01\x00\x1d" ^ loc_bytes ^ "\x07\x00\x00" ^ loc_bytes
  ^ table

let pos = { F.line = 1; col = 0; offset = 0 }
let loc = { F.start = pos; stop = pos; ghost = false }

let facts_of_eval (e : F.Expression.t) =
  F.Facts
    {
      source = "a";
      imports = [];
      tree = Implementation [ { desc = Eval (e, []); loc } ];
    }

let test_encode_facts () =
  let e : F.Expression.t =
    { desc = Unreachable; loc; type_ = F.Type.v 7 Nil; attributes = [] }
  in
  (* A body of 28 bytes: 1c. *)
  let body = unreachable_body "\x01\x07\x07" in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-2000000000000001c" ^ body)
    (Codec.encode (facts_of_eval e))

let test_decode () =
  let encoded = failed_x_header ^ failed_x in
  let head = String.sub encoded 0 Codec.header_length in
  match Codec.body_length head with
  | Error e -> Alcotest.fail e
  | Ok n -> (
      Alcotest.(check int) "length" 4 n;
      match Codec.decode (String.sub encoded Codec.header_length n) with
      | Ok (Failed "x") -> ()
      | Ok _ -> Alcotest.fail "decoded another answer"
      | Error e -> Alcotest.fail e)

(* A header of another format, or a length that does not parse, is refused
   before a byte of the body is read. *)
let test_refused_header () =
  let refused h =
    match Codec.body_length h with Ok _ -> false | Error _ -> true
  in
  Alcotest.(check bool)
    "another magic" true
    (refused ("merlint-facts-1" ^ String.make 16 '0'));
  Alcotest.(check bool) "short" true (refused "merlint-facts-2");
  Alcotest.(check bool)
    "not hexadecimal" true
    (refused ("merlint-facts-2" ^ String.make 16 'z'))

(* [Signature] (3) of one item: [Value] (0) of the identifier [x], its name as
   its length 1 and its byte, stamp 0 and scope [Local] (0), then its value: of
   type node 7, [Plain] (0). Then the table: one node, 7, described as [Nil]
   (7). A body of 12 bytes: 0c. *)
let test_encode_signature () =
  let x = { F.Ident.name = "x"; stamp = 0; scope = Local } in
  let value = { F.Value.type_ = F.Type.v 7 Nil; kind = Plain } in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-2000000000000000c" ^ "\x03\x01\x00\x01x\x00\x00\x07\x00"
   ^ "\x01\x07\x07")
    (Codec.encode (F.Signature [ Value (x, value) ]))

(* A body that is not one answer is refused, each for its own reason. A decoder
   that trusted its input would read past the end, build a node with no
   description, or keep the second description of a node. *)
let test_refused_body () =
  let refused name body =
    match Codec.decode body with
    | Error _ -> ()
    | Ok _ -> Alcotest.failf "%s: decoded" name
  in
  refused "constructor out of range" "\x04";
  refused "bytes missing" "\x02\x05x\x00";
  refused "bytes left over" (failed_x ^ "\x00");
  refused "a node not in the table" (unreachable_body "\x00");
  refused "a node twice in the table" (unreachable_body "\x02\x07\x07\x07\x07");
  refused "an integer too long" ("\x02" ^ String.make 10 '\xff');
  match Codec.decode (unreachable_body "\x01\x07\x07") with
  | Ok _ -> ()
  | Error e -> Alcotest.failf "the well-formed body: %s" e

(* A type is a graph: a cycle the reader tied, ['a -> 'a as 'a], is one node
   after an answer is encoded and decoded, not a copy of it. *)
let test_cycle () =
  let t = F.Type.v 1 (Other []) in
  F.Type.set t (Arrow (Nolabel, t, t));
  let e : F.Expression.t =
    { desc = Unreachable; loc; type_ = t; attributes = [] }
  in
  let encoded = Codec.encode (facts_of_eval e) in
  let body =
    String.sub encoded Codec.header_length
      (String.length encoded - Codec.header_length)
  in
  match Codec.decode body with
  | Ok (Facts { tree = Implementation [ { desc = Eval (e, _); _ } ]; _ }) -> (
      let t' = e.type_ in
      match t'.desc with
      | Arrow (_, a, b) ->
          Alcotest.(check bool) "argument is the node" true (a == t');
          Alcotest.(check bool) "result is the node" true (b == t')
      | _ -> Alcotest.fail "not an arrow")
  | Ok _ -> Alcotest.fail "decoded another answer"
  | Error e -> Alcotest.fail e

let suite =
  ( "fact_codec",
    [
      Alcotest.test_case "encoded failure" `Quick test_encode_failed;
      Alcotest.test_case "encoded facts" `Quick test_encode_facts;
      Alcotest.test_case "encoded signature" `Quick test_encode_signature;
      Alcotest.test_case "decode" `Quick test_decode;
      Alcotest.test_case "refused headers" `Quick test_refused_header;
      Alcotest.test_case "refused bodies" `Quick test_refused_body;
      Alcotest.test_case "cyclic types" `Quick test_cycle;
    ] )
