open Merlint

let file = Fpath.v "a.ml"
let other = Fpath.v "b.ml"
let edit ?(file = file) start stop text = Edit.v ~file ~start ~stop text

let apply edits content =
  match Edit.apply edits content with
  | Ok s -> s
  | Error msg -> Alcotest.failf "apply: %s" msg

(* Offsets refer to the content as given, whatever order the edits come in:
   applying them in list order would shift the second range. *)
let test_apply_original_offsets () =
  let content = "let x = f (g 1)" in
  Alcotest.(check string)
    "both applied" "let y = h (g 1)"
    (apply [ edit 4 5 "y"; edit 8 9 "h" ] content);
  Alcotest.(check string)
    "reverse order" "let yy = hh (g 1)"
    (apply [ edit 8 9 "hh"; edit 4 5 "yy" ] content)

let test_apply_insert_and_delete () =
  Alcotest.(check string) "insert" "ab!c" (apply [ edit 2 2 "!" ] "abc");
  Alcotest.(check string) "delete" "ac" (apply [ edit 1 2 "" ] "abc");
  Alcotest.(check string) "none" "abc" (apply [] "abc")

let test_apply_refuses () =
  let refused name edits content =
    match Edit.apply edits content with
    | Ok s -> Alcotest.failf "%s: applied as %S" name s
    | Error _ -> ()
  in
  refused "overlap" [ edit 0 3 "x"; edit 2 4 "y" ] "abcdef";
  refused "same insertion point" [ edit 1 1 "x"; edit 1 1 "y" ] "abc";
  refused "past the end" [ edit 2 9 "x" ] "abc"

let test_overlaps () =
  Alcotest.(check bool)
    "shared byte" true
    (Edit.overlaps (edit 0 3 "") (edit 2 4 ""));
  Alcotest.(check bool)
    "adjacent" false
    (Edit.overlaps (edit 0 2 "") (edit 2 4 ""));
  Alcotest.(check bool)
    "other file" false
    (Edit.overlaps (edit 0 3 "") (edit ~file:other 0 3 ""))

(* The finding first in order keeps its edits; a later one that touches them
   is refused whole, and so is a finding with no edit. *)
let test_select () =
  let applied, refused =
    Edit.select
      [
        ("first", [ edit 0 3 "x" ]);
        ("clash", [ edit 5 6 "y"; edit 2 4 "z" ]);
        ("none", []);
        ("last", [ edit 5 6 "w" ]);
      ]
  in
  Alcotest.(check (list string))
    "applied" [ "first"; "last" ] (List.map fst applied);
  Alcotest.(check (list string)) "refused" [ "clash"; "none" ] refused

let test_by_file () =
  let groups =
    Edit.by_file [ edit ~file:other 0 1 "b"; edit 4 5 "a"; edit 0 1 "a" ]
  in
  Alcotest.(check (list (pair string int)))
    "groups"
    [ ("a.ml", 2); ("b.ml", 1) ]
    (List.map (fun (f, es) -> (Fpath.to_string f, List.length es)) groups)

let test_invalid_range () =
  Alcotest.check_raises "stop before start"
    (Invalid_argument "Edit.v: invalid range [3, 1)") (fun () ->
      ignore (edit 3 1 ""))

let test_pp () =
  Alcotest.(check string)
    "pp" {|a.ml:1-2: "x"|}
    (Fmt.str "%a" Edit.pp (edit 1 2 "x"))

let tests =
  [
    ("apply uses original offsets", `Quick, test_apply_original_offsets);
    ("apply inserts and deletes", `Quick, test_apply_insert_and_delete);
    ("apply refuses", `Quick, test_apply_refuses);
    ("overlaps", `Quick, test_overlaps);
    ("select", `Quick, test_select);
    ("by_file", `Quick, test_by_file);
    ("invalid range", `Quick, test_invalid_range);
    ("pp", `Quick, test_pp);
  ]

let suite = ("edit", tests)
