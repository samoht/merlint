open Fact

type complexity = {
  total : int;
  if_then_else : int;
  matches : int;
  try_handlers : int;
  boolean_operators : int;
  loops : int;
}

type value = {
  name : string;
  loc : loc;
  is_function : bool;
  complexity : int;
  complexity_breakdown : complexity;
  nesting : int;
  match_cases : int;
  trailing_record_fields : int;
  pure_data : bool;
}

let empty =
  {
    total = 0;
    if_then_else = 0;
    matches = 0;
    try_handlers = 0;
    boolean_operators = 0;
    loops = 0;
  }

let merge a b =
  {
    total = a.total + b.total;
    if_then_else = a.if_then_else + b.if_then_else;
    matches = a.matches + b.matches;
    try_handlers = a.try_handlers + b.try_handlers;
    boolean_operators = a.boolean_operators + b.boolean_operators;
    loops = a.loops + b.loops;
  }

let decision ?(if_then_else = 0) ?(matches = 0) ?(try_handlers = 0)
    ?(boolean_operators = 0) ?(loops = 0) total =
  { total; if_then_else; matches; try_handlers; boolean_operators; loops }

let sum xs = List.fold_left merge empty xs

let max_by_total xs =
  List.fold_left (fun acc x -> if x.total > acc.total then x else acc) empty xs

let clean_name_part s =
  match String.index_opt s '!' with None -> s | Some i -> String.sub s 0 i

let path_parts path =
  match Path.flatten path with
  | Some (base, suffix) -> List.map clean_name_part (Ident.name base :: suffix)
  | None ->
      Path.name path |> String.split_on_char '.'
      |> List.filter (fun s -> s <> "")
      |> List.map clean_name_part

(* The body of a local [open], which the metrics read through; a local module
   or exception is a binding of its own and is not. *)
let opened (e : Expression.t) =
  match e.desc with
  | Local ({ desc = Open _; _ }, inner) -> Some inner
  | _ -> None

let rec callee_parts (expr : Expression.t) =
  match expr.desc with
  | Ident (path, _, _) -> Some (path_parts path)
  | Apply (fn, _) -> callee_parts fn
  | _ -> Option.bind (opened expr) callee_parts

let is_boolean_operator expr =
  match callee_parts expr with
  | Some [ "Stdlib"; "&&" ]
  | Some [ "Stdlib"; "||" ]
  | Some [ "&&" ]
  | Some [ "||" ] ->
      true
  | _ -> false

let rec is_function_expr (expr : Expression.t) =
  match expr.desc with
  | Function _ -> true
  | _ -> Option.fold ~none:false ~some:is_function_expr (opened expr)

(* The expressions an application gives its arguments, the ones left out
   aside. *)
let applied args = List.filter_map snd args

let overridden fields =
  List.filter_map
    (fun (_, (field : Expression.record_field)) ->
      match field with Kept -> None | Overridden (_, e) -> Some e)
    fields

(* The module a [let module] binds, which the match-case count and the
   nesting depth read into. *)
let local_module (item : Structure.item) =
  match item.desc with Module mb -> Some mb.expr | _ -> None

let rec analyze_expr (expr : Expression.t) =
  match expr.desc with
  | If (cond, then_expr, else_expr) -> analyze_if_chain cond then_expr else_expr
  | Match (expr, cases, effects, _) ->
      let cases = List.map analyze_case cases @ List.map analyze_case effects in
      let match_decision =
        if cases = [] then empty else decision ~matches:1 1
      in
      merge match_decision (merge (analyze_expr expr) (max_by_total cases))
  | Try (expr, cases, effects) ->
      let handlers = List.length cases + List.length effects in
      let handler_decisions =
        if handlers = 0 then empty else decision ~try_handlers:1 1
      in
      let cases = List.map analyze_case cases @ List.map analyze_case effects in
      merge handler_decisions (merge (analyze_expr expr) (max_by_total cases))
  | Function _ -> empty
  | Let (_, bindings, body) ->
      merge (sum (List.map analyze_let_binding bindings)) (analyze_expr body)
  | Apply (fn, args) ->
      let boolean =
        if is_boolean_operator fn then decision ~boolean_operators:1 1
        else empty
      in
      merge boolean
        (merge (analyze_expr fn) (sum (List.map analyze_expr (applied args))))
  | Sequence (lhs, rhs) -> merge (analyze_expr lhs) (analyze_expr rhs)
  | Tuple fields -> sum (List.map (fun (_, expr) -> analyze_expr expr) fields)
  | Construct (_, _, args) | Array args -> sum (List.map analyze_expr args)
  | Record { fields; extended } ->
      merge
        (sum (List.map analyze_expr (overridden fields)))
        (match extended with Some expr -> analyze_expr expr | None -> empty)
  | Atomic_loc (expr, _, _)
  | Field (expr, _, _)
  | Lazy expr
  | Assert expr
  | Local (_, expr) ->
      analyze_expr expr
  | Setfield (record, _, _, value) ->
      merge (analyze_expr record) (analyze_expr value)
  | While (cond, body) ->
      merge (decision ~loops:1 1)
        (merge (analyze_expr cond) (analyze_expr body))
  | For { low; high; body; _ } ->
      merge (decision ~loops:1 1)
        (sum [ analyze_expr low; analyze_expr high; analyze_expr body ])
  | Letop { let_; ands; body } ->
      let binding_count = 1 + List.length ands in
      let binding_exprs =
        analyze_expr let_.expression
        :: List.map (fun (op : Binding_op.t) -> analyze_expr op.expression) ands
      in
      merge (decision binding_count)
        (merge (sum binding_exprs) (analyze_case body))
  | Variant (_, arg) -> (
      match arg with Some expr -> analyze_expr expr | None -> empty)
  | Override fields ->
      sum (List.map (fun (_, expr) -> analyze_expr expr) fields)
  | Send (expr, _) | Pack { desc = Unpack expr; _ } -> analyze_expr expr
  | Constant _ | Ident _ | New _ | Instvar _ | Setinstvar _ | Object _ | Pack _
  | Unreachable | Extension_constructor _ ->
      empty

and analyze_if_chain cond then_expr else_expr =
  let rec arms acc cond then_expr (else_expr : Expression.t option) =
    let current = merge (analyze_expr cond) (analyze_expr then_expr) in
    match else_expr with
    | Some { desc = If (cond, then_expr, else_expr); _ } ->
        arms (current :: acc) cond then_expr else_expr
    | Some expr -> analyze_expr expr :: current :: acc
    | None -> current :: acc
  in
  merge
    (decision ~if_then_else:1 1)
    (max_by_total (arms [] cond then_expr else_expr))

and analyze_case (case : Expression.case) =
  let guard =
    match case.guard with Some expr -> analyze_expr expr | None -> empty
  in
  merge guard (analyze_expr case.rhs)

and analyze_let_binding (vb : Value_binding.t) =
  if is_function_expr vb.expression then empty else analyze_expr vb.expression

let analyze_function_cases cases =
  let match_decision = if cases = [] then empty else decision ~matches:1 1 in
  merge match_decision (max_by_total (List.map analyze_case cases))

let default_values params =
  List.filter_map
    (fun (param : Function_param.t) ->
      match param.kind with Default (_, expr) -> Some expr | Pattern _ -> None)
    params

let analyze_function_params params =
  sum (List.map analyze_expr (default_values params))

let rec analyze_function_body params (body : Expression.body) =
  let params = analyze_function_params params in
  let body =
    match body with
    | Body expr -> analyze_named_body expr
    | Cases { cases; _ } -> analyze_function_cases cases
  in
  merge params body

and analyze_named_body (expr : Expression.t) =
  match expr.desc with
  | Function (params, body) -> analyze_function_body params body
  | _ -> analyze_expr expr

let complexity expr = 1 + (analyze_named_body expr).total
let complexity_breakdown expr = analyze_named_body expr
let count_list f l = List.fold_left (fun acc x -> acc + f x) 0 l

let rec count_match_cases_expr (expr : Expression.t) =
  match expr.desc with
  | Function _ -> 0
  | Match (scrutinee, cases, effects, _) ->
      List.length cases + List.length effects
      + count_match_cases_expr scrutinee
      + count_match_cases_cases cases
      + count_match_cases_cases effects
  | If (cond, then_expr, else_expr) ->
      count_match_cases_expr cond
      + count_match_cases_expr then_expr
      + Option.fold ~none:0 ~some:count_match_cases_expr else_expr
  | Try (expr, cases, effects) ->
      count_match_cases_expr expr
      + count_match_cases_cases cases
      + count_match_cases_cases effects
  | Let (_, bindings, body) ->
      count_list
        (fun (vb : Value_binding.t) ->
          if is_function_expr vb.expression then 0
          else count_match_cases_expr vb.expression)
        bindings
      + count_match_cases_expr body
  | Sequence (lhs, rhs) | Setfield (lhs, _, _, rhs) | While (lhs, rhs) ->
      count_match_cases_expr lhs + count_match_cases_expr rhs
  | Apply (fn, args) ->
      count_match_cases_expr fn
      + count_list count_match_cases_expr (applied args)
  | Tuple fields ->
      count_list (fun (_, expr) -> count_match_cases_expr expr) fields
  | Construct (_, _, args) | Array args ->
      count_list count_match_cases_expr args
  | Record { fields; extended } ->
      Option.fold ~none:0 ~some:count_match_cases_expr extended
      + count_list count_match_cases_expr (overridden fields)
  | Atomic_loc (expr, _, _)
  | Field (expr, _, _)
  | Lazy expr
  | Assert expr
  | Send (expr, _)
  | Pack { desc = Unpack expr; _ } ->
      count_match_cases_expr expr
  | Local (item, body) ->
      Option.fold ~none:0 ~some:count_match_cases_module_expr
        (local_module item)
      + count_match_cases_expr body
  | For { low; high; body; _ } ->
      count_match_cases_expr low
      + count_match_cases_expr high
      + count_match_cases_expr body
  | Letop { let_; ands; body } ->
      count_match_cases_expr let_.expression
      + count_list
          (fun (op : Binding_op.t) -> count_match_cases_expr op.expression)
          ands
      + count_match_cases_case body
  | Variant (_, arg) -> Option.fold ~none:0 ~some:count_match_cases_expr arg
  | Override fields ->
      count_list (fun (_, expr) -> count_match_cases_expr expr) fields
  | Constant _ | Ident _ | New _ | Instvar _ | Setinstvar _ | Object _ | Pack _
  | Unreachable | Extension_constructor _ ->
      0

and count_match_cases_case (case : Expression.case) =
  Option.fold ~none:0 ~some:count_match_cases_expr case.guard
  + count_match_cases_expr case.rhs

and count_match_cases_cases cases = count_list count_match_cases_case cases

and count_match_cases_module_expr (module_expr : Module_expr.t) =
  match module_expr.desc with
  | Structure items -> count_list count_match_cases_structure_item items
  | Functor (_, body) | Constraint (body, _) | Apply (body, _) | Apply_unit body
    ->
      count_match_cases_module_expr body
  | Unpack expr -> count_match_cases_expr expr
  | Ident _ -> 0

and count_match_cases_structure_item (item : Structure.item) =
  match item.desc with
  | Eval (expr, _) -> count_match_cases_expr expr
  | Value (_, bindings) ->
      count_list
        (fun (vb : Value_binding.t) ->
          if is_function_expr vb.expression then 0
          else count_match_cases_expr vb.expression)
        bindings
  | Module mb -> count_match_cases_module_expr mb.expr
  | Recmodule modules ->
      count_list
        (fun (mb : Module_binding.t) -> count_match_cases_module_expr mb.expr)
        modules
  | _ -> 0

let rec count_match_cases (expr : Expression.t) =
  match expr.desc with
  | Function (params, body) -> (
      count_list count_match_cases_expr (default_values params)
      +
      match body with
      | Body expr -> count_match_cases expr
      | Cases { cases; _ } ->
          List.length cases + count_list count_match_cases_case cases)
  | _ -> count_match_cases_expr expr

let rec trailing_record_fields_expr (expr : Expression.t) =
  match expr.desc with
  | Record { fields; _ } -> List.length fields
  | Let (_, _, body) | Sequence (_, body) | Try (body, _, _) ->
      trailing_record_fields_expr body
  | Letop { body; _ } -> trailing_record_fields_expr body.rhs
  | If (_, then_expr, None) -> trailing_record_fields_expr then_expr
  | If (_, _, Some else_expr) -> trailing_record_fields_expr else_expr
  | Function ([], Body body) -> trailing_record_fields_expr body
  | Construct (_, _, [ expr ]) | Variant (_, Some expr) ->
      trailing_record_fields_expr expr
  | _ -> Option.fold ~none:0 ~some:trailing_record_fields_expr (opened expr)

let rec trailing_record_fields (expr : Expression.t) =
  match expr.desc with
  | Function (_, Body body) -> trailing_record_fields body
  | _ -> trailing_record_fields_expr expr

let rec is_pure_data_expr (expr : Expression.t) =
  match expr.desc with
  | Construct (_, _, args) | Array args -> List.for_all is_pure_data_expr args
  | Record { fields; extended = None } ->
      List.length fields >= 3
      && List.for_all is_pure_data_expr (overridden fields)
  | Tuple fields ->
      List.for_all (fun (_, expr) -> is_pure_data_expr expr) fields
  | Variant (_, arg) -> Option.fold ~none:true ~some:is_pure_data_expr arg
  | Sequence (lhs, rhs) -> is_pure_data_expr lhs && is_pure_data_expr rhs
  | Field (expr, _, _) -> is_pure_data_expr expr
  | Constant _ | Ident _ -> true
  | _ -> false

let max_depth current_depth depths = List.fold_left max current_depth depths

let rec depth_expr ~in_closure current_depth (expr : Expression.t) =
  match expr.desc with
  | If (cond, then_expr, else_expr) ->
      let new_depth = current_depth + 1 in
      let d1 = depth_expr ~in_closure current_depth cond in
      let d2 = depth_expr ~in_closure new_depth then_expr in
      let d3 =
        match else_expr with
        | Some ({ desc = If _; _ } as nested) ->
            depth_expr ~in_closure current_depth nested
        | Some expr -> depth_expr ~in_closure new_depth expr
        | None -> new_depth
      in
      max (max d1 d2) d3
  | Match (expr, cases, effects, _) | Try (expr, cases, effects) ->
      let new_depth = current_depth + 1 in
      let case_depths =
        List.map (depth_case ~in_closure new_depth) (cases @ effects)
      in
      List.fold_left max (depth_expr ~in_closure current_depth expr) case_depths
  | While (cond, body) ->
      let new_depth = current_depth + 1 in
      max
        (depth_expr ~in_closure current_depth cond)
        (depth_expr ~in_closure new_depth body)
  | For { low; high; body; _ } ->
      let new_depth = current_depth + 1 in
      List.fold_left max new_depth
        [
          depth_expr ~in_closure current_depth low;
          depth_expr ~in_closure current_depth high;
          depth_expr ~in_closure new_depth body;
        ]
  | Function (params, body) ->
      depth_function ~in_closure:true current_depth params body
  | Let (_, bindings, body) -> depth_let ~in_closure current_depth bindings body
  | Sequence (lhs, rhs) | Setfield (lhs, _, _, rhs) ->
      max_depth current_depth
        [
          depth_expr ~in_closure current_depth lhs;
          depth_expr ~in_closure current_depth rhs;
        ]
  | Apply (fn, args) ->
      max_depth
        (depth_expr ~in_closure current_depth fn)
        (List.map (depth_expr ~in_closure current_depth) (applied args))
  | Record { fields; extended } ->
      max_depth current_depth
        (List.map
           (depth_expr ~in_closure current_depth)
           (Option.to_list extended @ overridden fields))
  | Tuple fields ->
      max_depth current_depth
        (List.map
           (fun (_, expr) -> depth_expr ~in_closure current_depth expr)
           fields)
  | Construct (_, _, args) | Array args ->
      max_depth current_depth
        (List.map (depth_expr ~in_closure current_depth) args)
  | Atomic_loc (expr, _, _)
  | Field (expr, _, _)
  | Lazy expr
  | Assert expr
  | Send (expr, _)
  | Pack { desc = Unpack expr; _ } ->
      depth_expr ~in_closure current_depth expr
  | Local (item, body) ->
      max_depth
        (depth_expr ~in_closure current_depth body)
        (List.map
           (depth_module_expr ~in_closure current_depth)
           (Option.to_list (local_module item)))
  | Letop { let_; ands; body } ->
      max_depth
        (depth_case ~in_closure current_depth body)
        (List.map
           (fun (op : Binding_op.t) ->
             depth_expr ~in_closure current_depth op.expression)
           (let_ :: ands))
  | Variant (_, arg) ->
      max_depth current_depth
        (List.map (depth_expr ~in_closure current_depth) (Option.to_list arg))
  | Override fields ->
      max_depth current_depth
        (List.map
           (fun (_, expr) -> depth_expr ~in_closure current_depth expr)
           fields)
  | Constant _ | Ident _ | New _ | Instvar _ | Setinstvar _ | Object _ | Pack _
  | Unreachable | Extension_constructor _ ->
      current_depth

and depth_case ~in_closure current_depth (case : Expression.case) =
  let guard =
    Option.fold ~none:current_depth
      ~some:(depth_expr ~in_closure current_depth)
      case.guard
  in
  max guard (depth_expr ~in_closure current_depth case.rhs)

and depth_let ~in_closure current_depth bindings body =
  let binding_depth =
    List.fold_left
      (fun acc (vb : Value_binding.t) ->
        let depth =
          if is_function_expr vb.expression then current_depth
          else depth_expr ~in_closure current_depth vb.expression
        in
        max acc depth)
      current_depth bindings
  in
  max binding_depth (depth_expr ~in_closure current_depth body)

and depth_module_expr ~in_closure current_depth (module_expr : Module_expr.t) =
  match module_expr.desc with
  | Structure items ->
      max_depth current_depth
        (List.map (depth_structure_item ~in_closure current_depth) items)
  | Functor (_, body) | Constraint (body, _) | Apply (body, _) | Apply_unit body
    ->
      depth_module_expr ~in_closure current_depth body
  | Unpack expr -> depth_expr ~in_closure current_depth expr
  | Ident _ -> current_depth

and depth_structure_item ~in_closure current_depth (item : Structure.item) =
  match item.desc with
  | Eval (expr, _) -> depth_expr ~in_closure current_depth expr
  | Value (_, bindings) ->
      max_depth current_depth
        (List.map
           (fun (vb : Value_binding.t) ->
             if is_function_expr vb.expression then current_depth
             else depth_expr ~in_closure current_depth vb.expression)
           bindings)
  | Module mb -> depth_module_expr ~in_closure current_depth mb.expr
  | Recmodule modules ->
      max_depth current_depth
        (List.map
           (fun (mb : Module_binding.t) ->
             depth_module_expr ~in_closure current_depth mb.expr)
           modules)
  | _ -> current_depth

and depth_function ~in_closure current_depth params (body : Expression.body) =
  let default_depths =
    List.map (depth_expr ~in_closure current_depth) (default_values params)
  in
  let body_depth =
    match body with
    | Body body -> depth_expr ~in_closure:true current_depth body
    | Cases { cases; _ } ->
        let match_depth = current_depth + 1 in
        max_depth match_depth
          (List.map (depth_case ~in_closure:true match_depth) cases)
  in
  max_depth body_depth default_depths

let nesting (expr : Expression.t) =
  match expr.desc with
  | Function (params, body) -> depth_function ~in_closure:false 0 params body
  | _ -> depth_expr ~in_closure:false 0 expr

let name_of_pattern (pat : Pattern.t) =
  match pat.desc with
  | Var (_, name) | Alias (_, _, name) -> Some name.txt
  | _ -> None

let of_binding (vb : Value_binding.t) =
  Option.map
    (fun name ->
      {
        name;
        loc = vb.loc;
        is_function = is_function_expr vb.expression;
        complexity = complexity vb.expression;
        complexity_breakdown = complexity_breakdown vb.expression;
        nesting = nesting vb.expression;
        match_cases = count_match_cases vb.expression;
        trailing_record_fields = trailing_record_fields vb.expression;
        pure_data = is_pure_data_expr vb.expression;
      })
    (name_of_pattern vb.pattern)

let of_anonymous (expr : Expression.t) =
  {
    name = "<anonymous>";
    loc = expr.loc;
    is_function = true;
    complexity = complexity expr;
    complexity_breakdown = complexity_breakdown expr;
    nesting = nesting expr;
    match_cases = count_match_cases expr;
    trailing_record_fields = trailing_record_fields expr;
    pure_data = false;
  }

let of_nesting_structure (structure : Structure.t) =
  let values = ref [] in
  let binding_root = ref None in
  let iterator =
    {
      Fact_iter.default with
      value_binding =
        (fun w binding ->
          Option.iter
            (fun value -> values := value :: !values)
            (of_binding binding);
          let previous = !binding_root in
          binding_root := Some binding.expression;
          Fact_iter.default.value_binding w binding;
          binding_root := previous);
      expr =
        (fun w expr ->
          if
            is_function_expr expr
            && not
                 (Option.fold ~none:false
                    ~some:(fun root -> root == expr)
                    !binding_root)
          then values := of_anonymous expr :: !values;
          Fact_iter.default.expr w expr);
    }
  in
  Fact_iter.tree iterator (Implementation structure);
  List.rev !values

let of_structure (structure : Structure.t) =
  let values = ref [] in
  let push value = values := value :: !values in
  let rec process_module_expr (module_expr : Module_expr.t) =
    match module_expr.desc with
    | Structure items -> List.iter process_structure_item items
    | Functor (_, body)
    | Constraint (body, _)
    | Apply (body, _)
    | Apply_unit body ->
        process_module_expr body
    | Ident _ | Unpack _ -> ()
  and process_structure_item (item : Structure.item) =
    match item.desc with
    | Value (_, bindings) ->
        List.filter_map of_binding bindings |> List.iter push
    | Module mb -> process_module_expr mb.expr
    | Recmodule modules ->
        List.iter
          (fun (mb : Module_binding.t) -> process_module_expr mb.expr)
          modules
    | _ -> ()
  in
  List.iter process_structure_item structure;
  List.rev !values
