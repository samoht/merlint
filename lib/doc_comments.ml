type comment = { text : string; loc : Merlin.Location.t; offset : int }
type t = { by_range : (int * int, comment) Hashtbl.t }

let position (p : Fact.position) =
  { Merlin.Location.line = p.line; col = p.col }

let comment ~filename (d : Fact.Doc.t) =
  {
    text = d.text;
    loc =
      {
        Merlin.Location.file = filename;
        start = position d.loc.start;
        end_ = position d.loc.stop;
      };
    offset = d.offset;
  }

let v ~filename docs =
  let t = { by_range = Hashtbl.create 64 } in
  List.iter
    (fun (d : Fact.Doc.t) ->
      Hashtbl.replace t.by_range d.declaration (comment ~filename d))
    docs;
  t

let find t ~start ~stop = Hashtbl.find_opt t.by_range (start, stop)
