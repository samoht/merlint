(* The fact format: the names a path prints as and the identity of a
   binding. *)

module F = Merlint.Fact

let local name stamp = { F.Ident.name; stamp; scope = Local }
let unit_ident name = { F.Ident.name; stamp = 0; scope = Persistent }

(* [Path.name] prints as the compiler's [Path.name]: dotted components, an
   application in parentheses, a derived constructor type by its name. *)
let test_path_name () =
  let list_map =
    F.Path.(Dot (Dot (Ident (unit_ident "Stdlib"), "List"), "map"))
  in
  Alcotest.(check string) "dotted" "Stdlib.List.map" (F.Path.name list_map);
  let applied =
    F.Path.(Dot (Apply (Ident (unit_ident "F"), Ident (unit_ident "X")), "t"))
  in
  Alcotest.(check string) "applied" "F(X).t" (F.Path.name applied);
  Alcotest.(check string)
    "inline record" "t.A"
    (F.Path.name (Derived (Ident (local "t" 1), Some "A")));
  Alcotest.(check string) "predef" "int" (F.Path.name (F.Path.predef "int"));
  Alcotest.(check (option (pair string (list string))))
    "flatten"
    (Some ("Stdlib", [ "List"; "map" ]))
    (Option.map
       (fun (id, rest) -> (F.Ident.name id, rest))
       (F.Path.flatten list_map));
  Alcotest.(check bool)
    "an application does not flatten" true
    (Option.is_none (F.Path.flatten applied))

(* Two local bindings of one name are two bindings; a unit is one whatever
   stamp a reader gave it. A [same] that compares names alone fails the
   first. *)
let test_ident_same () =
  Alcotest.(check bool)
    "one local" true
    (F.Ident.same (local "x" 1) (local "x" 1));
  Alcotest.(check bool)
    "two locals" false
    (F.Ident.same (local "x" 1) (local "x" 2));
  Alcotest.(check bool)
    "one unit" true
    (F.Ident.same (unit_ident "Stdlib")
       { (unit_ident "Stdlib") with stamp = 7 });
  Alcotest.(check bool)
    "a local is no unit" false
    (F.Ident.same (local "Stdlib" 0) (unit_ident "Stdlib"))

let suite =
  ( "fact",
    [
      Alcotest.test_case "path names" `Quick test_path_name;
      Alcotest.test_case "identifiers" `Quick test_ident_same;
    ] )
