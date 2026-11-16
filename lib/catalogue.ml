let is_blank c = c = ' ' || c = '\t'
let is_digit c = c >= '0' && c <= '9'

(* The index past the characters satisfying [p] from [i] on. *)
let rec skip p text i =
  if i < String.length text && p text.[i] then skip p text (i + 1) else i

(* Whether a line directive starts at [i], the first character of a line. *)
let directive_at text i =
  let n = String.length text in
  i < n
  && text.[i] = '#'
  &&
  let number = skip is_blank text (i + 1) in
  let after = skip is_digit text number in
  after > number
  &&
  let name = skip is_blank text after in
  name < n && text.[name] = '"'

let embeds text =
  let rec from i =
    directive_at text i
    ||
    match String.index_from_opt text i '\n' with
    | Some eol -> from (eol + 1)
    | None -> false
  in
  from 0

let owners ~read files =
  List.filter
    (fun file -> match read file with Some text -> embeds text | None -> true)
    files
