type position = { line : int; col : int }
type t = { file : string; start : position; end_ : position }

let v ~file ~start_line ~start_col ~end_line ~end_col =
  {
    file;
    start = { line = start_line; col = start_col };
    end_ = { line = end_line; col = end_col };
  }

let file loc = loc.file
let start_line loc = loc.start.line

let compare_position p1 p2 =
  let c = Int.compare p1.line p2.line in
  if c <> 0 then c else Int.compare p1.col p2.col

let compare l1 l2 =
  let c = String.compare l1.file l2.file in
  if c <> 0 then c
  else
    let c = compare_position l1.start l2.start in
    if c <> 0 then c else compare_position l1.end_ l2.end_

let equal a b = compare a b = 0

let contains outer inner =
  String.equal outer.file inner.file
  && compare_position outer.start inner.start <= 0
  && compare_position inner.end_ outer.end_ <= 0

let of_fact ~filename (loc : Fact.loc) =
  v ~file:filename ~start_line:loc.start.line ~start_col:loc.start.col
    ~end_line:loc.stop.line ~end_col:loc.stop.col

let relative_to ~root path =
  let root = Fpath.normalize root in
  let path = Fpath.normalize path in
  if Fpath.is_prefix root path || Fpath.equal root path then
    match Fpath.relativize ~root path with Some r -> r | None -> path
  else path

let current_dir_relative path = relative_to ~root:(Fpath.v (Sys.getcwd ())) path

let in_file path =
  v ~file:(Fpath.to_string path) ~start_line:1 ~start_col:0 ~end_line:1
    ~end_col:0

let pp ppf loc = Fmt.pf ppf "%s:%d:%d" loc.file loc.start.line loc.start.col
