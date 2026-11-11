type payload = { lines : int; threshold : int }

let lines content =
  let n = String.length content in
  let newlines = ref 0 in
  String.iter (fun c -> if c = '\n' then incr newlines) content;
  if n > 0 && content.[n - 1] <> '\n' then !newlines + 1 else !newlines

let check (ctx : Context.file) =
  let filename = Context.filename ctx in
  let generated () =
    match ctx.Context.project_index with
    | Some idx ->
        Project_index.is_generated_source_file idx
          (Project_index.Path.fpath (Context.file_path ctx))
    | None -> false
  in
  if (not (Filename.check_suffix filename ".ml")) || generated () then []
  else
    let threshold = ctx.Context.config.max_module_length in
    let lines = lines (Context.content ctx) in
    if lines <= threshold then []
    else
      let loc =
        Merlin.Location.v ~file:filename ~start_line:1 ~start_col:0
          ~end_line:lines ~end_col:0
      in
      [
        Issue.v ~loc ~severity:(lines - threshold) ~measure:lines
          { lines; threshold };
      ]

let pp ppf { lines; threshold } =
  Fmt.pf ppf "Module is %d lines long (threshold: %d)" lines threshold

let rule =
  Rule.v ~code:"E015" ~title:"Long Modules" ~category:Complexity
    ~hint:
      "This issue means a module's implementation is too long to hold in mind \
       or to review as one unit. Fix it by splitting the module along the \
       concerns it mixes, each part with its own interface, and keeping the \
       original module as the composition of the parts. Raising the bound or \
       excluding the file does not fix it. A module a dune rule generates is \
       skipped: its generator answers for it. Tests count: split a long test \
       module by the module or the behaviour each group of cases covers."
    ~examples:
      [ Example.bad Examples.E015.bad_ml; Example.good Examples.E015.good_ml ]
    ~pp (File check)
