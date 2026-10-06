let with_fixture ~allow_empty ~artifact ~other_empty ~test_tool f =
  let dir = Filename.temp_dir "dependency-collector" "" in
  let write name contents =
    let oc = open_out (Filename.concat dir name) in
    Fun.protect
      ~finally:(fun () -> close_out oc)
      (fun () -> output_string oc contents)
  in
  Fun.protect
    ~finally:(fun () -> ignore (Sys.command ("rm -rf " ^ Filename.quote dir)))
    (fun () ->
      let flag b = if b then "(allow_empty)" else "" in
      write "dune-project"
        (Fmt.str
           "(lang dune 3.21)\n\
            (package (name bundle) %s (depends support))\n\
            %s\n"
           (flag allow_empty)
           (if other_empty then "(package (name other) (allow_empty))" else ""));
      write "bundle.opam" "opam-version: \"2.0\"\ndepends: [\"support\"]\n";
      if other_empty then write "other.opam" "opam-version: \"2.0\"\n";
      Unix.mkdir (Filename.concat dir "support") 0o755;
      write "support/dune-project"
        "(lang dune 3.21)\n(package (name support))\n";
      write "support/support.opam" "opam-version: \"2.0\"\n";
      write "support/dune" "(library (name support) (public_name support))\n";
      write "support/support.ml" "let answer = 42\n";
      write "support/README.md" "Support\n";
      write "support/LICENSE.md" "ISC\n";
      Unix.mkdir (Filename.concat dir "tool") 0o755;
      write "tool/dune-project" "(lang dune 3.21)\n(package (name tool))\n";
      write "tool/tool.opam" "opam-version: \"2.0\"\n";
      write "tool/dune"
        "(executable (name tool) (public_name tool) (package tool))\n";
      write "tool/tool.ml" "let () = ()\n";
      write "tool/README.md" "Tool\n";
      write "tool/LICENSE.md" "ISC\n";
      write "dune"
        ("(executable (name helper) (modules helper) (libraries support))\n"
        ^ (if test_tool then
             "(rule (alias runtest) (package bundle) (action (run \
              %{exe:helper.exe})))\n"
           else "")
        ^ "(rule (alias runtest) (package bundle) (action (run %{bin:tool})))\n"
        ^ artifact);
      write "helper.ml" "let () = ignore Support.answer\n";
      write "main.ml" "let () = ()\n";
      write "api.ml" "let answer = 1\n";
      write "payload.txt" "payload\n";
      Eio_main.run @@ fun env ->
      let index =
        Project_index.build ~installed:Skip ~fs:(Eio.Stdenv.fs env)
          ~monorepo:(Fpath.v dir) ()
      in
      let ctx =
        Merlint.Context.project ~config:Merlint.Config.default
          ~project_root:(Merlint.Context.path dir) ~analyze_set:[]
          ~index:(lazy index)
          ()
      in
      f ctx)

(* Every fixture's root rule runs [%{bin:tool}], which the in-tree package
   [tool] installs and [bundle] does not declare: [missing] is the E941 count
   that demand earns. *)
let check ?(test_tool = true) ~allow_empty ~artifact ~other_empty ~metadata
    ~dependency ~missing () =
  with_fixture ~allow_empty ~artifact ~other_empty ~test_tool @@ fun ctx ->
  let findings rule = Merlint.Rule.Run.project rule ctx |> List.length in
  Alcotest.(check int) "metadata findings" metadata (findings Merlint.E913.rule);
  Alcotest.(check int)
    "dependency findings" dependency
    (findings Merlint.E943.rule);
  Alcotest.(check int)
    "missing dependency findings" missing
    (findings Merlint.E941.rule)

let suite =
  ( "project_index",
    [
      Alcotest.test_case "declared collector keeps private test tools" `Quick
        (check ~allow_empty:true ~artifact:"" ~other_empty:false ~metadata:0
           ~dependency:0 ~missing:0);
      Alcotest.test_case "declared collector keeps private development tools"
        `Quick
        (check ~test_tool:false ~allow_empty:true ~artifact:""
           ~other_empty:false ~metadata:0 ~dependency:0 ~missing:0);
      Alcotest.test_case "ordinary development tools retain package checks"
        `Quick
        (check ~test_tool:false ~allow_empty:false ~artifact:""
           ~other_empty:false ~metadata:1 ~dependency:1 ~missing:1);
      Alcotest.test_case "ordinary private tools retain package checks" `Quick
        (check ~allow_empty:false ~artifact:"" ~other_empty:false ~metadata:1
           ~dependency:1 ~missing:1);
      Alcotest.test_case "another empty package is no authorization" `Quick
        (check ~allow_empty:false ~artifact:"" ~other_empty:true ~metadata:1
           ~dependency:1 ~missing:1);
      Alcotest.test_case "public library retains package checks" `Quick
        (check ~allow_empty:true
           ~artifact:"(library (name api) (public_name bundle) (modules api))\n"
           ~other_empty:false ~metadata:1 ~dependency:1 ~missing:1);
      Alcotest.test_case "public binary retains package checks" `Quick
        (check ~allow_empty:true
           ~artifact:
             "(executable (name main) (public_name main) (package bundle) \
              (modules main))\n"
           ~other_empty:false ~metadata:1 ~dependency:1 ~missing:1);
      Alcotest.test_case "installed file retains package checks" `Quick
        (check ~allow_empty:true
           ~artifact:
             "(install (section share) (package bundle) (files payload.txt))\n"
           ~other_empty:false ~metadata:1 ~dependency:1 ~missing:1);
    ] )
