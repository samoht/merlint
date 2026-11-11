(* The parser alone; the renderer is its own module, Good_render. *)

type entry = { key : string; value : string }

let parse_line line =
  match String.index_opt line '=' with
  | None -> None
  | Some i ->
      let key = String.trim (String.sub line 0 i) in
      let value =
        String.trim (String.sub line (i + 1) (String.length line - i - 1))
      in
      Some { key; value }

let parse text =
  String.split_on_char '\n' text |> List.filter_map parse_line

let find entries key =
  List.find_map (fun e -> if e.key = key then Some e.value else None) entries
