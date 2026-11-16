module F = Fact

let clean_name_part s =
  match String.index_opt s '!' with None -> s | Some i -> String.sub s 0 i

let ends_with ~suffix path =
  let rec drop n xs =
    if n <= 0 then xs else match xs with [] -> [] | _ :: xs -> drop (n - 1) xs
  in
  let len = List.length path in
  let suffix_len = List.length suffix in
  len >= suffix_len && drop (len - suffix_len) path = suffix

module Path = struct
  let parts path =
    F.Path.name path |> String.split_on_char '.'
    |> List.filter (fun s -> s <> "")
    |> List.map clean_name_part

  let ends_with path suffix = ends_with ~suffix (parts path)
end

module Longident = struct
  let parts lid = F.Longident.flatten lid
  let ends_with lid suffix = ends_with ~suffix (parts lid)
end

module Expr = struct
  (* [let open M in e], as the expression [e] it opens [M] for. *)
  let opened (expr : F.Expression.t) =
    match expr.desc with
    | Local ({ desc = Open _; _ }, inner) -> Some inner
    | _ -> None

  let rec callee_parts (expr : F.Expression.t) =
    match expr.desc with
    | Ident (path, _, _) -> Some (Path.parts path)
    | Apply (fn, _) -> callee_parts fn
    | Construct (lid, _, _) -> Some (Longident.parts lid.txt)
    | _ -> Option.bind (opened expr) callee_parts

  let callee_ends_with expr suffix =
    match callee_parts expr with
    | None -> false
    | Some parts -> ends_with ~suffix parts

  let rec calls (expr : F.Expression.t) suffix =
    match expr.desc with
    | Apply ({ desc = Ident (path, _, _); _ }, _) -> Path.ends_with path suffix
    | Apply (fn, _) -> (
        match opened fn with Some inner -> calls inner suffix | None -> false)
    | _ -> (
        match opened expr with
        | Some inner -> calls inner suffix
        | None -> false)

  let positional_args args =
    List.filter_map
      (function F.Nolabel, Some expr -> Some expr | _ -> None)
      args

  let rec application (expr : F.Expression.t) =
    match expr.desc with
    | Apply (fn, args) ->
        let head, previous_args = application fn in
        (head, previous_args @ positional_args args)
    | _ -> (expr, [])

  let string (expr : F.Expression.t) =
    match expr.desc with Constant (String (s, _, _)) -> Some s | _ -> None

  let rec body (expr : F.Expression.t) =
    match expr.desc with Function (_, Body inner) -> body inner | _ -> expr

  (* A format's final type parameter is the result of applying a formatting
     function to every argument the format names. Only Stdlib's [format4] and
     [format6] carry that meaning, so the path's head must be a compilation
     unit. *)
  let format_result (format : F.Expression.t) =
    match format.type_.desc with
    | Constr (path, parameters) when F.Ident.persistent (F.Path.head path) -> (
        match (Path.parts path, parameters) with
        | [ "Stdlib"; "format4" ], [ _; _; _; result ] -> Some result
        | ( ([ "Stdlib"; "format6" ] | [ "CamlinternalFormatBasics"; "format6" ]),
            [ _; _; _; _; _; result ] ) ->
            Some result
        | _ -> None)
    | _ -> None

  let applies_format ~format (expr : F.Expression.t) =
    match format_result format with
    | Some result -> F.Type.equal result expr.type_
    | None -> false
end

module Pattern = struct
  let var_name (pat : F.Pattern.t) =
    match pat.desc with Var (_, name) -> Some name.txt | _ -> None
end
