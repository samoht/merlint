(** Simple profiling module for measuring execution times *)

type operation_type =
  | Merlin of string
  | Parse of string
  | File_rule of { rule_code : string; filename : string }
  | Project_rule of string
  | Other of string

type timing = { operation : operation_type; duration : float }

(* File and project rules run on every domain of the executor pool, so the
   timings are appended with a compare-and-set. *)
type t = { clock : unit -> float; timings : timing list Atomic.t }

let v ?(clock = Unix.gettimeofday) () = { clock; timings = Atomic.make [] }

let rec add_timing t timing =
  let seen = Atomic.get t.timings in
  if not (Atomic.compare_and_set t.timings seen (timing :: seen)) then
    add_timing t timing

let timings t = List.rev (Atomic.get t.timings)

let pp ppf t =
  let n = List.length (Atomic.get t.timings) in
  Fmt.pf ppf "Profiling state with %d timing%s" n (if n = 1 then "" else "s")

(* The loads a rule forces, summed in the rule's own fiber so that a load
   another fiber runs meanwhile is not subtracted from it. *)
let forced_loads : float ref Eio.Fiber.key = Eio.Fiber.create_key ()

let rule t operation f =
  let loads = ref 0.0 in
  let start = t.clock () in
  Fun.protect
    ~finally:(fun () ->
      let duration = t.clock () -. start -. !loads in
      add_timing t { operation; duration })
    (fun () -> Eio.Fiber.with_binding forced_loads loads f)

let forced t operation f =
  let start = t.clock () in
  Fun.protect
    ~finally:(fun () ->
      let duration = t.clock () -. start in
      add_timing t { operation; duration };
      match Eio.Fiber.get forced_loads with
      | Some loads -> loads := !loads +. duration
      | None -> ())
    f

let load t ~file f = forced t (Merlin file) f
let parse t ~file f = forced t (Parse file) f

let file_rule t ~rule:code ~file f =
  rule t (File_rule { rule_code = code; filename = file }) f

let project_rule t ~rule:code f = rule t (Project_rule code) f

let rec take n = function
  | [] -> []
  | _ when n <= 0 -> []
  | h :: t -> h :: take (n - 1) t

let ms f = Fmt.str "%.1f" (f *. 1000.0)

let aggregate_timings timings =
  let merlin_time = ref 0.0 in
  let file_rules_time = ref 0.0 in
  let project_rules_time = ref 0.0 in
  let other_time = ref 0.0 in
  let parse_time = ref 0.0 in
  let parse_count = ref 0 in
  let merlin_count = ref 0 in
  let file_rule_count = ref 0 in
  let project_rule_count = ref 0 in
  List.iter
    (fun { operation; duration } ->
      match operation with
      | Merlin _ ->
          merlin_time := !merlin_time +. duration;
          incr merlin_count
      | Parse _ ->
          parse_time := !parse_time +. duration;
          incr parse_count
      | File_rule _ ->
          file_rules_time := !file_rules_time +. duration;
          incr file_rule_count
      | Project_rule _ ->
          project_rules_time := !project_rules_time +. duration;
          incr project_rule_count
      | Other _ -> other_time := !other_time +. duration)
    timings;
  ( (!merlin_time, !parse_time),
    !file_rules_time,
    !project_rules_time,
    !other_time,
    (!merlin_count, !parse_count),
    !file_rule_count,
    !project_rule_count )

let summary_columns =
  Console.Table.
    [
      column (Console.View.text "Operation");
      column ~align:`Right (Console.View.text "Count");
      column ~align:`Right (Console.View.text "Total (ms)");
      column ~align:`Right (Console.View.text "Avg (ms)");
      column ~align:`Right (Console.View.text "% Time");
    ]

let summary_rows ~merlin_time:(merlin_time, parse_time) ~file_rules_time
    ~project_rules_time ~merlin_count:(merlin_count, parse_count)
    ~file_rule_count ~project_rule_count =
  let total_time =
    merlin_time +. parse_time +. file_rules_time +. project_rules_time
  in
  let pct t =
    if total_time > 0.0 then Fmt.str "%.1f%%" (t /. total_time *. 100.0) else ""
  in
  let avg t c =
    if c > 0 then Fmt.str "%.1f" (t *. 1000.0 /. float_of_int c) else ""
  in
  let total_count =
    merlin_count + parse_count + file_rule_count + project_rule_count
  in
  let rows = ref [] in
  let add name count time =
    if count > 0 then
      rows :=
        [ name; string_of_int count; ms time; avg time count; pct time ]
        :: !rows
  in
  add "Typed-tree loads" merlin_count merlin_time;
  add "Source parses" parse_count parse_time;
  add "File Rules" file_rule_count file_rules_time;
  add "Project Rules" project_rule_count project_rules_time;
  rows := [ "Total"; string_of_int total_count; ms total_time; ""; "" ] :: !rows;
  List.rev !rows

let print_totals t =
  let timings = timings t in
  if timings = [] then ()
  else
    let ( merlin_time,
          file_rules_time,
          project_rules_time,
          _other_time,
          merlin_count,
          file_rule_count,
          project_rule_count ) =
      aggregate_timings timings
    in
    let rows =
      summary_rows ~merlin_time ~file_rules_time ~project_rules_time
        ~merlin_count ~file_rule_count ~project_rule_count
    in
    Fmt.pr "@.[Profiling Summary]@.";
    let table =
      Console.Table.view ~border:Console.Border.none summary_columns
        (List.map (List.map Console.View.text) rows)
    in
    Fmt.pr "%a@." Console.View.pp table;
    (* Sections that enter compiler-libs serialise on one lock; [blocked]
       counts the entries that stopped a domain until another released it. *)
    let lock = Merlin.Cl_lock.stats () in
    Fmt.pr
      "Compiler-libs lock: %d entries, %d blocked, %s ms waiting, %s ms held@."
      lock.entries lock.blocked (ms lock.wait) (ms lock.hold);
    (* The phases run at once across domains, so no phase's system time can be
       told apart from another's; the process's totals are what can be read. *)
    let cpu = Unix.times () in
    Fmt.pr "Process CPU: %s ms user, %s ms system@." (ms cpu.tms_utime)
      (ms cpu.tms_stime)

let aggregate_file_timings timings =
  let file_timings =
    List.filter_map
      (fun { operation; duration } ->
        match operation with
        | Merlin filename -> Some (filename, true, duration)
        | File_rule { filename; _ } -> Some (filename, false, duration)
        | _ -> None)
      timings
  in
  if file_timings = [] then []
  else
    let by_file = Hashtbl.create 32 in
    List.iter
      (fun (file, is_merlin, dur) ->
        let m, r, c =
          try Hashtbl.find by_file file with Not_found -> (0.0, 0.0, 0)
        in
        if is_merlin then Hashtbl.replace by_file file (m +. dur, r, c)
        else Hashtbl.replace by_file file (m, r +. dur, c + 1))
      file_timings;
    Hashtbl.fold
      (fun file (merlin, rules, count) acc ->
        (file, merlin, rules, count) :: acc)
      by_file []

let format_file_rows sorted =
  let top = take 10 sorted in
  let remaining = List.length sorted - List.length top in
  let total_merlin =
    List.fold_left (fun acc (_, m, _, _) -> acc +. m) 0.0 sorted
  in
  let total_rules =
    List.fold_left (fun acc (_, _, r, _) -> acc +. r) 0.0 sorted
  in
  let rows =
    List.map
      (fun (file, merlin, rules, count) ->
        [ file; ms merlin; ms rules; string_of_int count; ms (merlin +. rules) ])
      top
  in
  let rows =
    if remaining > 0 then
      rows @ [ [ Fmt.str "... (%d more)" remaining; ""; ""; ""; "" ] ]
    else rows
  in
  rows
  @ [
      [
        Fmt.str "Total (%d files)" (List.length sorted);
        ms total_merlin;
        ms total_rules;
        string_of_int (List.length sorted);
        ms (total_merlin +. total_rules);
      ];
    ]

let print_file_summary t =
  let timings = timings t in
  if timings = [] then ()
  else
    let file_stats = aggregate_file_timings timings in
    if file_stats = [] then ()
    else
      let sorted =
        List.sort
          (fun (_, m1, r1, _) (_, m2, r2, _) ->
            Float.compare (m2 +. r2) (m1 +. r1))
          file_stats
      in
      let columns =
        Console.Table.
          [
            column (Console.View.text "File");
            column ~align:`Right (Console.View.text "Merlin (ms)");
            column ~align:`Right (Console.View.text "Rules (ms)");
            column ~align:`Right (Console.View.text "#Rules");
            column ~align:`Right (Console.View.text "Total (ms)");
          ]
      in
      let rows = format_file_rows sorted in

      Fmt.pr "@.[Top Slowest Files]@.";
      let table =
        Console.Table.view ~border:Console.Border.none columns
          (List.map (List.map Console.View.text) rows)
      in
      Fmt.pr "%a@." Console.View.pp table

let aggregate_rule_timings timings =
  let rule_timings =
    List.filter_map
      (fun { operation; duration } ->
        match operation with
        | File_rule { rule_code; _ } -> Some (rule_code, duration, false)
        | Project_rule rule_code -> Some (rule_code, duration, true)
        | _ -> None)
      timings
  in
  if rule_timings = [] then []
  else
    let by_rule = Hashtbl.create 32 in
    List.iter
      (fun (code, dur, is_project) ->
        let count, total, _ =
          try Hashtbl.find by_rule code with Not_found -> (0, 0.0, is_project)
        in
        Hashtbl.replace by_rule code (count + 1, total +. dur, is_project))
      rule_timings;
    Hashtbl.fold
      (fun code (count, total, is_project) acc ->
        (code, count, total, is_project) :: acc)
      by_rule []

let format_rule_rows sorted =
  (* Show rules > 1ms, or top 5 if none, capped at 10 *)
  let significant =
    List.filter (fun (_, _, total, _) -> total *. 1000.0 > 1.0) sorted
  in
  let to_show =
    if significant = [] then take 5 sorted
    else if List.length significant > 10 then take 10 significant
    else significant
  in
  if to_show = [] then []
  else
    let remaining = List.length sorted - List.length to_show in
    let rows =
      List.map
        (fun (code, count, total, is_project) ->
          let avg = Fmt.str "%.1f" (total *. 1000.0 /. float_of_int count) in
          [
            code;
            (if is_project then "Project" else "File");
            string_of_int count;
            ms total;
            avg;
          ])
        to_show
    in
    if remaining > 0 then
      rows @ [ [ Fmt.str "... (%d more)" remaining; ""; ""; ""; "" ] ]
    else rows

let print_rule_summary t =
  let timings = timings t in
  if timings = [] then ()
  else
    let rule_stats = aggregate_rule_timings timings in
    if rule_stats = [] then ()
    else
      let sorted =
        List.sort
          (fun (_, _, a, _) (_, _, b, _) -> Float.compare b a)
          rule_stats
      in
      let rows = format_rule_rows sorted in
      if rows = [] then ()
      else
        let columns =
          Console.Table.
            [
              column (Console.View.text "Rule");
              column (Console.View.text "Type");
              column ~align:`Right (Console.View.text "Calls");
              column ~align:`Right (Console.View.text "Total (ms)");
              column ~align:`Right (Console.View.text "Avg (ms)");
            ]
        in

        Fmt.pr "@.[Top Slowest Rules]@.";
        let table =
          Console.Table.view ~border:Console.Border.none columns
            (List.map (List.map Console.View.text) rows)
        in
        Fmt.pr "%a@." Console.View.pp table

let print_summary t =
  print_totals t;
  print_rule_summary t;
  print_file_summary t
