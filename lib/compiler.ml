module Magic = Misc.Magic_number

type t = { version : string; cmt_magic : string }

let v ~version ~cmt_magic = { version; cmt_magic }

let of_config config =
  let value name =
    let prefix = name ^ ": " in
    String.split_on_char '\n' config
    |> List.find_map (fun line ->
        if String.starts_with ~prefix line then
          let n = String.length prefix in
          Some (String.trim (String.sub line n (String.length line - n)))
        else None)
    |> Option.to_result ~none:(Fmt.str "ocamlc -config printed no %s" name)
  in
  Result.bind (value "version") @@ fun version ->
  Result.map
    (fun cmt_magic -> { version; cmt_magic })
    (value "cmt_magic_number")

let version t = t.version
let cmt_magic t = t.cmt_magic
let pp ppf t = Fmt.pf ppf "OCaml %s (%s)" t.version t.cmt_magic

let equal a b =
  String.equal a.version b.version && String.equal a.cmt_magic b.cmt_magic

(* The typer that reads the trees is merlin-lib's, so the format is its own;
   merlin-lib installs only with the compiler whose format it reads. *)
let merlint =
  {
    version = Sys.ocaml_version;
    cmt_magic = Ocaml_utils.Config.cmt_magic_number;
  }

let header_length = Magic.magic_length

let is_typed_tree raw =
  match Magic.parse raw with
  | Ok { kind = Cmt; _ } -> true
  | Ok _ | Error _ -> false

(* An artefact's values are framed as [output_value] frames them: a header
   that starts with a magic and gives the data's length. The small format's
   header is 20 bytes with the length on 4, the big one's 32 with the length on
   8, and the compressed one's as long as the low six bits of its fifth byte
   say, the length first in it as a big-endian base-128 number. *)
let int_be s ~at ~len =
  let rec go acc i =
    if i = len then acc else go ((acc lsl 8) lor Char.code s.[at + i]) (i + 1)
  in
  go 0 0

let base128 s ~at =
  let rec go acc i =
    if i >= String.length s then None
    else
      let c = Char.code s.[i] in
      let acc = (acc lsl 7) lor (c land 0x7f) in
      if c land 0x80 = 0 then Some acc else go acc (i + 1)
  in
  go 0 at

let framed_length read off =
  match read off 4 with
  | Some "\x84\x95\xa6\xbe" ->
      Option.map (fun h -> 20 + int_be h ~at:4 ~len:4) (read off 20)
  | Some "\x84\x95\xa6\xbf" ->
      Option.map (fun h -> 32 + int_be h ~at:8 ~len:8) (read off 32)
  | Some "\x84\x95\xa6\xbd" ->
      Option.bind
        (read (off + 4) 1)
        (fun b ->
          let header = Char.code b.[0] land 0x3f in
          Option.bind (read off header) (fun h ->
              Option.map (fun n -> header + n) (base128 h ~at:5)))
  | Some _ | None -> None

let is_digits s = String.for_all (function '0' .. '9' -> true | _ -> false) s

(* A magic is a kind's prefix and three digits that number its format. *)
let magic_of ~prefix = function
  | Some m
    when String.length m = header_length
         && String.starts_with ~prefix m
         && is_digits (String.sub m 9 3) ->
      Some m
  | Some _ | None -> None

(* A typed tree starts with [Caml1999T]; a [.cmt] or [.cmti] that carries its
   unit's interface first starts with [Caml1999I] and the interface's values,
   which are skipped by their framed lengths. *)
let typed_tree_magic read =
  let rec after_interface off =
    match magic_of ~prefix:"Caml1999T" (read off header_length) with
    | Some _ as tree -> tree
    | None -> (
        match framed_length read off with
        | Some n when n > 0 -> after_interface (off + n)
        | Some _ | None -> None)
  in
  match magic_of ~prefix:"Caml1999T" (read 0 header_length) with
  | Some _ as tree -> tree
  | None -> (
      match magic_of ~prefix:"Caml1999I" (read 0 header_length) with
      | Some _ -> after_interface header_length
      | None -> None)

let foreign t header =
  if String.length header < header_length then None
  else
    let magic = String.sub header 0 header_length in
    if is_typed_tree magic && not (String.equal magic t.cmt_magic) then
      Some magic
    else None

let pp_tree ~magic ppf = function
  | Ok version ->
      Fmt.pf ppf "OCaml %s (%s), the compiler dune builds this tree with"
        version magic
  | Error reason ->
      Fmt.pf ppf
        "a compiler whose typed trees are %s, which dune did not name: %s" magic
        reason

let mismatch t ~artefact ~magic ~tree =
  Fmt.str
    "%a was written by %a, and this merlint reads the typed trees of %a only: \
     lint this tree with the merlint its own compiler builds"
    Fpath.pp artefact (pp_tree ~magic) tree pp t
