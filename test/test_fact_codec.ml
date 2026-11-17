(* The bytes of an answer on the reader's output, as Fact_codec.encode's
   documentation lays them out. A codec that only round-trips would pass on
   any layout, so each vector is written out byte by byte. *)

module F = Merlint.Fact
module Codec = Merlint.Fact_codec

(* [Failed "x"]: constructor 2 of [answer], the string as its length 1 and its
   byte, then the empty table of type nodes. Its header is the magic, then the
   body's length, 4, in sixteen hexadecimal digits. *)
let failed_x = "\x02\x01x\x00"
let failed_x_header = "merlint-facts-30000000000000004"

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
   with no attribute and no written type, the item's attributes and its range.
   Then the table: one node, 7, described as [Nil] (7). *)
let unreachable_body table =
  "\x00\x01a\x00\x00\x01\x00\x1d" ^ loc_bytes ^ "\x07\x00\x00\x00" ^ loc_bytes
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
    {
      desc = Unreachable;
      loc;
      type_ = F.Type.v 7 Nil;
      attributes = [];
      constraints = [];
    }
  in
  (* A body of 29 bytes: 1d. *)
  let body = unreachable_body "\x01\x07\x07" in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-3000000000000001d" ^ body)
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
    (refused ("merlint-facts-2" ^ String.make 16 '0'));
  Alcotest.(check bool) "short" true (refused "merlint-facts-3");
  Alcotest.(check bool)
    "not hexadecimal" true
    (refused ("merlint-facts-3" ^ String.make 16 'z'))

(* [Signature] (3) of one item: [Value] (0) of the identifier [x], its name as
   its length 1 and its byte, stamp 0 and scope [Local] (0), then its value: of
   type node 7, [Plain] (0). Then the table: one node, 7, described as [Nil]
   (7). A body of 12 bytes: 0c. *)
let test_encode_signature () =
  let x = { F.Ident.name = "x"; stamp = 0; scope = Local } in
  let value = { F.Value.type_ = F.Type.v 7 Nil; kind = Plain } in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-3000000000000000c" ^ "\x03\x01\x00\x01x\x00\x00\x07\x00"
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
    { desc = Unreachable; loc; type_ = t; attributes = []; constraints = [] }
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

(* A polymorphic variant the compiler knows by a name, as [[< t]] or the
   expansion of [type t = [ `A ]] is: [Signature] (3) of one item, [Value] (0)
   of [x] of type node 8, [Plain] (0). Then the table of two nodes: 8 is
   [Variant] (8) of no tag, its row variable node 9, closed, and its name: the
   path [Ident] (0) of [t], stamp 0, [Local], with no argument; 9 is [Nil] (7).
   A body of 24 bytes: 18. *)
let test_encode_row_name () =
  let x = { F.Ident.name = "x"; stamp = 0; scope = Local } in
  let t = { F.Ident.name = "t"; stamp = 0; scope = Local } in
  let more = F.Type.v 9 Nil in
  let row =
    F.Type.v 8
      (Variant { tags = []; more; closed = true; name = Some (Ident t, []) })
  in
  let value = { F.Value.type_ = row; kind = Plain } in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-30000000000000018" ^ "\x03\x01\x00\x01x\x00\x00\x08\x00"
   ^ "\x02\x08\x08\x00\x09\x01\x01\x00\x01t\x00\x00\x00\x09\x07")
    (Codec.encode (F.Signature [ Value (x, value) ]))

let decoded answer =
  let encoded = Codec.encode answer in
  match
    Codec.decode
      (String.sub encoded Codec.header_length
         (String.length encoded - Codec.header_length))
  with
  | Ok a -> a
  | Error e -> Alcotest.fail e

let ident name = { F.Ident.name; stamp = 0; scope = Local }
let nil = F.Type.v 1 Nil

let core_type name : F.Core_type.t =
  {
    desc = Constr (Ident (ident name), { txt = Name name; loc }, []);
    type_ = nil;
    loc;
    attributes = [];
  }

(* What the source writes on an expression and a pattern, [(e : a :> b)] and
   [(p : c)], and on a module type, [S with type t = d], comes back from the
   wire: the written types a walk of the tree reads its references from. *)
let test_written_types () =
  let pattern : F.Pattern.t =
    {
      desc = Any;
      loc;
      type_ = nil;
      attributes = [];
      constraints = [ core_type "c" ];
    }
  in
  let e : F.Expression.t =
    {
      desc =
        Let
          ( Nonrecursive,
            [
              {
                pattern;
                expression =
                  {
                    desc = Unreachable;
                    loc;
                    type_ = nil;
                    attributes = [];
                    constraints = [];
                  };
                attributes = [];
                loc;
              };
            ],
            {
              desc = Unreachable;
              loc;
              type_ = nil;
              attributes = [];
              constraints = [ core_type "a"; core_type "b" ];
            } );
      loc;
      type_ = nil;
      attributes = [];
      constraints = [];
    }
  in
  let names =
    List.map (fun (t : F.Core_type.t) ->
        match t.desc with Constr (p, _, _) -> F.Path.name p | _ -> "?")
  in
  (match decoded (facts_of_eval e) with
  | Facts
      {
        tree =
          Implementation
            [ { desc = Eval ({ desc = Let (_, [ vb ], body); _ }, _); _ } ];
        _;
      } ->
      Alcotest.(check (list string))
        "pattern" [ "c" ]
        (names vb.pattern.constraints);
      Alcotest.(check (list string))
        "expression" [ "a"; "b" ] (names body.constraints)
  | _ -> Alcotest.fail "decoded another answer");
  let decl : F.Type_declaration.t =
    {
      id = ident "t";
      name = { txt = "t"; loc };
      params = [];
      decl =
        { params = []; kind = Abstract; manifest = Some nil; private_ = false };
      kind = Abstract;
      private_ = false;
      manifest = Some (core_type "d");
      loc;
      attributes = [];
    }
  in
  let s : F.Module_type_expr.t =
    {
      desc = Ident (Ident (ident "S"), { txt = Name "S"; loc });
      type_ = Signature [];
      loc;
      attributes = [];
    }
  in
  let declaration : F.Module_declaration.t =
    {
      id = None;
      name = { txt = Some "M"; loc };
      type_ = { s with desc = With (s, [ Type decl ]) };
      attributes = [];
      loc;
    }
  in
  match
    decoded
      (F.Facts
         {
           source = "a";
           imports = [];
           tree = Interface [ { desc = Module declaration; loc } ];
         })
  with
  | Facts
      {
        tree =
          Interface
            [
              {
                desc = Module { type_ = { desc = With (_, [ Type d ]); _ }; _ };
                _;
              };
            ];
        _;
      } ->
      Alcotest.(check (option string))
        "with type" (Some "d")
        (Option.map
           (fun (t : F.Core_type.t) ->
             match t.desc with Constr (p, _, _) -> F.Path.name p | _ -> "?")
           d.manifest)
  | _ -> Alcotest.fail "decoded another answer"

(* [Parsed] (4) of one declaration and one doc comment. The declaration: its
   name "x", [Value] (0), [loc], not deprecated, no deriving, the labels
   [[Labelled "l"]] (one, constructor 1, then "l"), not a mutable field, no
   children. The doc comment: its text "d", [loc], the offset 3 in zigzag form
   (6), and the declaration's offsets 0 and 5 (0 and 10). Then the empty table:
   34 bytes, 22 in hexadecimal. *)
let test_encode_parse () =
  let parse : F.parse =
    {
      declarations =
        [
          {
            name = "x";
            kind = Value;
            loc;
            deprecated = false;
            deriving = [];
            arg_labels = [ Labelled "l" ];
            mutable_field = false;
            children = [];
          };
        ];
      docs = [ { text = "d"; loc; offset = 3; declaration = (0, 5) } ];
    }
  in
  let body =
    "\x04\x01\x01x\x00" ^ loc_bytes ^ "\x00\x00\x01\x01\x01l\x00\x00"
    ^ "\x01\x01d" ^ loc_bytes ^ "\x06\x00\x0a" ^ "\x00"
  in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-30000000000000022" ^ body)
    (Codec.encode (F.Parsed parse));
  match Codec.decode body with
  | Ok (F.Parsed p) ->
      Alcotest.(check string)
        "decoded"
        (Codec.encode (F.Parsed parse))
        (Codec.encode (F.Parsed p))
  | Ok _ -> Alcotest.fail "decoded as another answer"
  | Error e -> Alcotest.failf "decode: %s" e

(* [Imports] (5) of two names: the list's length 2, then each string as its
   length and bytes. Then the empty table: 12 bytes, c in hexadecimal. *)
let test_encode_imports () =
  let body = "\x05\x02\x06Stdlib\x01B" ^ "\x00" in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-3000000000000000c" ^ body)
    (Codec.encode (F.Imports [ "Stdlib"; "B" ]));
  match Codec.decode body with
  | Ok (F.Imports [ "Stdlib"; "B" ]) -> ()
  | Ok _ -> Alcotest.fail "decoded as another answer"
  | Error e -> Alcotest.failf "decode: %s" e

(* [Catalogue] (6) compiled from [Some "c.ml"] (1, then the string), holding
   one nested source: "a.ml" as the module "A". Then the empty table: 16
   bytes, 10 in hexadecimal. *)
let test_encode_catalogue () =
  let catalogue : F.catalogue =
    {
      compiled_from = Some "c.ml";
      nested = [ { source = "a.ml"; name = "A" } ];
    }
  in
  let body = "\x06\x01\x04c.ml\x01\x04a.ml\x01A" ^ "\x00" in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-30000000000000010" ^ body)
    (Codec.encode (F.Catalogue catalogue));
  match Codec.decode body with
  | Ok (F.Catalogue c) ->
      Alcotest.(check (option string))
        "compiled from" (Some "c.ml") c.compiled_from;
      Alcotest.(check (list (pair string string)))
        "nested"
        [ ("a.ml", "A") ]
        (List.map (fun (n : F.Nested.t) -> (n.source, n.name)) c.nested)
  | Ok _ -> Alcotest.fail "decoded as another answer"
  | Error e -> Alcotest.failf "decode: %s" e

(* [Located] (7) of one file. Then the empty table: 8 bytes. *)
let test_encode_located () =
  let body = "\x07\x01\x04x.ml" ^ "\x00" in
  Alcotest.(check string)
    "bytes"
    ("merlint-facts-30000000000000008" ^ body)
    (Codec.encode (F.Located [ "x.ml" ]));
  match Codec.decode body with
  | Ok (F.Located [ "x.ml" ]) -> ()
  | Ok _ -> Alcotest.fail "decoded as another answer"
  | Error e -> Alcotest.failf "decode: %s" e

let suite =
  ( "fact_codec",
    [
      Alcotest.test_case "encoded imports" `Quick test_encode_imports;
      Alcotest.test_case "encoded catalogue" `Quick test_encode_catalogue;
      Alcotest.test_case "encoded located" `Quick test_encode_located;
      Alcotest.test_case "encoded parse" `Quick test_encode_parse;
      Alcotest.test_case "encoded failure" `Quick test_encode_failed;
      Alcotest.test_case "encoded facts" `Quick test_encode_facts;
      Alcotest.test_case "encoded signature" `Quick test_encode_signature;
      Alcotest.test_case "decode" `Quick test_decode;
      Alcotest.test_case "refused headers" `Quick test_refused_header;
      Alcotest.test_case "refused bodies" `Quick test_refused_body;
      Alcotest.test_case "cyclic types" `Quick test_cycle;
      Alcotest.test_case "a variant's name" `Quick test_encode_row_name;
      Alcotest.test_case "written types" `Quick test_written_types;
    ] )
