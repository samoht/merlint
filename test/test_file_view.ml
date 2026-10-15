(** Tests for File_view's two tiers: the outline a parse of the source gives,
    and the typedtree-backed lazy cache. *)

let empty_implementation =
  `Implementation
    {
      Ocaml_typing.Typedtree.str_items = [];
      str_type = [];
      str_final_env = Ocaml_typing.Env.empty;
    }

let empty_interface =
  `Interface
    {
      Ocaml_typing.Typedtree.sig_items = [];
      sig_type = [];
      sig_final_env = Ocaml_typing.Env.empty;
    }

let view filename typedtree =
  Merlint.File_view.v ~filename ~content:(lazy "") ~typedtree ()

let with_eio f = Eio_main.run @@ fun _env -> f ()

let test_lazy_without_access () =
  let typedtree_calls = ref 0 in
  let _ =
    view "lazy.ml" (fun () ->
        incr typedtree_calls;
        Ok (Some (empty_implementation, Merlin.Recorded)))
  in
  Alcotest.(check int) "typedtree not loaded" 0 !typedtree_calls

let test_typedtree_loaded_once () =
  with_eio @@ fun () ->
  let typedtree_calls = ref 0 in
  let v =
    view "once.ml" (fun () ->
        incr typedtree_calls;
        Ok (Some (empty_implementation, Merlin.Recorded)))
  in
  Alcotest.(check bool) "resolved" true (Merlint.File_view.is_resolved v);
  Alcotest.(check bool)
    "same availability" true
    (Option.is_some (Merlint.File_view.typedtree v));
  Alcotest.(check int) "loaded once" 1 !typedtree_calls

(* Where no typedtree describes the file, the tier built from one is empty --
   which is how a rule that needs a type skips the file rather than reporting
   on one it could not type. *)
let test_missing_typedtree_is_empty () =
  with_eio @@ fun () ->
  let typedtree_calls = ref 0 in
  let v =
    view "missing.ml" (fun () ->
        incr typedtree_calls;
        Ok None)
  in
  Alcotest.(check bool) "not resolved" false (Merlint.File_view.is_resolved v);
  Alcotest.(check int)
    "no typed items" 0
    (List.length (Merlint.File_view.typed_items v));
  Alcotest.(check int) "loaded once" 1 !typedtree_calls

(* The other tier answers from the source, and asking it must not reach for an
   artefact at all: a view whose typedtree thunk is never called is a file
   merlint never had to have built, and never reports as unexamined either. *)
let test_items_read_the_source () =
  with_eio @@ fun () ->
  let typedtree_calls = ref 0 in
  let v =
    Merlint.File_view.v ~filename:"source.mli"
      ~content:
        (lazy "type t\n\nval v : label:int -> t\n(** [v n] is a value. *)\n")
      ~typedtree:(fun () ->
        incr typedtree_calls;
        Ok None)
      ()
  in
  let items = Merlint.File_view.items v in
  Alcotest.(check (list string))
    "declarations" [ "t"; "v" ]
    (List.map Merlint.File_view.Item.name items);
  let value = List.nth items 1 in
  Alcotest.(check bool)
    "documented" true
    (Option.is_some (Merlint.File_view.Item.doc value));
  Alcotest.(check int)
    "labelled argument" 1
    (List.length (Merlint.File_view.Item.arg_labels value));
  Alcotest.(check int) "no typedtree asked for" 0 !typedtree_calls

let test_interface_has_no_values () =
  with_eio @@ fun () ->
  let v =
    view "iface.mli" (fun () -> Ok (Some (empty_interface, Merlin.Recorded)))
  in
  Alcotest.(check int)
    "no implementation values" 0
    (List.length (Merlint.File_view.values v))

let test_application_cache_without_implementation () =
  with_eio @@ fun () ->
  let v =
    view "iface.mli" (fun () -> Ok (Some (empty_interface, Merlin.Recorded)))
  in
  let calls = ref 0 in
  Merlint.File_view.iter_applications v (fun _ -> incr calls);
  Alcotest.(check int) "no calls" 0 !calls

(* Every domain says it asks before it asks, and the load does not answer
   until all four have said so: each of the other three asks while the first
   load is still running, so a view that loaded again for them would. *)
let test_typedtree_loaded_across_domains () =
  Eio_main.run @@ fun env ->
  let typedtree_calls = Atomic.make 0 in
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
        ignore (Atomic.fetch_and_add typedtree_calls 1);
        Mutex.protect lock (fun () ->
            while !asked < 4 do
              Condition.wait all_asked lock
            done);
        Ok (Some (empty_implementation, Merlin.Recorded)))
  in
  let dm = Eio.Stdenv.domain_mgr env in
  let results =
    Merlint.Fs.with_pool dm ~domain_count:4 @@ fun pool ->
    Merlint.Fs.parallel_map pool [ 1; 2; 3; 4 ] (fun _ ->
        ask ();
        Merlint.File_view.is_resolved v)
  in
  Alcotest.(check (list bool)) "all resolved" [ true; true; true; true ] results;
  Alcotest.(check int) "typedtree loaded once" 1 (Atomic.get typedtree_calls)

(* A typed item keeps merlint's own shape of its type, and prints it as the
   compiler prints the type it was made from. *)
let test_type_rendering_matches_the_compiler () =
  with_eio @@ fun () ->
  let root_dir = Self_exe.dir () |> Filename.dirname in
  let file = Filename.concat root_dir "lib/file_view.mli" in
  let signature =
    match Merlin.Cmt.of_source ~root_dir file with
    | Error reason ->
        Alcotest.failf "could not read File_view's interface: %a"
          Merlin.Cmt.Unusable.pp reason
    | Ok cmt -> (
        match cmt.Ocaml_typing.Cmt_format.cmt_annots with
        | Ocaml_typing.Cmt_format.Interface signature -> signature
        | Implementation _ | Packed _ | Partial_implementation _
        | Partial_interface _ ->
            Alcotest.fail "File_view's interface CMT is not an interface")
  in
  let compiler =
    List.filter_map
      (fun (item : Ocaml_typing.Typedtree.signature_item) ->
        match item.sig_desc with
        | Tsig_value vd ->
            Some
              ( vd.val_name.txt,
                Fmt.str "%a" Ocaml_typing.Printtyp.type_expr
                  vd.val_desc.ctyp_type )
        | _ -> None)
      signature.sig_items
  in
  let v =
    view file (fun () -> Ok (Some (`Interface signature, Merlin.Recorded)))
  in
  let merlint =
    List.filter_map
      (fun item ->
        match
          ( Merlint.File_view.Item.kind item,
            Merlint.File_view.Item.type_sig item )
        with
        | Merlint.File_view.Item.Value, Some ty ->
            Some
              ( Merlint.File_view.Item.name item,
                Fmt.str "%a" Merlint.File_view.Type_view.pp ty )
        | _ -> None)
      (Merlint.File_view.typed_items v)
  in
  Alcotest.(check bool) "values compared" true (List.length compiler > 20);
  Alcotest.(check (list (pair string string))) "printed types" compiler merlint

(* Type rendering runs inside every typed whole-file rule, and the analysis
   engine sends those files to separate domains. Distinct renders must not
   overlap or share state: each renders the complete type. *)
let test_type_rendering_across_domains () =
  Eio_main.run @@ fun env ->
  let root_dir = Self_exe.dir () |> Filename.dirname in
  let file = Filename.concat root_dir "lib/file_view.mli" in
  let signature =
    match Merlin.Cmt.of_source ~root_dir file with
    | Error reason ->
        Alcotest.failf "could not read File_view's interface: %a"
          Merlin.Cmt.Unusable.pp reason
    | Ok cmt -> (
        match cmt.Ocaml_typing.Cmt_format.cmt_annots with
        | Ocaml_typing.Cmt_format.Interface signature -> signature
        | Implementation _ | Packed _ | Partial_implementation _
        | Partial_interface _ ->
            Alcotest.fail "File_view's interface CMT is not an interface")
  in
  let v =
    view file (fun () -> Ok (Some (`Interface signature, Merlin.Recorded)))
  in
  let rec item_types item =
    Option.to_list (Merlint.File_view.Item.type_sig item)
    @ List.concat_map item_types (Merlint.File_view.Item.children item)
  in
  let types = Merlint.File_view.typed_items v |> List.concat_map item_types in
  Alcotest.(check bool) "interface carries types" true (types <> []);
  let render () =
    let last = ref [] in
    for _ = 1 to 50 do
      last := List.map (Fmt.str "%a" Merlint.File_view.Type_view.pp) types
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
    Merlint.File_view.v ~filename:"typed.ml"
      ~content:
        (lazy
          (incr reads;
           ""))
      ~typedtree:(fun () -> Ok (Some (empty_implementation, Merlin.Recorded)))
      ()
  in
  ignore
    (List.map Merlint.File_view.Item.name (Merlint.File_view.typed_items v));
  Alcotest.(check int) "source read" 0 !reads

(* A whole-tree run keeps every file's view to the end of the run, so what a
   view derived from its typedtree outlives the tree by the length of the run.
   Each use site it recorded must cost a few words of merlint's own, not the
   compiler's locations and a fresh copy of every name. *)
let words_per_site_bound = 12

let implementation_of_cmt ~root_dir file () =
  match Merlin.Cmt.of_source ~root_dir file with
  | Error reason ->
      Alcotest.failf "could not read %s's artefact: %a" file
        Merlin.Cmt.Unusable.pp reason
  | Ok cmt -> (
      match cmt.Ocaml_typing.Cmt_format.cmt_annots with
      | Ocaml_typing.Cmt_format.Implementation structure ->
          Ok (Some (`Implementation structure, Merlin.Recorded))
      | Interface _ | Packed _ | Partial_implementation _ | Partial_interface _
        ->
          Alcotest.failf "%s's artefact is not an implementation" file)

let live_words () =
  Gc.full_major ();
  (Gc.stat ()).live_words

(* The words [view] alone keeps alive: the live heap with it, less the live
   heap once it is dropped. *)
let words_held view =
  let with_view = live_words () in
  view := None;
  with_view - live_words ()

let test_released_view_is_compact () =
  with_eio @@ fun () ->
  let module V = Merlint.File_view in
  let root_dir = Self_exe.dir () |> Filename.dirname in
  let file = Filename.concat root_dir "lib/file_view.ml" in
  let v = view file (implementation_of_cmt ~root_dir file) in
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
  Alcotest.(check bool) "tree released" false (V.holds_tree v);
  Alcotest.(check bool) "references recorded" true (references > 1000);
  let words = words_held (ref (Some v)) in
  let per_site = words / !sites in
  if per_site > words_per_site_bound then
    Alcotest.failf "%d words held for %d use sites: %d per site, above %d" words
      !sites per_site words_per_site_bound

(* A view keeps its typed items to the end of the run, after its tree is
   released. Each item's type must be merlint's own small shape, not the
   compiler's type graph with its paths, levels and abbreviation memos. *)
let words_per_typed_item_bound = 40

(* The number of typed items [v] holds, and how many of them carry a type. *)
let typed_item_counts v =
  let module V = Merlint.File_view in
  let items = V.typed_all_items v in
  ( List.length items,
    List.length
      (List.filter (fun i -> Option.is_some (V.Item.type_sig i)) items) )

let test_released_typed_items_are_compact () =
  with_eio @@ fun () ->
  let module V = Merlint.File_view in
  let root_dir = Self_exe.dir () |> Filename.dirname in
  let file = Filename.concat root_dir "lib/file_view.ml" in
  let v = view file (implementation_of_cmt ~root_dir file) in
  let count, typed = typed_item_counts v in
  V.release v;
  Alcotest.(check bool) "tree released" false (V.holds_tree v);
  Alcotest.(check bool) "typed items recorded" true (typed > 100);
  let words = words_held (ref (Some v)) in
  let per_item = words / count in
  if per_item > words_per_typed_item_bound then
    Alcotest.failf "%d words held for %d typed items: %d per item, above %d"
      words count per_item words_per_typed_item_bound

(* The project rules ask [is_resolved] of thousands of files whose own rules
   are done and whose trees are released; the answer was known from the first
   load, and loading the tree again to give it held every one of them to the
   end of the run. *)
let test_resolved_after_release_loads_nothing () =
  with_eio @@ fun () ->
  let loads = ref 0 in
  let v =
    view "resolved.ml" (fun () ->
        incr loads;
        Ok (Some (empty_implementation, Merlin.Recorded)))
  in
  Alcotest.(check bool) "resolved" true (Merlint.File_view.is_resolved v);
  Merlint.File_view.release v;
  Alcotest.(check bool) "still resolved" true (Merlint.File_view.is_resolved v);
  Alcotest.(check int) "loaded once" 1 !loads;
  Alcotest.(check bool) "holds no tree" false (Merlint.File_view.holds_tree v)

let tests =
  [
    ("typed_items_parse_nothing", `Quick, test_typed_items_parse_nothing);
    ("no_typedtree_load_without_access", `Quick, test_lazy_without_access);
    ("typedtree_loaded_once", `Quick, test_typedtree_loaded_once);
    ("missing_typedtree_is_empty", `Quick, test_missing_typedtree_is_empty);
    ("items_read_the_source", `Quick, test_items_read_the_source);
    ("interface_has_no_values", `Quick, test_interface_has_no_values);
    ( "application_cache_empty_without_implementation",
      `Quick,
      test_application_cache_without_implementation );
    ( "typedtree_loaded_once_across_domains",
      `Quick,
      test_typedtree_loaded_across_domains );
    ("type_rendering_across_domains", `Quick, test_type_rendering_across_domains);
    ( "type_rendering_matches_the_compiler",
      `Quick,
      test_type_rendering_matches_the_compiler );
    ("released_view_is_compact", `Quick, test_released_view_is_compact);
    ( "released_typed_items_are_compact",
      `Quick,
      test_released_typed_items_are_compact );
    ( "resolved_after_release_loads_nothing",
      `Quick,
      test_resolved_after_release_loads_nothing );
  ]

let suite = ("file_view", tests)
