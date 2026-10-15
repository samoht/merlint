type payload = { stanza_name : string; directory : Fpath.t }

(** Find test stanzas that contain files in fuzz/ directories. These should use
    (executable ...) stanzas instead. *)
let check (ctx : Context.project) =
  List.filter_map
    (fun (t : Project_index.source_stanza) ->
      let fuzz_files =
        t.files
        |> List.filter (fun f -> Fpath.has_ext ".ml" f && File.is_in_fuzz_dir f)
      in
      match fuzz_files with
      | [] -> None
      | file :: _ ->
          let dir = Fpath.parent file in
          let loc = Loc.in_file Fpath.(dir / "dune") in
          Some (Issue.v ~loc { stanza_name = t.name; directory = dir }))
    (Context.test_stanzas ctx)

let pp ppf { stanza_name; directory = _ } =
  Fmt.pf ppf
    "Fuzz stanza '%s' uses (test ...) - use (executable ...) with (rule (alias \
     runtest) ...) instead"
    stanza_name

let rule =
  Rule.v ~code:"E722" ~title:"Fuzz Uses Test Stanza" ~category:Testing
    ~hint:
      "Fuzz targets should use (executable ...) stanzas with explicit (rule \
       (alias runtest) ...) and (rule (alias fuzz) ...) rules, not (test ...) \
       stanzas. This enables property-based testing during dune test and \
       separate AFL campaign workflows."
    ~examples:[] ~pp (Project check)
