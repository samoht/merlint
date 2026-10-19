let is_script p =
  match Fpath.get_ext p with
  | ".py" | ".sh" | ".bash" | ".js" -> true
  | _ -> false

let is_python p = String.equal (Fpath.get_ext p) ".py"

(* The directories holding [rel], the root as [""]. *)
let parents rel =
  let dirs =
    match List.rev (String.split_on_char '/' rel) with
    | [] -> []
    | _ :: dirs -> List.rev dirs
  in
  let rec prefixes acc above = function
    | [] -> acc
    | seg :: rest ->
        let dir = above @ [ seg ] in
        prefixes (String.concat "/" dir :: acc) dir rest
  in
  "" :: prefixes [] [] dirs

let in_python_package ~tracked rel =
  List.exists
    (fun dir ->
      let at name = if dir = "" then name else dir ^ "/" ^ name in
      tracked (at "pyproject.toml") || tracked (at "requirements.txt"))
    (parents rel)

let kept ~tracked rel =
  let dirs =
    match List.rev (String.split_on_char '/' rel) with
    | [] -> []
    | _ :: dirs -> dirs
  in
  List.exists (fun s -> String.ends_with ~suffix:".t" s) dirs
  || List.mem "interop" dirs
  || in_python_package ~tracked rel

let judged ~enabled p =
  enabled "E960"
  || ((enabled "E958" || enabled "E959") && is_script p)
  || enabled "E924"
     && Option.is_some (Doc_refs.kind_of_file (Fpath.to_string p))
