type t = { file : Fpath.t; start : int; stop : int; text : string }

let v ~file ~start ~stop text =
  if start < 0 || stop < start then
    Fmt.invalid_arg "Edit.v: invalid range [%d, %d)" start stop;
  { file; start; stop; text }

let file e = e.file
let start e = e.start
let stop e = e.stop
let text e = e.text

let compare_range a b =
  match Int.compare a.start b.start with
  | 0 -> (
      match Int.compare a.stop b.stop with
      | 0 -> String.compare a.text b.text
      | c -> c)
  | c -> c

let compare a b =
  match Fpath.compare a.file b.file with 0 -> compare_range a b | c -> c

let equal a b = compare a b = 0

let ranges_overlap a b =
  a.start = b.start || (a.start < b.stop && b.start < a.stop)

let overlaps a b = Fpath.equal a.file b.file && ranges_overlap a b

let select findings =
  let step (accepted, applied, refused) ((finding, edits) as entry) =
    let clash e = List.exists (overlaps e) accepted in
    if edits = [] || List.exists clash edits then
      (accepted, applied, finding :: refused)
    else (edits @ accepted, entry :: applied, refused)
  in
  let _, applied, refused = List.fold_left step ([], [], []) findings in
  (List.rev applied, List.rev refused)

let by_file edits =
  let files = List.sort_uniq Fpath.compare (List.map file edits) in
  List.map
    (fun f -> (f, List.filter (fun e -> Fpath.equal e.file f) edits))
    files

let pp ppf e = Fmt.pf ppf "%a:%d-%d: %S" Fpath.pp e.file e.start e.stop e.text

let apply edits content =
  let len = String.length content in
  let buf = Buffer.create len in
  (* [prev] is the edit copied last; every offset refers to [content]. *)
  let rec go pos prev = function
    | [] ->
        Buffer.add_substring buf content pos (len - pos);
        Ok (Buffer.contents buf)
    | e :: rest -> (
        match prev with
        | Some p when ranges_overlap p e -> Fmt.error "%a overlaps %a" pp e pp p
        | _ when e.stop > len ->
            Fmt.error "%a ends past the content's %d bytes" pp e len
        | _ ->
            Buffer.add_substring buf content pos (e.start - pos);
            Buffer.add_string buf e.text;
            go e.stop (Some e) rest)
  in
  go 0 None (List.sort compare_range edits)
