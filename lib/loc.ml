let of_typed ~filename (loc : Ocaml_parsing.Location.t) =
  Merlin.Location.v ~file:filename ~start_line:loc.loc_start.pos_lnum
    ~start_col:(loc.loc_start.pos_cnum - loc.loc_start.pos_bol)
    ~end_line:loc.loc_end.pos_lnum
    ~end_col:(loc.loc_end.pos_cnum - loc.loc_end.pos_bol)

let of_fact ~filename (loc : Fact.loc) =
  Merlin.Location.v ~file:filename ~start_line:loc.start.line
    ~start_col:loc.start.col ~end_line:loc.stop.line ~end_col:loc.stop.col

let relative_to ~root path =
  let root = Fpath.normalize root in
  let path = Fpath.normalize path in
  if Fpath.is_prefix root path || Fpath.equal root path then
    match Fpath.relativize ~root path with Some r -> r | None -> path
  else path

let current_dir_relative path = relative_to ~root:(Fpath.v (Sys.getcwd ())) path

let in_file path =
  Merlin.Location.v ~file:(Fpath.to_string path) ~start_line:1 ~start_col:0
    ~end_line:1 ~end_col:0

let pp ppf (loc : Merlin.Location.t) =
  Fmt.pf ppf "%s:%d:%d" loc.file loc.start.line loc.start.col
