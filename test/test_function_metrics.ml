module F = Merlint.Fact
module M = Merlint.Function_metrics

let test_empty_structure_no_values () =
  Alcotest.(check int) "no values" 0 (List.length (M.of_structure []))

let test_empty_view_exposes_metrics () =
  let view =
    Merlint.File_view.v ~filename:"empty.ml"
      ~content:(lazy "")
      ~facts:(fun () ->
        F.Facts { source = ""; imports = []; tree = Implementation [] })
      ()
  in
  Alcotest.(check int)
    "no values through file view" 0
    (List.length (Merlint.File_view.values view))

(* [branchy]'s complexity is one, plus its [if] chain, plus the costliest of
   that chain's arms: the [match] and, in its first case, an [if] whose
   condition is an [&&]. Its deepest branch sits three levels in. [data] is a
   record of three constant fields; [local] counts the cases of a [match] in
   the module a [let module] binds, read through a local [open]. *)
let metrics_ml =
  {|let branchy x y =
  if x > 0 then
    match y with
    | Some z -> if z > 1 && x < 3 then 1 else 2
    | None -> 0
  else if x < 0 then (while false do () done; 3)
  else 4

type r = { a : int; b : string; c : bool }

let data = { a = 1; b = "b"; c = true }

let local x =
  let open List in
  let module N = struct let n = match x with 0 -> 1 | _ -> 2 end in
  length [ N.n ]
|}

let test_metrics_of_a_built_unit () =
  Built_project.with_project
    [ ("dune", "(library (name metrics))\n"); ("metrics.ml", metrics_ml) ]
  @@ fun p ->
  match Built_project.facts p "metrics.ml" with
  | Facts { tree = Implementation structure; _ } ->
      let values = M.of_structure structure in
      let find name =
        match List.find_opt (fun (v : M.value) -> v.name = name) values with
        | Some v -> v
        | None -> Alcotest.failf "no value %s" name
      in
      let branchy = find "branchy" in
      Alcotest.(check bool) "branchy is a function" true branchy.is_function;
      Alcotest.(check int) "branchy's complexity" 5 branchy.complexity;
      Alcotest.(check int) "branchy's nesting" 3 branchy.nesting;
      Alcotest.(check int) "branchy's match cases" 2 branchy.match_cases;
      let data = find "data" in
      Alcotest.(check bool) "data is pure data" true data.pure_data;
      Alcotest.(check int) "data's record fields" 3 data.trailing_record_fields;
      Alcotest.(check int) "data's line" 11 data.loc.start.line;
      let local = find "local" in
      Alcotest.(check int)
        "the let module's match is counted" 2 local.match_cases
  | _ -> Alcotest.fail "metrics.ml has no facts"

let tests =
  [
    ("empty_structure_has_no_values", `Quick, test_empty_structure_no_values);
    ("empty_view_exposes_no_metrics", `Quick, test_empty_view_exposes_metrics);
    ("metrics_of_a_built_unit", `Quick, test_metrics_of_a_built_unit);
  ]

let suite = ("function_metrics", tests)
