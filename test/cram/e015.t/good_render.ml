(* The renderer, split from the parser in Good. *)

let render_entry buf { Good.key; value } =
  Buffer.add_string buf key;
  Buffer.add_string buf " = ";
  Buffer.add_string buf value;
  Buffer.add_char buf '\n'

let render entries =
  let buf = Buffer.create 64 in
  List.iter (render_entry buf) entries;
  Buffer.contents buf
