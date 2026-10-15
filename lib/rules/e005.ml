type payload = { name : string; length : int; threshold : int }
(** Payload for function length issues *)

let log_src = Logs.Src.create "merlint.rules.e005" ~doc:"E005 rule diagnostics"

module Log = (val Logs.src_log log_src : Logs.LOG)

type config = { max_function_length : int }

let function_threshold config value =
  config.max_function_length
  + (value.Function_metrics.match_cases * 2)
  + value.trailing_record_fields

(* The metrics of the binding of [name] on the line [loc] starts: a name alone
   also matches a binding of a nested module. *)
let metric_at metrics name (loc : Merlin.Location.t) =
  List.find_opt
    (fun (value : Function_metrics.value) ->
      String.equal value.name name
      && Int.equal value.loc.loc_start.pos_lnum loc.start.line)
    metrics

let issue_of_item ~config ~metrics item =
  let module Item = File_view.Item in
  match Item.kind item with
  | Item.Value ->
      let loc = File_view.Item.loc item in
      let name = File_view.Item.name item in
      let length = loc.end_.line - loc.start.line + 1 in
      let value = metric_at metrics name loc in
      if
        match value with
        | Some (v : Function_metrics.value) -> v.pure_data
        | None -> false
      then (
        Log.debug (fun m -> m "Skipping pure data structure: %s" name);
        None)
      else
        let threshold =
          match value with
          | Some value -> function_threshold config value
          | None -> config.max_function_length
        in
        if length <= threshold then None
        else
          Some
            (Issue.v ~loc ~severity:(length - threshold) ~measure:length
               { name; length; threshold })
  | _ -> None

let check (ctx : Context.file) =
  let config =
    { max_function_length = ctx.Context.config.max_function_length }
  in
  let filename = Context.filename ctx in
  let project_file = Context.project_relative_file ctx in
  Log.debug (fun m ->
      m "E005: Checking %s (is_test=%b)" filename (File.is_test project_file));
  if File.is_test project_file then []
  else
    List.filter_map
      (issue_of_item ~config ~metrics:(Context.values ctx))
      (File_view.typed_items (Context.view ctx))

let pp ppf { name; length; threshold } =
  Fmt.pf ppf "Function '%s' is %d lines long (threshold: %d)" name length
    threshold

let rule =
  Rule.v ~code:"E005" ~title:"Long Functions" ~category:Complexity
    ~hint:
      "This issue means your functions are too long and hard to read. Fix them \
       by extracting logical sections into separate functions with descriptive \
       names. Note: Functions with pattern matching get additional allowance \
       (2 lines per case). Pure data structures (lists, records) are exempt \
       from length checks. For better readability, consider using helper \
       functions for complex logic. Aim for functions under 50 lines of actual \
       logic."
    ~examples:
      [ Example.bad Examples.E005.bad_ml; Example.good Examples.E005.good_ml ]
    ~pp (File check)
