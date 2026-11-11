type payload =
  | Repeated_targets of { declaration : string list; targets : string list }
  | Overlap of {
      left : string list;
      right : string list;
      modules : string list;
      targets : string list;
    }

type declaration = { targets : string list; modules : string list }

let intersection left right = List.filter (fun x -> List.mem x right) left

(* The index expands one grouped declaration into its native targets. Keep its
   original identity: those targets intentionally share the declaration's module
   set, even when separate declarations have byte-identical source text. *)
let declarations index stanzas =
  List.map (fun (s : Project_index.source_stanza) -> s.declaration) stanzas
  |> List.sort_uniq Int.compare
  |> List.map (fun ordinal ->
      let rows =
        List.filter
          (fun (s : Project_index.source_stanza) -> s.declaration = ordinal)
          stanzas
      in
      {
        targets =
          List.map (fun (s : Project_index.source_stanza) -> s.name) rows
          |> List.sort String.compare;
        modules =
          rows
          |> List.concat_map (fun (s : Project_index.source_stanza) -> s.files)
          |> List.map (Project_index.module_name_of_file index)
          |> List.sort_uniq String.compare;
      })

let conflict left right =
  let modules = intersection left.modules right.modules in
  let targets = intersection left.targets right.targets in
  if modules = [] && targets = [] then None
  else
    Some
      (Overlap { left = left.targets; right = right.targets; modules; targets })

let repeated_targets declaration =
  let rec repeated = function
    | first :: (second :: _ as rest) ->
        if first = second then first :: repeated rest else repeated rest
    | _ -> []
  in
  match repeated declaration.targets |> List.sort_uniq String.compare with
  | [] -> None
  | targets ->
      Some (Repeated_targets { declaration = declaration.targets; targets })

let rec conflicts = function
  | [] -> []
  | first :: rest -> List.filter_map (conflict first) rest @ conflicts rest

let check (ctx : Context.project) =
  let stanzas =
    Context.test_stanzas ctx
    |> List.filter (fun (s : Project_index.source_stanza) -> s.enabled)
  in
  let dirs =
    stanzas
    |> List.map (fun (s : Project_index.source_stanza) -> s.dir)
    |> List.sort_uniq Fpath.compare
  in
  let index = Context.index ctx in
  List.concat_map
    (fun dir ->
      let local =
        List.filter
          (fun (s : Project_index.source_stanza) -> Fpath.equal s.dir dir)
          stanzas
      in
      let loc =
        Merlin.Location.v
          ~file:(Fpath.to_string Fpath.(dir / "dune"))
          ~start_line:1 ~start_col:0 ~end_line:1 ~end_col:0
      in
      let declarations = declarations index local in
      List.filter_map repeated_targets declarations @ conflicts declarations
      |> List.map (Issue.v ~loc))
    dirs

let pp ppf = function
  | Repeated_targets { declaration; targets } ->
      Fmt.pf ppf "Test declaration '%s' repeats targets: %s"
        (String.concat " + " declaration)
        (String.concat ", " targets)
  | Overlap { left; right; modules; targets } ->
      Fmt.pf ppf "Test declarations '%s' and '%s' %s the same %s: %s"
        (String.concat " + " left)
        (String.concat " + " right)
        (if targets = [] then "claim" else "declare")
        (if targets = [] then "modules" else "targets")
        (String.concat ", " (if targets = [] then modules else targets))

let rule =
  Rule.v ~code:"E620" ~title:"Conflicting Test Stanza Ownership"
    ~category:Testing
    ~hint:
      "Separate test declarations that share modules make unqualified module \
       artifact lookups ambiguous, and duplicate executable targets conflict. \
       Use disjoint module sets for independent process tests; targets within \
       one grouped tests declaration may share modules."
    ~examples:[] ~pp (Project check)
