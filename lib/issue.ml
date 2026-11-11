(** Issue types and formatting *)

type 'a t = {
  location : Merlin.Location.t option;
  data : 'a;
  severity : int; (* Higher = more severe, 0 = default *)
  measure : int option;
  edits : Edit.t list;
}

let v ?loc ?(severity = 0) ?measure ?(edits = []) data =
  { location = loc; data; severity; measure; edits }

let payload t = t.data
let location t = t.location
let severity t = t.severity
let measure t = t.measure
let edits t = t.edits

let compare a b =
  (* Compare by severity first (descending), then by location *)
  match Int.compare b.severity a.severity with
  | 0 -> (
      match (a.location, b.location) with
      | Some la, Some lb -> Merlin.Location.compare la lb
      | None, Some _ -> -1
      | Some _, None -> 1
      | None, None -> 0)
  | c -> c

(* Pretty-printer - basic version without rule dependency *)
let pp pp_data ppf t =
  match t.location with
  | None -> Fmt.pf ppf "(global) %a" pp_data t.data
  | Some loc -> Fmt.pf ppf "%a: %a" Loc.pp loc pp_data t.data

let message pp_data t = Fmt.str "%a" pp_data t.data
