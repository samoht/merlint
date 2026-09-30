type kind = Non_codec | Pure_codec | Eio_codec

type finding =
  | Depends of { dep : string }
  | Libraries of { dune_file : string; lib : string }

type payload = { package : string; opam : string; findings : finding list }

let lwt_miou_mirage = [ "lwt"; "miou"; "mirage"; "mirage-clock"; "mirage-time" ]

let eio_family =
  [ "eio"; "eio_main"; "eio_posix"; "eio_linux"; "eio_windows"; "bytesrw.eio" ]

let unix_family = [ "unix"; "threads.posix"; "bytesrw.unix" ]

(* The ambient clocks: [Ptime_clock] and [Mtime_clock], with their [.os]
   sublibraries. *)
let clock_family = [ "ptime.clock"; "mtime.clock" ]

let banned_for = function
  | Non_codec -> lwt_miou_mirage
  | Eio_codec -> lwt_miou_mirage
  | Pure_codec -> lwt_miou_mirage @ eio_family @ unix_family @ clock_family

(* [name] is banned when it is a banned library or one of its sublibraries. *)
let lib_matches ~banned name =
  List.exists
    (fun b -> b = name || String.starts_with ~prefix:(b ^ ".") name)
    banned

let kind_of_tags tags =
  if not (Opam_tags.has_io_free tags) then Non_codec
  else if List.mem "eio" tags then Eio_codec
  else Pure_codec

module P = Project_index.Package
module L = Project_index.Library

let opam_path pkg =
  match P.opam_path pkg with
  | Some path -> Fpath.to_string (Loc.current_dir_relative path)
  | None -> P.name pkg ^ ".opam"

let dune_file lib =
  match L.dune_file lib with
  | Some path -> Fpath.to_string (Loc.current_dir_relative path)
  | None -> L.name lib ^ "/dune"

(* Libraries declared under a [test/] or [tests/] subdirectory are private test
   utilities. They live at the IO edge and may pull in eio/unix freely. *)
let is_test_library ~package lib =
  match (P.source_dir package, L.source_dir lib) with
  | Some pkg_dir, Some lib_dir ->
      Loc.relative_to ~root:pkg_dir lib_dir
      |> Fpath.to_string |> String.split_on_char '/'
      |> List.exists (function "test" | "tests" -> true | _ -> false)
  | _ -> false

let check_package pkg =
  let name = P.name pkg in
  let kind = kind_of_tags (P.tags pkg) in
  if kind = Non_codec then []
  else
    let banned = banned_for kind in
    let findings = ref [] in
    List.iter
      (fun dep ->
        if lib_matches ~banned dep then findings := Depends { dep } :: !findings)
      (P.depends pkg);
    List.iter
      (fun lib ->
        let dune_file = dune_file lib in
        List.iter
          (fun dep ->
            if lib_matches ~banned dep then
              findings := Libraries { dune_file; lib = dep } :: !findings)
          (L.deps lib))
      (Project_index.package_libraries pkg
      |> List.filter (fun lib -> not (is_test_library ~package:pkg lib)));
    match List.rev !findings with
    | [] -> []
    | findings ->
        let opam = opam_path pkg in
        let loc = Location.in_file opam in
        [ Issue.v ~loc { package = name; opam; findings } ]

let check (ctx : Context.project) =
  Context.index ctx |> Project_index.source_package_list
  |> List.concat_map check_package

let pp_finding ppf = function
  | Depends { dep } -> Fmt.pf ppf "depends: %s" dep
  | Libraries { dune_file; lib } -> Fmt.pf ppf "%s libraries: %s" dune_file lib

let pp ppf { package; opam; findings } =
  let subject =
    if Filename.basename opam = opam then Filename.concat package opam else opam
  in
  Fmt.pf ppf "%s: I/O-free policy violated by %a" subject
    Fmt.(list ~sep:(any "; ") pp_finding)
    findings

let rule =
  Rule.v ~code:"E930" ~title:"I/O-free policy"
    ~hint:
      "Any package tagged codec.* or protocol must follow the I/O-free \
       contract. The org standardises on Eio: no package may depend on lwt, \
       miou, or mirage runtimes. Pure I/O-free packages (codec.* / protocol \
       without an eio tag) must additionally not depend on eio*, unix, or \
       ambient clocks."
    ~category:Rule.Project_structure ~examples:[] ~pp (Project check)
