open Merlint

let add_pattern pattern rules exclusions =
  Rule_config.add { Rule_config.pattern; rules; config_dir = "" } exclusions

let add_pattern_in ~config_dir pattern rules exclusions =
  Rule_config.add { Rule_config.pattern; rules; config_dir } exclusions

let test_empty () =
  let exclusions = Rule_config.empty in
  Alcotest.(check bool)
    "empty exclusions don't exclude anything" false
    (Rule_config.should_exclude exclusions ~rule:"E100" ~file:"test.ml")

let test_single_pattern_single_rule () =
  let exclusions = add_pattern "test/*.ml" [ "E100" ] Rule_config.empty in
  Alcotest.(check bool)
    "matches pattern and rule" true
    (Rule_config.should_exclude exclusions ~rule:"E100" ~file:"test/foo.ml");
  Alcotest.(check bool)
    "doesn't match different rule" false
    (Rule_config.should_exclude exclusions ~rule:"E200" ~file:"test/foo.ml");
  Alcotest.(check bool)
    "doesn't match different file" false
    (Rule_config.should_exclude exclusions ~rule:"E100" ~file:"lib/foo.ml")

(* A path the overlay reads as absent is a pattern with no glob character: it
   names that path alone, whatever regex characters the name holds, and the
   globs beside it keep their meaning. *)
let test_matcher () =
  let matches =
    Rule_config.matcher [ "lib/a+b.ml"; "lib/c.ml"; "test/*.ml"; "vendor/**" ]
  in
  let check name want file = Alcotest.(check bool) name want (matches file) in
  check "a literal path" true "lib/c.ml";
  check "a literal with a regex character" true "lib/a+b.ml";
  check "no prefix of a literal" false "lib/c.mli";
  check "no suffix of a literal" false "x/lib/c.ml";
  check "a dot is no wildcard" false "lib/cxml";
  check "a segment glob" true "test/foo.ml";
  check "a segment glob stays in its segment" false "test/sub/foo.ml";
  check "a deep glob" true "vendor/a/b/c.ml";
  check "nothing else" false "src/foo.ml";
  Alcotest.(check bool)
    "no pattern matches nothing" false
    (Rule_config.matcher [] "lib/c.ml")

let test_multiple_patterns () =
  let exclusions =
    Rule_config.empty
    |> add_pattern "test/*.ml" [ "E100" ]
    |> add_pattern "lib/generated/*.ml" [ "E200"; "E300" ]
  in
  Alcotest.(check bool)
    "matches first pattern" true
    (Rule_config.should_exclude exclusions ~rule:"E100" ~file:"test/bar.ml");
  Alcotest.(check bool)
    "matches second pattern rule E200" true
    (Rule_config.should_exclude exclusions ~rule:"E200"
       ~file:"lib/generated/code.ml");
  Alcotest.(check bool)
    "matches second pattern rule E300" true
    (Rule_config.should_exclude exclusions ~rule:"E300"
       ~file:"lib/generated/code.ml");
  Alcotest.(check bool)
    "doesn't match wrong combination" false
    (Rule_config.should_exclude exclusions ~rule:"E100"
       ~file:"lib/generated/code.ml")

let test_wildcard_patterns () =
  let exclusions =
    Rule_config.empty
    |> add_pattern "**/*.test.ml" [ "E400" ]
    |> add_pattern "lib/rules/e*.ml" [ "E500" ]
  in
  Alcotest.(check bool)
    "matches recursive wildcard" true
    (Rule_config.should_exclude exclusions ~rule:"E400"
       ~file:"deep/nested/dir/file.test.ml");
  Alcotest.(check bool)
    "matches single character wildcard" true
    (Rule_config.should_exclude exclusions ~rule:"E500"
       ~file:"lib/rules/e100.ml");
  Alcotest.(check bool)
    "doesn't match non-e prefix" false
    (Rule_config.should_exclude exclusions ~rule:"E500"
       ~file:"lib/rules/rule.ml")

let test_exact_match () =
  let exclusions = add_pattern "lib/specific.ml" [ "E600" ] Rule_config.empty in
  Alcotest.(check bool)
    "matches exact file" true
    (Rule_config.should_exclude exclusions ~rule:"E600" ~file:"lib/specific.ml");
  Alcotest.(check bool)
    "doesn't match similar file" false
    (Rule_config.should_exclude exclusions ~rule:"E600" ~file:"lib/specific2.ml")

let test_prefix_patterns () =
  let exclusions = add_pattern "lib/prose*.ml" [ "E330" ] Rule_config.empty in
  Alcotest.(check bool)
    "matches prefix pattern" true
    (Rule_config.should_exclude exclusions ~rule:"E330" ~file:"lib/prose_foo.ml");
  Alcotest.(check bool)
    "matches prefix pattern without suffix" true
    (Rule_config.should_exclude exclusions ~rule:"E330" ~file:"lib/prose.ml");
  Alcotest.(check bool)
    "doesn't match different prefix" false
    (Rule_config.should_exclude exclusions ~rule:"E330" ~file:"lib/process.ml")

let test_config_dir_relative_patterns () =
  let exclusions =
    Rule_config.empty
    |> add_pattern_in ~config_dir:"ocaml-observe" "lib/memtrace/trace.ml"
         [ "E100" ]
  in
  Alcotest.(check bool)
    "matches file relative to config dir" true
    (Rule_config.should_exclude exclusions ~rule:"E100"
       ~file:"ocaml-observe/lib/memtrace/trace.ml");
  Alcotest.(check bool)
    "does not match sibling directory" false
    (Rule_config.should_exclude exclusions ~rule:"E100"
       ~file:"other/lib/trace.ml")

let test_pp () =
  let exclusions =
    Rule_config.empty
    |> add_pattern "test/*.ml" [ "E100"; "E200" ]
    |> add_pattern "lib/*.ml" [ "E300" ]
  in
  let output = Fmt.to_to_string Rule_config.pp exclusions in
  (* Just check that it produces some output without crashing *)
  Alcotest.(check bool) "pp produces output" true (String.length output > 0)

let test_equal () =
  let exclusions1 = add_pattern "*.ml" [ "E100" ] Rule_config.empty in
  let exclusions2 = add_pattern "*.ml" [ "E100" ] Rule_config.empty in
  let exclusions3 = add_pattern "*.ml" [ "E200" ] Rule_config.empty in
  Alcotest.(check bool)
    "equal exclusions are equal" true
    (Rule_config.equal exclusions1 exclusions2);
  Alcotest.(check bool)
    "different exclusions are not equal" false
    (Rule_config.equal exclusions1 exclusions3)

(* A catch-all ["*"] exclusion (the vendored-tree pattern) is reported as
   wildcard-excluded so the engine keeps it out of the suppression stats; a
   specific-rule exclusion is not. *)
let test_is_wildcard_excluded () =
  let vendor = add_pattern "vendor/**/*.ml" [ "*" ] Rule_config.empty in
  Alcotest.(check bool)
    "vendored file is wildcard-excluded" true
    (Rule_config.is_wildcard_excluded vendor ~file:"vendor/lib/x.ml");
  Alcotest.(check bool)
    "non-vendored file is not wildcard-excluded" false
    (Rule_config.is_wildcard_excluded vendor ~file:"lib/x.ml");
  let specific = add_pattern "lib/legacy.ml" [ "E001" ] Rule_config.empty in
  Alcotest.(check bool)
    "specific-rule exclusion is not wildcard" false
    (Rule_config.is_wildcard_excluded specific ~file:"lib/legacy.ml")

let suite =
  ( "rule_config",
    [
      ("empty", `Quick, test_empty);
      ("matcher", `Quick, test_matcher);
      ("single pattern single rule", `Quick, test_single_pattern_single_rule);
      ("multiple patterns", `Quick, test_multiple_patterns);
      ("wildcard patterns", `Quick, test_wildcard_patterns);
      ("exact match", `Quick, test_exact_match);
      ("prefix patterns", `Quick, test_prefix_patterns);
      ("config-dir relative patterns", `Quick, test_config_dir_relative_patterns);
      ("is_wildcard_excluded", `Quick, test_is_wildcard_excluded);
      ("pp", `Quick, test_pp);
      ("equal", `Quick, test_equal);
    ] )
