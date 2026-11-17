(* Doc_comments: the doc comments of a parse, found by the declaration each
   documents. What the reader attaches to which declaration is the parse's
   business (test_parse.ml); this is the lookup over its answer. *)

open Alcotest
module F = Merlint.Fact

let position line col offset = { F.line; col; offset }

let doc ~text ~line ~declaration : F.Doc.t =
  {
    text;
    loc =
      {
        start = position line 0 (10 * line);
        stop = position line 20 ((10 * line) + 20);
        ghost = false;
      };
    offset = (10 * line) + 4;
    declaration;
  }

let docs =
  Merlint.Doc_comments.v ~filename:"lib.mli"
    [
      doc ~text:"The type." ~line:2 ~declaration:(0, 6);
      doc ~text:"The value." ~line:4 ~declaration:(30, 46);
    ]

(* A declaration's comment is found by the declaration's own offsets, both of
   them: a lookup by its start alone would serve one declaration's comment to
   another that starts there. *)
let test_found_by_the_declaration () =
  match Merlint.Doc_comments.find docs ~start:30 ~stop:46 with
  | Some c -> check string "text" "The value." c.text
  | None -> fail "no comment for the value"

let test_other_spans_have_none () =
  check bool "same start, other end" true
    (Option.is_none (Merlint.Doc_comments.find docs ~start:30 ~stop:40));
  check bool "an undocumented declaration" true
    (Option.is_none (Merlint.Doc_comments.find docs ~start:50 ~stop:60))

(* A rule reports at the comment: its location names the file and the
   comment's own lines and columns, and its offset is where its text starts. *)
let test_comment_location () =
  match Merlint.Doc_comments.find docs ~start:0 ~stop:6 with
  | None -> fail "no comment for the type"
  | Some c ->
      check string "file" "lib.mli" c.loc.file;
      check int "line" 2 c.loc.start.line;
      check int "end column" 20 c.loc.end_.col;
      check int "text offset" 24 c.offset

let suite =
  ( "doc_comments",
    [
      test_case "found by the declaration" `Quick test_found_by_the_declaration;
      test_case "other spans have none" `Quick test_other_spans_have_none;
      test_case "comment location" `Quick test_comment_location;
    ] )
