(* Tests for the library-name mangling that maps a type path to its .cmti
   compilation-unit name. These are the cases that broke cross-module
   resolution: the wrapped-lib suffix, the bare namespace marker, and the
   triple-underscore that joining them produces. *)

let check_mangle input expected () =
  Alcotest.(check string) input expected (Merlint.Type_kind.mangle_lib input)

let check_collapse input expected () =
  Alcotest.(check string)
    input expected
    (Merlint.Type_kind.collapse_underscores input)

(* End-to-end classification against the intf_fixture library's built
   interfaces (see test/intf_fixture). [Colour] surfaces a variant [t] through
   [include module type of Colour_intf] - the "_intf trick" - while [Opaque]
   declares an abstract [type t]. Lay the staged [.cmti] files out as an
   [_opam/lib] tree so [classify ~root] resolves them the way it resolves any
   installed package. *)

let copy src dst =
  In_channel.with_open_bin src (fun ic ->
      Out_channel.with_open_bin dst (fun oc ->
          Out_channel.output_string oc (In_channel.input_all ic)))

let fixture_root =
  lazy
    (let root = Filename.concat (Sys.getcwd ()) "tk_index" in
     let pkg = Filename.concat root "_opam/lib/intf_fixture" in
     List.iter
       (fun d -> if not (Sys.file_exists d) then Unix.mkdir d 0o755)
       [
         root;
         Filename.concat root "_opam";
         Filename.concat root "_opam/lib";
         pkg;
       ];
     copy "intf_fixture/colour.cmti.staged" (Filename.concat pkg "colour.cmti");
     copy "intf_fixture/opaque.cmti.staged" (Filename.concat pkg "opaque.cmti");
     copy "intf_fixture/wrapfix__Sibling.cmti.staged"
       (Filename.concat pkg "wrapfix__Sibling.cmti");
     root)

(* A root whose interfaces sit only where an ordinary [dune build @check]
   leaves them: the default build context, [<build>/default/<dir>/.<lib>.objs/byte].
   [@check] never fills [<build>/install], so an in-tree package's types
   resolve from there or not at all. [files] maps a path under the root to the
   staged interface copied there. One root per case, since the index is built
   once per root. *)
let rec mkdir_p dir =
  if not (Sys.file_exists dir) then (
    mkdir_p (Filename.dirname dir);
    Unix.mkdir dir 0o755)

let build_root name files =
  let root = Filename.concat (Sys.getcwd ()) name in
  List.iter
    (fun (dst, src) ->
      let dst = Filename.concat root dst in
      mkdir_p (Filename.dirname dst);
      copy src dst)
    files;
  root

let colour = "intf_fixture/colour.cmti.staged"
let opaque = "intf_fixture/opaque.cmti.staged"
let sibling = "intf_fixture/wrapfix__Sibling.cmti.staged"

(* The signatures the reader gives for the staged interfaces: [Colour] and
   [Sibling] export a variant [t], [Opaque] an abstract one. Classification
   reads an interface only through [signature], so a fake that answers by the
   bytes of the file asked for tells which file [classify] chose: the bytes of
   [colour] at a path named [shadow.cmti] answer as [Colour]. *)
let t = { Merlint.Fact.Ident.name = "t"; stamp = 0; scope = Local }

let declares kind : Merlint.Fact.Module_type.signature =
  [ Type (t, { params = []; kind; manifest = None; private_ = false }) ]

let variant =
  declares (Variant [ { name = "Red"; args = Tuple []; result = None } ])

let staged =
  [ (colour, variant); (opaque, declares Abstract); (sibling, variant) ]

let bytes path = In_channel.with_open_bin path In_channel.input_all

let signature artefact =
  let read = bytes (Fpath.to_string artefact) in
  List.find_map
    (fun (file, sg) -> if String.equal (bytes file) read then Some sg else None)
    staged

let tag = function
  | Merlint.Type_kind.Abstract -> "abstract"
  | Merlint.Type_kind.Transparent _ -> "transparent"
  | Merlint.Type_kind.Unknown -> "unknown"

let check_classify ?lib path expected () =
  let root = Lazy.force fixture_root in
  Alcotest.(check string)
    path expected
    (tag (Merlint.Type_kind.classify ~signature ~root ?lib ~path ()))

let check_build ~name files path expected () =
  let root = build_root name files in
  Alcotest.(check string)
    path expected
    (tag (Merlint.Type_kind.classify ~signature ~root ~path ()))

(* A test's runtime output under the default context can hold a directory
   symlink back to an ancestor ([_build/_tests/latest] is one, and a loop is
   easy to leave behind). Following it would meet the unit again under a
   second path, read as two libraries defining one name. *)
let check_symlink ~name () =
  let root =
    build_root name
      [ ("_build/default/pkg/lib/.fix.objs/byte/colour.cmti", colour) ]
  in
  let link = Filename.concat root "_build/default/pkg/lib/loop" in
  if not (Sys.file_exists link) then Unix.symlink ".." link;
  Alcotest.(check string)
    "Colour.t" "transparent"
    (tag (Merlint.Type_kind.classify ~signature ~root ~path:"Colour.t" ()))

let check_library_of ?enclosing path expected () =
  Alcotest.(check string)
    path expected
    (Merlint.Type_kind.library_of ?enclosing path)

let tests =
  [
    ("plain module lowercased", `Quick, check_mangle "X509" "x509");
    ("multi-cap lowercased", `Quick, check_mangle "Merlin" "merlin");
    ("mangled suffix kept", `Quick, check_mangle "Eio__File" "eio__File");
    ("trailing namespace stripped", `Quick, check_mangle "Eio__" "eio");
    ("opam namespace stripped", `Quick, check_mangle "Opam__" "opam");
    ("triple folds to double", `Quick, check_collapse "eio____File" "eio__File");
    ("double left alone", `Quick, check_collapse "wire__Private" "wire__Private");
    ("trailing double left alone", `Quick, check_collapse "eio__" "eio__");
    ("single left alone", `Quick, check_collapse "a_b" "a_b");
    (* library_of: the library a path's members are resolved against *)
    ( "wrapped sub-unit names its library",
      `Quick,
      check_library_of "Cascade__Css.declaration" "cascade" );
    ("bare head is its own library", `Quick, check_library_of "Re.t" "re");
    ( "short sibling takes the enclosing library",
      `Quick,
      check_library_of ~enclosing:"cascade" "Declaration.declaration" "cascade"
    );
    (* classify: the _intf trick must not read as abstract *)
    ( "type via include module type of is transparent",
      `Quick,
      check_classify "Colour.t" "transparent" );
    ( "abstract type stays abstract",
      `Quick,
      check_classify "Opaque.t" "abstract" );
    ("missing type is unknown", `Quick, check_classify "Colour.nope" "unknown");
    (* a short cross-unit sibling resolves only with the enclosing library *)
    ( "short sibling unresolved on its own",
      `Quick,
      check_classify "Sibling.t" "unknown" );
    ( "short sibling resolves under its library",
      `Quick,
      check_classify ~lib:"wrapfix" "Sibling.t" "transparent" );
    (* classify after a plain @check: in-tree interfaces live in the default
       build context only *)
    ( "in-tree transparent type resolves from the default context",
      `Quick,
      check_build ~name:"tk_default_transparent"
        [ ("_build/default/pkg/lib/.fix.objs/byte/colour.cmti", colour) ]
        "Colour.t" "transparent" );
    ( "in-tree abstract type stays abstract",
      `Quick,
      check_build ~name:"tk_default_abstract"
        [ ("_build/default/pkg/lib/.fix.objs/byte/opaque.cmti", opaque) ]
        "Opaque.t" "abstract" );
    ( "default context overrides a stale install",
      `Quick,
      check_build ~name:"tk_default_over_install"
        [
          ("_build/default/pkg/lib/.fix.objs/byte/shadow.cmti", colour);
          ("_build/install/default/lib/fix/shadow.cmti", opaque);
        ]
        "Shadow.t" "transparent" );
    ( "unit named twice in the default context is unknown",
      `Quick,
      check_build ~name:"tk_default_ambiguous"
        [
          ("_build/default/a/test/.a_helpers.objs/byte/twin.cmti", colour);
          ("_build/default/b/test/.b_helpers.objs/byte/twin.cmti", opaque);
          ("_build/install/default/lib/a/twin.cmti", colour);
        ]
        "Twin.t" "unknown" );
    ( "a symlinked directory is not walked",
      `Quick,
      check_symlink ~name:"tk_default_symlink" );
    ( "executable units are not indexed",
      `Quick,
      check_build ~name:"tk_default_exe"
        [ ("_build/default/pkg/bin/.main.eobjs/byte/colour.cmti", colour) ]
        "Colour.t" "unknown" );
  ]

let suite = ("type_kind", tests)
