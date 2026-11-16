(* The OCaml manual, "Lexical conventions", line number directives:

     linenum-directive ::= # {0...9}+ "{string-character}"

   and the compiler's lexer reads one only where [#] is the first character of
   a line, with blanks allowed after [#] and after the number. *)

open Merlint

let embeds label expected text =
  Alcotest.(check bool) label expected (Catalogue.embeds text)

let test_a_directive_names_another_source () =
  embeds "inside a nested module" true
    "module First = struct\n# 1 \"inputs/first.ml\"\nlet run f = f ()\nend\n";
  embeds "at the first byte" true "# 12 \"a.ml\"\nlet x = 1\n";
  embeds "no blank after the hash" true "#3 \"a.ml\"\n";
  embeds "tabs between the parts" true "#\t7\t\"a.ml\"\n";
  embeds "on the last line, unterminated" true "let x = 1\n# 2 \"b.ml\""

let test_other_text_names_none () =
  embeds "empty" false "";
  embeds "no hash" false "let x = 1\n";
  embeds "a method call" false "let f o = o#m 1\n";
  embeds "a method call on a number's line" false "let f o =\n  o# 1 \"a\"\n";
  embeds "an indented directive is a token" false "  # 1 \"a.ml\"\n";
  embeds "a toplevel directive" false "#use \"a.ml\"\n";
  embeds "a number and no file" false "# 1\nlet x = 1\n";
  embeds "a file and no number" false "# \"a.ml\"\n";
  embeds "a lone hash at the end" false "let x = 1\n#"

let paths = Alcotest.testable Fpath.pp Fpath.equal

(* The owners are an identity, not a count: reading every unit and keeping the
   right number would pass a count, and so would keeping the plain unit in the
   catalogue's place. *)
let test_owners_are_the_units_that_may_embed () =
  let plain = Fpath.v "lib/plain.ml" in
  let catalogue = Fpath.v "lib/catalogue.ml" in
  let generated = Fpath.v "lib/generated.ml" in
  let asked = ref [] in
  let read file =
    asked := file :: !asked;
    if Fpath.equal file plain then Some "let x = 1\n"
    else if Fpath.equal file catalogue then
      Some "module A = struct\n# 1 \"inputs/a.ml\"\nlet x = 1\nend\n"
    else None
  in
  let files = [ plain; catalogue; generated ] in
  Alcotest.(check (list paths))
    "the catalogue and the unit with no text" [ catalogue; generated ]
    (Catalogue.owners ~read files);
  Alcotest.(check (list paths)) "each text read once" files (List.rev !asked)

let suite =
  ( "catalogue",
    [
      Alcotest.test_case "a directive names another source" `Quick
        test_a_directive_names_another_source;
      Alcotest.test_case "other text names none" `Quick
        test_other_text_names_none;
      Alcotest.test_case "owners are the units that may embed" `Quick
        test_owners_are_the_units_that_may_embed;
    ] )
