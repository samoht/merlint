type payload = { script : string }

let code = "E958"

(* A file larger than this is a fixture or a trace, never a caller. *)
let max_caller_bytes = 2 * 1024 * 1024

(* Whether [rel] is a file that may call the script at [script]: one in the
   script's top-level directory, at the root, or under the hooks' and the
   workflows' directories; anywhere for a script at the root. *)
let in_scope ~script rel =
  let top s =
    match String.index_opt s '/' with
    | Some i -> Some (String.sub s 0 (i + 1))
    | None -> None
  in
  match top script with
  | None -> true
  | Some dir ->
      String.starts_with ~prefix:dir rel
      || (not (String.contains rel '/'))
      || String.starts_with ~prefix:".githooks/" rel
      || String.starts_with ~prefix:".github/" rel

let token_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '-' -> true
  | _ -> false

(* The tokens of [s] that [wanted] holds, a token being a run of name
   characters with its leading and trailing dots and dashes dropped, so
   [tools/x.sh.] names [x.sh] and [check-x.sh] does not. *)
let names ~wanted s f =
  let n = String.length s in
  let rec trim i j =
    if i < j && (s.[i] = '.' || s.[i] = '-') then trim (i + 1) j
    else if j > i && (s.[j - 1] = '.' || s.[j - 1] = '-') then trim i (j - 1)
    else (i, j)
  in
  let rec go i =
    if i < n then
      if token_char s.[i] then begin
        let j = ref i in
        while !j < n && token_char s.[!j] do
          incr j
        done;
        let a, b = trim i !j in
        (if b > a then
           let tok = String.sub s a (b - a) in
           if Hashtbl.mem wanted tok then f tok);
        go !j
      end
      else go (i + 1)
  in
  go 0

let is_binary s =
  let n = min (String.length s) 8000 in
  let rec go i = i < n && (s.[i] = '\000' || go (i + 1)) in
  go 0

let read_caller path =
  let p = Fpath.to_string path in
  match Unix.stat p with
  | { Unix.st_size; st_kind = S_REG; _ } when st_size <= max_caller_bytes -> (
      match Fs.read_file path with
      | s when not (is_binary s) -> Some s
      | _ -> None
      | exception Sys_error _ -> None)
  | _ -> None
  | exception Unix.Unix_error _ -> None

let check (ctx : Context.project) =
  let tracked = Context.tracked ctx in
  let rel p = Context.project_relative_path ctx p in
  let tracked_rel = Hashtbl.create 4096 in
  List.iter (fun p -> Hashtbl.replace tracked_rel (rel p) p) tracked;
  let scripts =
    Context.named ctx
    |> List.filter (fun p ->
        let f = Project_index.Path.fpath p in
        Script.is_script f
        && not (Script.kept ~tracked:(Hashtbl.mem tracked_rel) (rel p)))
  in
  match scripts with
  | [] -> []
  | _ when tracked = [] ->
      Context.cannot_evaluate ctx ~rule:code
        "which file names a script: the root holds no Git index to read the \
         tracked files from";
      []
  | _ ->
      List.iter (fun p -> Context.note_read ctx ~rule:code p) scripts;
      let wanted = Hashtbl.create 64 in
      List.iter
        (fun p ->
          Hashtbl.replace wanted
            (Fpath.basename (Project_index.Path.fpath p))
            ())
        scripts;
      let scripts_rel = List.map (fun p -> (p, rel p)) scripts in
      let namers = Hashtbl.create 64 in
      Hashtbl.iter
        (fun r p ->
          if List.exists (fun (_, s) -> in_scope ~script:s r) scripts_rel then
            match read_caller (Project_index.Path.fpath p) with
            | None -> ()
            | Some content ->
                names ~wanted content (fun tok -> Hashtbl.add namers tok r))
        tracked_rel;
      List.filter_map
        (fun (p, s) ->
          let base = Fpath.basename (Project_index.Path.fpath p) in
          let called =
            List.exists
              (fun r -> r <> s && in_scope ~script:s r)
              (Hashtbl.find_all namers base)
          in
          if called then None
          else
            let loc =
              Loc.in_file
                (Loc.current_dir_relative (Project_index.Path.fpath p))
            in
            Some (Issue.v ~loc { script = s }))
        scripts_rel

let pp ppf { script } =
  Fmt.pf ppf "%s is a script no other file names, so nothing runs it" script

let rule =
  Rule.v ~code ~title:"Script nothing calls"
    ~hint:
      "A tracked .py, .sh, .bash or .js file that no other file in its \
       top-level directory, at the root or under .githooks/ and .github/ names \
       is run by nothing: no dune rule, hook, page or sibling script. Delete \
       it, or name it from what runs it. A cram page's directory, an interop \
       oracle and a Python package (a pyproject.toml or requirements.txt at or \
       above it) are scripts by construction and are not judged."
    ~category:Rule.Project_structure ~examples:[] ~pp (Project check)
