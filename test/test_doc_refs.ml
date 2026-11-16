(** Tests for the Doc_refs module. *)

module D = Merlint.Doc_refs

let pp_ref ppf = function
  | D.Link { line; dest } -> Fmt.pf ppf "%d link %s" line dest
  | D.Path { line; path; cite = None } -> Fmt.pf ppf "%d path %s" line path
  | D.Path { line; path; cite = Some (D.Lines (a, b)) } ->
      Fmt.pf ppf "%d path %s:%d-%d" line path a b
  | D.Path { line; path; cite = Some (D.Name n) } ->
      Fmt.pf ppf "%d path %s:%s" line path n

let refs kind text = List.map (Fmt.str "%a" pp_ref) (D.refs kind text)

let test_markdown () =
  let text =
    "# T\n\
     See [a](a.md#x), ![i](img/i.png) and `lib/foo.ml:12-20`.\n\
     A name `lib/foo.ml:decode`, a word `foo`, a URL `https://x.org/a`.\n\
     [`lib/bar.ml`](lib/bar.ml)\n\
     [ref]: doc/ref.md\n\
     [^note]: a footnote, not a link\n\
     <!-- [hidden](h.md) -->\n\
     ```sh\n\
     cat `lib/fenced.ml` [x](fenced.md)\n\
     ```\n\
     After `a/b/`.\n"
  in
  Alcotest.(check (list string))
    "references outside fences and comments"
    [
      "2 path lib/foo.ml:12-20";
      "2 link a.md#x";
      "2 link img/i.png";
      "3 path lib/foo.ml:decode";
      "4 link lib/bar.ml";
      "5 link doc/ref.md";
      "11 path a/b/";
    ]
    (refs D.Markdown text)

(* A heading that is a path alone and opens a fenced block titles the file the
   fence shows, an example the page carries: neither it nor a later mention of
   the same path is read. A heading path over prose, or a citation over a
   fence, still names the tree's file. *)
let test_captions () =
  let text =
    "### `test/cram/helpers.sh`\n\n\
     ```sh\n\
     export PATH\n\
     ```\n\
     It sources `test/cram/helpers.sh` before `test/cram/run.t`.\n\
     ## `lib/gone.ml`\n\
     The module that was.\n\
     ## `lib/foo.ml:decode`\n\
     ```ocaml\n\
     let decode x = x\n\
     ```\n"
  in
  Alcotest.(check (list string))
    "a fence's title is not a reference"
    [
      "6 path test/cram/run.t"; "7 path lib/gone.ml"; "9 path lib/foo.ml:decode";
    ]
    (refs D.Markdown text)

let test_odoc () =
  Alcotest.(check (list string))
    "odoc links" [ "2 link guide.mld" ]
    (refs D.Odoc "{0 T}\nSee {{:guide.mld} the guide} and {!Foo.bar}.\n")

let test_split_dest () =
  let check name d expected =
    Alcotest.(check (option (pair string string)))
      name expected (D.split_dest d)
  in
  check "plain" "a/b.md" (Some ("a/b.md", ""));
  check "fragment" "a.md#Some%20Thing" (Some ("a.md", "Some Thing"));
  check "self" "#x" (Some ("", "x"));
  check "query" "a.md?raw=1#y" (Some ("a.md", "y"));
  check "scheme" "https://x.org/a.md" None;
  check "mailto" "mailto:a@b.c" None;
  check "root" "/docs/a.md" None

let test_anchors () =
  let text =
    "# Getting started\n\
     ## Getting started\n\
     ## The `foo` [bar](x.md) *baz*\n\
     ## \xe2\x9a\x99\xef\xb8\x8f Install and use\n\
     Setext\n\
     ======\n\
     <a id=\"Custom\"></a>\n\
     ```\n\
     # not a heading\n\
     ```\n"
  in
  Alcotest.(check (list string))
    "slugs, duplicates and ids"
    [
      "getting-started";
      "getting-started-1";
      "the-foo-bar-baz";
      "-install-and-use";
      "setext";
      "custom";
    ]
    (D.anchors text);
  Alcotest.(check string)
    "an emoji fragment" "-install-and-use"
    (D.fragment "\xef\xb8\x8f-install-and-use")

let test_defines () =
  let ml =
    "let decode x = x\ntype 'a t = 'a list\n| Leaf\nmodule M = struct end\n"
  in
  let yes name =
    Alcotest.(check bool) name true (D.defines ~ocaml:true ~name ml)
  in
  yes "decode";
  yes "t";
  yes "Leaf";
  yes "M";
  Alcotest.(check bool)
    "a use is not a definition" false
    (D.defines ~ocaml:true ~name:"x" "let f = x + 1\n");
  Alcotest.(check bool)
    "a word elsewhere" true
    (D.defines ~ocaml:false ~name:"main" "def main():\n")

let test_line_count () =
  Alcotest.(check (list int))
    "lines" [ 0; 1; 1; 2 ]
    (List.map D.line_count [ ""; "a"; "a\n"; "a\nb" ])

(* A page's anchors are a function of its text, so a run that links into a
   page many times reads it for them once. The count is of the texts asked,
   beside the answers: a memo that keeps the wrong page's anchors passes a
   count alone. *)
let test_anchors_of_a_page_are_computed_once () =
  let asked = ref 0 in
  let page = Fpath.v "doc/guide.md" in
  let other = Fpath.v "doc/other.md" in
  let text body () =
    incr asked;
    Some body
  in
  let anchors = D.Anchors.v () in
  let find p body = D.Anchors.find anchors p (text body) in
  let guide = "# Setup\n\n## The queue\n" in
  let first = find page guide in
  let again = find page guide in
  let third = find page guide in
  Alcotest.(check (option (list string)))
    "the page's anchors"
    (Some (D.anchors guide))
    first;
  Alcotest.(check (option (list string))) "the same on the second" first again;
  Alcotest.(check (option (list string))) "the same on the third" first third;
  Alcotest.(check int) "one text asked for three lookups" 1 !asked;
  Alcotest.(check (option (list string)))
    "another page has its own"
    (Some (D.anchors "# Other\n"))
    (find other "# Other\n");
  Alcotest.(check int) "one more text for the other page" 2 !asked;
  Alcotest.(check (option (list string)))
    "a page with no text has none" None
    (D.Anchors.find anchors (Fpath.v "doc/gone.md") (fun () -> None))

let suite =
  ( "doc_refs",
    [
      Alcotest.test_case "anchors of a page are computed once" `Quick
        test_anchors_of_a_page_are_computed_once;
      Alcotest.test_case "markdown references" `Quick test_markdown;
      Alcotest.test_case "fence titles" `Quick test_captions;
      Alcotest.test_case "odoc links" `Quick test_odoc;
      Alcotest.test_case "link destinations" `Quick test_split_dest;
      Alcotest.test_case "anchors" `Quick test_anchors;
      Alcotest.test_case "definitions" `Quick test_defines;
      Alcotest.test_case "line count" `Quick test_line_count;
    ] )
