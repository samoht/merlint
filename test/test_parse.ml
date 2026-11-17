(* The reader's parse of a source: what it declares and the doc comments it
   attaches to them, read by the compiler that builds the tree. The reader
   parses each source on its own in a process of its own, so no two parses
   share the lexer's state. *)

open Alcotest
module F = Merlint.Fact

let parsed ~filename content =
  Built_project.with_project [] @@ fun p ->
  match Built_project.parse p ~filename content with
  | F.Parsed parse -> parse
  | F.Failed reason -> failf "the reader failed: %s" reason
  | F.Facts _ | F.Unusable _ | F.Signature _ | F.Imports _ | F.Catalogue _
  | F.Located _ ->
      fail "not a parse"

let names (ds : F.Declaration.t list) =
  List.map (fun d -> d.F.Declaration.name) ds

let named ds name =
  match List.find_opt (fun (d : F.Declaration.t) -> d.name = name) ds with
  | Some d -> d
  | None ->
      failf "no declaration named %S in [%s]" name
        (String.concat "; " (names ds))

(* {1 Declarations} *)

let interface =
  {|type t = { size : int; mutable seen : bool }

val v : ?limit:int -> label:string -> t -> t option

val empty : t

exception Bad of string

type level = Debug | Info

module M : sig
  val inner : t -> t
end

module type S = sig
  type u
end
|}

let declarations = lazy (parsed ~filename:"lib.mli" interface).declarations

(* Every top-level declaration, in the order written: a rule walking them is
   blind to what is not here, so the list is pinned whole. *)
let test_top_level () =
  check (list string) "declarations"
    [ "t"; "v"; "empty"; "Bad"; "level"; "M"; "S" ]
    (names (Lazy.force declarations))

(* The kind is what every naming and documentation rule branches on. *)
let test_kinds () =
  let kind name = (named (Lazy.force declarations) name).kind in
  let k = testable (fun ppf _ -> Fmt.string ppf "<kind>") ( = ) in
  check k "type" F.Declaration.Type (kind "t");
  check k "value" F.Declaration.Value (kind "v");
  check k "exception" F.Declaration.Exception (kind "Bad");
  check k "module" F.Declaration.Module (kind "M");
  check k "module type" F.Declaration.Module_type (kind "S")

(* Members of a module, fields of a record and constructors of a variant are
   nested under what declares them. *)
let test_nesting () =
  let ds = Lazy.force declarations in
  check (list string) "record fields" [ "size"; "seen" ]
    (names (named ds "t").children);
  check (list string) "constructors" [ "Debug"; "Info" ]
    (names (named ds "level").children);
  check (list string) "module members" [ "inner" ]
    (names (named ds "M").children)

let test_mutable_field () =
  let fields = (named (Lazy.force declarations) "t").children in
  check bool "immutable" false (named fields "size").mutable_field;
  check bool "mutable" true (named fields "seen").mutable_field

(* The labels of a written arrow, outermost first; a value that is not a
   function has none. *)
let test_arg_labels () =
  let labels name =
    List.map
      (function
        | F.Optional l -> "?" ^ l | F.Labelled l -> "~" ^ l | F.Nolabel -> "")
      (named (Lazy.force declarations) name).arg_labels
  in
  check (list string) "labels" [ "?limit"; "~label"; "" ] (labels "v");
  check (list string) "not a function" [] (labels "empty")

(* The range is the declaration's own: a finding is reported at it and its doc
   comment is looked up by it. *)
let test_location () =
  let loc = (named (Lazy.force declarations) "v").loc in
  check int "line" 3 loc.start.line;
  check int "column" 0 loc.start.col;
  check int "offset"
    (String.length "type t = { size : int; mutable seen : bool }\n\n")
    loc.start.offset

(* An implementation declares through its bindings, a pattern binding several
   names at once, labelled tuples included, and the modules it nests. *)
let test_implementation () =
  let content =
    {|let answer = 42
let a, b = (1, 2)
let (~c, d) = (~c:1, 2)
let () = print_int answer

module Inner = struct
  let helper x = x
end
|}
  in
  let ds = (parsed ~filename:"lib.ml" content).declarations in
  check (list string) "bindings"
    [ "answer"; "a"; "b"; "c"; "d"; "Inner" ]
    (names ds);
  check (list string) "nested" [ "helper" ] (names (named ds "Inner").children)

let test_attributes () =
  let content =
    {|type t = int [@@deriving eq, show]

val old : t -> t [@@deprecated "use v"]
|}
  in
  let ds = (parsed ~filename:"lib.mli" content).declarations in
  check (list string) "deriving" [ "eq"; "show" ] (named ds "t").deriving;
  check bool "deprecated" true (named ds "old").deprecated;
  check bool "not deprecated" false (named ds "t").deprecated

(* The extension picks the grammar: an implementation read as an interface
   would declare nothing. *)
let test_kind_follows_the_extension () =
  check (list string) "an implementation" [ "answer" ]
    (names (parsed ~filename:"lib.ml" "let answer = 42\n").declarations)

(* Source that does not parse declares nothing and documents nothing, as a
   source declaring nothing does: a file caught mid-edit is not an error. *)
let test_unparseable () =
  let broken = parsed ~filename:"broken.mli" "val v : (** oops *) let" in
  check (list string) "no declarations" [] (names broken.declarations);
  check int "no doc comments" 0 (List.length broken.docs);
  check (list string) "an implementation" []
    (names (parsed ~filename:"broken.ml" "let = = =").declarations)

(* {1 Doc comments} *)

let documented =
  {|(** The module's own documentation. *)

type t
(** The type for a value. *)

val v : int -> t
(** [v n] is the value carrying [n]. *)

val undocumented : t -> int

type level = Debug | Info | Error
(** The type for the severity of a log entry. *)
|}

let docs = lazy (parsed ~filename:"lib.mli" documented).docs

(* The offsets of [affix] in [documented], as a caller holding the
   declaration's span has them. *)
let span affix =
  let n = String.length affix and m = String.length documented in
  let rec go i =
    if i + n > m then failf "fixture does not contain %S" affix
    else if String.sub documented i n = affix then (i, i + n)
    else go (i + 1)
  in
  go 0

let find affix =
  let span = span affix in
  List.find_opt (fun (d : F.Doc.t) -> d.declaration = span) (Lazy.force docs)

let text affix =
  match find affix with
  | Some d -> d.text
  | None -> failf "no doc comment attached to %S" affix

(* A doc comment after a declaration documents it. *)
let test_doc_after_a_declaration () =
  check string "type" "The type for a value." (text "type t");
  check string "value" "[v n] is the value carrying [n]."
    (text "val v : int -> t")

let test_declaration_without_a_doc () =
  check bool "no comment" true
    (Option.is_none (find "val undocumented : t -> int"))

(* The comment after a variant's last constructor attaches to that
   constructor, whose span starts at its [|], not to the type. *)
let test_comment_after_the_last_constructor () =
  check string "constructor" "The type for the severity of a log entry."
    (text "| Error");
  check bool "not the type" true
    (Option.is_none (find "type level = Debug | Info | Error"))

(* The comment's own range, which a rule reports, and the offset its text
   starts at. *)
let test_comment_location () =
  match find "type t" with
  | None -> fail "no doc comment attached to the type"
  | Some d ->
      check int "line" 4 d.loc.start.line;
      check int "text offset" (fst (span "The type for a value.")) d.offset

(* A floating comment, between declarations, documents none of them. *)
let test_floating_comment () =
  check bool "module doc is not the type's" true
    (text "type t" <> "The module's own documentation.")

let test_implementation_doc () =
  let content = "let answer = 42\n(** The answer. *)\n" in
  let docs = (parsed ~filename:"lib.ml" content).docs in
  match
    List.find_opt
      (fun (d : F.Doc.t) ->
        d.declaration = (0, String.length "let answer = 42"))
      docs
  with
  | Some d -> check string "text" "The answer." d.text
  | None -> fail "no doc comment attached to the binding"

let suite =
  ( "parse",
    [
      test_case "top-level declarations" `Quick test_top_level;
      test_case "kinds" `Quick test_kinds;
      test_case "nesting" `Quick test_nesting;
      test_case "mutable field" `Quick test_mutable_field;
      test_case "arg labels" `Quick test_arg_labels;
      test_case "location" `Quick test_location;
      test_case "implementation" `Quick test_implementation;
      test_case "attributes" `Quick test_attributes;
      test_case "kind follows the extension" `Quick
        test_kind_follows_the_extension;
      test_case "unparseable" `Quick test_unparseable;
      test_case "doc after a declaration" `Quick test_doc_after_a_declaration;
      test_case "declaration without a doc" `Quick
        test_declaration_without_a_doc;
      test_case "comment after the last constructor" `Quick
        test_comment_after_the_last_constructor;
      test_case "comment location" `Quick test_comment_location;
      test_case "floating comment" `Quick test_floating_comment;
      test_case "implementation doc" `Quick test_implementation_doc;
    ] )
