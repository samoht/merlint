(** Tests for File_view's two tiers: the outline a parse of the source gives,
    and the tier built from the facts the reader gives for the file's unit. *)

module F = Merlint.Fact
module V = Merlint.File_view

let facts tree () = F.Facts { source = ""; imports = []; tree }
let empty_implementation = facts (F.Implementation [])
let empty_interface = facts (F.Interface [])
let absent () = F.Unusable Absent
let view filename facts = V.v ~filename ~content:(lazy "") ~facts ()
let with_eio f = Eio_main.run @@ fun _env -> f ()

(* A counter of the calls of [f]. *)
let counted f =
  let calls = ref 0 in
  ( calls,
    fun () ->
      incr calls;
      f () )

let test_lazy_without_access () =
  let calls, facts = counted empty_implementation in
  let _ = view "lazy.ml" facts in
  Alcotest.(check int) "facts not asked" 0 !calls

let test_facts_asked_once () =
  with_eio @@ fun () ->
  let calls, facts = counted empty_implementation in
  let v = view "once.ml" facts in
  Alcotest.(check bool) "resolved" true (V.is_resolved v);
  Alcotest.(check bool) "same availability" true (Option.is_some (V.facts v));
  Alcotest.(check int) "asked once" 1 !calls

(* Where no facts describe the file, the tier built from them is empty -- which
   is how a rule that needs a type skips the file rather than reporting on one
   it could not type -- and the view says why. *)
let test_missing_facts_are_empty () =
  with_eio @@ fun () ->
  let calls, facts = counted absent in
  let v = view "missing.ml" facts in
  Alcotest.(check bool) "not resolved" false (V.is_resolved v);
  Alcotest.(check int) "no typed items" 0 (List.length (V.typed_items v));
  Alcotest.(check bool)
    "no resolved identifiers" true
    (Option.is_none (V.resolved_identifiers v));
  Alcotest.(check bool) "absent" true (V.unusable_facts v = Some F.Absent);
  Alcotest.(check int) "asked once" 1 !calls

(* A view given no facts is a file no unit is expected for: it is not resolved,
   and it is not a file whose unit could not be read. *)
let test_no_unit_expected () =
  with_eio @@ fun () ->
  let v = V.v ~filename:"parser.mly" ~content:(lazy "") () in
  Alcotest.(check bool) "not resolved" false (V.is_resolved v);
  Alcotest.(check bool) "no facts" true (Option.is_none (V.facts v));
  Alcotest.(check bool) "not unread" true (Option.is_none (V.unusable_facts v))

(* The other tier answers from the source, and asking it must not reach for
   the facts at all: a view whose facts are never asked is a file merlint
   never had to have built, and never reports as unexamined either. *)
let test_items_read_the_source () =
  with_eio @@ fun () ->
  let calls, facts = counted absent in
  let v =
    V.v ~filename:"source.mli"
      ~content:
        (lazy "type t\n\nval v : label:int -> t\n(** [v n] is a value. *)\n")
      ~facts ()
  in
  let items = V.items v in
  Alcotest.(check (list string))
    "declarations" [ "t"; "v" ]
    (List.map V.Item.name items);
  let value = List.nth items 1 in
  Alcotest.(check bool) "documented" true (Option.is_some (V.Item.doc value));
  Alcotest.(check bool)
    "labelled argument" true
    (V.Item.arg_labels value = [ F.Labelled "label" ]);
  Alcotest.(check int) "no facts asked for" 0 !calls

let test_interface_has_no_values () =
  with_eio @@ fun () ->
  let v = view "iface.mli" empty_interface in
  Alcotest.(check int) "no implementation values" 0 (List.length (V.values v))

let test_application_cache_without_implementation () =
  with_eio @@ fun () ->
  let v = view "iface.mli" empty_interface in
  let calls = ref 0 in
  V.iter_applications v (fun _ -> incr calls);
  Alcotest.(check int) "no calls" 0 !calls

(* Every domain says it asks before it asks, and the facts do not answer until
   all four have said so: each of the other three asks while the first is
   still waiting, so a view that asked again for them would. *)
let test_facts_asked_once_across_domains () =
  Eio_main.run @@ fun env ->
  let calls = Atomic.make 0 in
  let asked = ref 0
  and lock = Mutex.create ()
  and all_asked = Condition.create () in
  let ask () =
    Mutex.protect lock (fun () ->
        incr asked;
        Condition.broadcast all_asked)
  in
  let v =
    view "parallel.ml" (fun () ->
        Atomic.incr calls;
        Mutex.protect lock (fun () ->
            while !asked < 4 do
              Condition.wait all_asked lock
            done);
        empty_implementation ())
  in
  let dm = Eio.Stdenv.domain_mgr env in
  let results =
    Merlint.Fs.with_pool dm ~domain_count:4 @@ fun pool ->
    Merlint.Fs.parallel_map pool [ 1; 2; 3; 4 ] (fun _ ->
        ask ();
        V.is_resolved v)
  in
  Alcotest.(check (list bool)) "all resolved" [ true; true; true; true ] results;
  Alcotest.(check int) "facts asked once" 1 (Atomic.get calls)

(* An interface whose values have types of every form merlint prints: labels,
   optional arguments, tuples, constructors of several arguments, variables,
   polymorphic variants open and closed, objects, first-class modules, and one
   long enough to break across lines. *)
let shapes_mli =
  {|module type S = sig
  val x : int
end

type t = A | B
type 'a box = { v : 'a }

val labels : ?x:int -> y:string -> unit -> (int * string) list
val variables : 'a -> 'b -> 'a
val closed : [ `A | `B of int ] -> unit
val opened : [> `A ] -> unit
val bounded : [< `A | `B of string > `A ] -> unit
val objects : < m : int ; n : string > -> < m : int ; .. > -> unit
val package : (module S) -> t box option
val higher : (int -> int) -> (string, t) result -> int array
val nested : x:(int * (string -> unit)) -> Format.formatter -> unit
val stdlib : int ref -> float Lazy.t -> Buffer.t -> char
val map : 'a list -> ('a -> 'b) -> 'b list

val long :
  ?profiling:string ->
  ?service:int ->
  filename:string ->
  content:string Lazy.t ->
  ?facts:(unit -> (int, string) result) ->
  ?signature:(string -> (int * string) list) ->
  unit ->
  t
|}

let shapes =
  [
    ("dune", "(library (name shapes) (modules_without_implementation shapes))\n");
    ("shapes.mli", shapes_mli);
  ]

(* The compiler's own rendering of each value of the interface [cmti]. *)
let compiler_types cmti =
  match (Cmt_format.read_cmt cmti).cmt_annots with
  | Interface signature ->
      List.filter_map
        (fun (item : Typedtree.signature_item) ->
          match item.sig_desc with
          | Tsig_value vd ->
              Some
                ( vd.val_name.txt,
                  Fmt.str "%a" Printtyp.type_expr vd.val_desc.ctyp_type )
          | _ -> None)
        signature.sig_items
  | _ -> Alcotest.fail "the artefact is not an interface"

let typed_values v =
  List.filter_map
    (fun item ->
      match (V.Item.kind item, V.Item.type_sig item) with
      | V.Item.Value, Some ty ->
          Some (V.Item.name item, Fmt.str "%a" V.Type_view.pp ty)
      | _ -> None)
    (V.typed_items v)

(* A typed item keeps merlint's own shape of its type, and prints it as the
   compiler prints the type it was made from. *)
let test_type_rendering_matches_the_compiler () =
  Built_project.with_project shapes @@ fun p ->
  let compiler =
    compiler_types (Built_project.artefact p ".shapes.objs/byte/shapes.cmti")
  in
  let v =
    view (Built_project.file p "shapes.mli") (fun () ->
        Built_project.facts p "shapes.mli")
  in
  Alcotest.(check int) "values compared" 12 (List.length compiler);
  Alcotest.(check (list (pair string string)))
    "printed types" compiler (typed_values v)

(* Type rendering runs inside every typed whole-file rule, and the analysis
   engine sends those files to separate domains. Distinct renders must not
   overlap or share state: each renders the complete type. *)
let test_type_rendering_across_domains () =
  Built_project.with_project shapes @@ fun p ->
  let answer = Built_project.facts p "shapes.mli" in
  Eio_main.run @@ fun env ->
  let v = view "shapes.mli" (fun () -> answer) in
  let rec item_types item =
    Option.to_list (V.Item.type_sig item)
    @ List.concat_map item_types (V.Item.children item)
  in
  let types = V.typed_items v |> List.concat_map item_types in
  Alcotest.(check bool) "interface carries types" true (types <> []);
  let render () =
    let last = ref [] in
    for _ = 1 to 50 do
      last := List.map (Fmt.str "%a" V.Type_view.pp) types
    done;
    !last
  in
  let dm = Eio.Stdenv.domain_mgr env in
  let rendered =
    Merlint.Fs.with_pool dm ~domain_count:4 @@ fun pool ->
    Merlint.Fs.parallel_map pool (List.init 32 Fun.id) (fun _ -> render ())
  in
  match rendered with
  | [] -> Alcotest.fail "parallel rendering ran no work"
  | expected :: rest ->
      Alcotest.(check (list (list string)))
        "every domain renders the same complete type"
        (List.init (List.length rest) (Fun.const expected))
        rest

(* A typed item's doc comment comes from a parse of the source; a rule that
   reads only the item's name, kind and type, as E005 and E325 do, does not
   parse the file. *)
let test_typed_items_parse_nothing () =
  with_eio @@ fun () ->
  let reads = ref 0 in
  let v =
    V.v ~filename:"typed.ml"
      ~content:
        (lazy
          (incr reads;
           ""))
      ~facts:empty_implementation ()
  in
  ignore (List.map V.Item.name (V.typed_items v));
  Alcotest.(check int) "source read" 0 !reads

(* What a walk of the facts records of a unit's references: the types written
   on an expression, on a pattern and in a [with] constraint are references to
   their modules, as an identifier's module is. A walk that missed one
   answered that a module the source names is not referenced. *)
let references_ml =
  {|module A = struct type t = int let v = 1 end
module B = struct type t = int end
module C = struct type t = int end
module D = struct type t = int end
module type S = sig type t end

let x : B.t = (A.v : C.t)
module M : S with type t = D.t = struct type t = int end
let () = assert (x = 1)
|}

let test_references_of_written_types () =
  Built_project.with_project
    [ ("dune", "(library (name refs))\n"); ("refs.ml", references_ml) ]
  @@ fun p ->
  let v =
    view (Built_project.file p "refs.ml") (fun () ->
        Built_project.facts p "refs.ml")
  in
  let names refs =
    List.map (fun r -> V.Name.to_string (V.Reference.name r)) refs
  in
  let types = names (Option.get (V.resolved_types v)) in
  List.iter
    (fun t ->
      Alcotest.(check bool) (t ^ " is referenced") true (List.mem t types))
    [ "B.t"; "C.t"; "D.t" ];
  Alcotest.(check bool)
    "A.v is referenced" true
    (List.mem "A.v" (names (Option.get (V.resolved_identifiers v))));
  let asserts = ref 0 in
  V.iter_asserts v (fun _ -> incr asserts);
  Alcotest.(check int) "one assert" 1 !asserts;
  Alcotest.(check bool)
    "module names" true
    (List.for_all
       (fun m -> List.mem m (V.referenced_module_names v))
       [ "A"; "B"; "C"; "D" ])

(* A whole-tree run keeps every file's view to the end of the run, so what a
   view derived from its facts outlives them by the length of the run. Each
   use site it recorded must cost a few words of merlint's own, not the fact
   tree's locations and a fresh copy of every name. *)
let words_per_site_bound = 12

(* A unit of two hundred functions, each applying and naming the standard
   library's values. *)
let large_ml =
  String.concat ""
    (List.init 200 (fun i ->
         Fmt.str
           "let f%d x = List.fold_left ( + ) %d (List.map (fun y -> \
            String.length y + x) [ \"a\"; \"b\" ])\n"
           i i))

let large = [ ("dune", "(library (name large))\n"); ("large.ml", large_ml) ]

let live_words () =
  Gc.full_major ();
  (Gc.stat ()).live_words

(* The words [view] alone keeps alive: the live heap with it, less the live
   heap once it is dropped. *)
let words_held view =
  let with_view = live_words () in
  view := None;
  with_view - live_words ()

(* The view asks the reader each time it needs the facts, as a run's view does:
   a view that kept an answer to give again would hold the facts it
   released. *)
let large_view p = view "large.ml" (fun () -> Built_project.facts p "large.ml")

let test_released_view_is_compact () =
  Built_project.with_project large @@ fun p ->
  let v = large_view p in
  let count f = List.length (f v) in
  let references =
    count V.outline_identifiers
    + count V.outline_patterns + count V.outline_variants
    + count V.outline_modules + count V.outline_types
    + count V.outline_exceptions + count V.outline_values
  in
  let sites = ref references in
  V.iter_applications v (fun call ->
      sites := !sites + 1 + List.length (V.Call.args call));
  V.iter_asserts v (fun _ -> incr sites);
  V.release v;
  Alcotest.(check bool) "facts released" false (V.holds_tree v);
  Alcotest.(check bool) "references recorded" true (references > 1000);
  let words = words_held (ref (Some v)) in
  let per_site = words / !sites in
  if per_site > words_per_site_bound then
    Alcotest.failf "%d words held for %d use sites: %d per site, above %d" words
      !sites per_site words_per_site_bound

(* A view keeps its typed items to the end of the run, after its facts are
   released. Each item's type must be merlint's own small shape, not the fact
   tree's type graph. *)
let words_per_typed_item_bound = 40

let test_released_typed_items_are_compact () =
  Built_project.with_project large @@ fun p ->
  let v = large_view p in
  let items = V.typed_all_items v in
  let count = List.length items in
  let typed =
    List.length
      (List.filter (fun i -> Option.is_some (V.Item.type_sig i)) items)
  in
  V.release v;
  Alcotest.(check bool) "facts released" false (V.holds_tree v);
  Alcotest.(check bool) "typed items recorded" true (typed > 100);
  let words = words_held (ref (Some v)) in
  let per_item = words / count in
  if per_item > words_per_typed_item_bound then
    Alcotest.failf "%d words held for %d typed items: %d per item, above %d"
      words count per_item words_per_typed_item_bound

(* The project rules ask [is_resolved] of thousands of files whose own rules
   are done and whose facts are released; the answer was known from the first
   ask, and asking again to give it held every one of them to the end of the
   run. *)
let test_resolved_after_release_asks_nothing () =
  with_eio @@ fun () ->
  let calls, facts = counted empty_implementation in
  let v = view "resolved.ml" facts in
  Alcotest.(check bool) "resolved" true (V.is_resolved v);
  V.release v;
  Alcotest.(check bool) "still resolved" true (V.is_resolved v);
  Alcotest.(check int) "asked once" 1 !calls;
  Alcotest.(check bool) "holds no facts" false (V.holds_tree v)

(* The other tier answers from the reader's parse of the source, and asking it
   must not reach for the facts at all: a view whose facts are never asked is a
   file merlint never had to have built, and never reports as unexamined
   either. *)
let test_items_read_the_parse () =
  let content = "type t\n\nval v : label:int -> t\n(** [v n] is a value. *)\n" in
  Built_project.with_project [] @@ fun p ->
  let calls, facts = counted absent in
  let v =
    V.v ~filename:"source.mli" ~content:(lazy content)
      ~parse:(Built_project.parse p ~filename:"source.mli")
      ~facts ()
  in
  let items = V.items v in
  Alcotest.(check (list string))
    "declarations" [ "t"; "v" ]
    (List.map V.Item.name items);
  let value = List.nth items 1 in
  Alcotest.(check bool) "documented" true (Option.is_some (V.Item.doc value));
  Alcotest.(check bool)
    "labelled argument" true
    (V.Item.arg_labels value = [ F.Labelled "label" ]);
  Alcotest.(check int) "no facts asked for" 0 !calls

let tests =
  [
    ("typed_items_parse_nothing", `Quick, test_typed_items_parse_nothing);
    ("no_facts_asked_without_access", `Quick, test_lazy_without_access);
    ("facts_asked_once", `Quick, test_facts_asked_once);
    ("missing_facts_are_empty", `Quick, test_missing_facts_are_empty);
    ("no_unit_expected", `Quick, test_no_unit_expected);
    ("items_read_the_source", `Quick, test_items_read_the_source);
    ("items_read_the_parse", `Quick, test_items_read_the_parse);
    ("interface_has_no_values", `Quick, test_interface_has_no_values);
    ( "application_cache_empty_without_implementation",
      `Quick,
      test_application_cache_without_implementation );
    ( "facts_asked_once_across_domains",
      `Quick,
      test_facts_asked_once_across_domains );
    ("type_rendering_across_domains", `Quick, test_type_rendering_across_domains);
    ( "type_rendering_matches_the_compiler",
      `Quick,
      test_type_rendering_matches_the_compiler );
    ("references_of_written_types", `Quick, test_references_of_written_types);
    ("released_view_is_compact", `Quick, test_released_view_is_compact);
    ( "released_typed_items_are_compact",
      `Quick,
      test_released_typed_items_are_compact );
    ( "resolved_after_release_asks_nothing",
      `Quick,
      test_resolved_after_release_asks_nothing );
  ]

let suite = ("file_view", tests)
