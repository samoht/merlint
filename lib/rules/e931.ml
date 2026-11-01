module Issue_location = Location

type finding = {
  file : string;
  line : int;
  col : int;
  ident : string;
  suggestion : string;
}

type payload = { package : string; findings : finding list }

let banned_idents =
  [
    [ "Mtime_clock"; "now" ];
    [ "Mtime_clock"; "now_ns" ];
    [ "Mtime_clock"; "elapsed" ];
    [ "Mtime_clock"; "elapsed_ns" ];
    [ "Mtime_clock"; "now_d_ps" ];
    [ "Mtime_clock"; "period" ];
    [ "Ptime_clock"; "now" ];
    [ "Ptime_clock"; "now_d_ps" ];
    [ "Ptime_clock"; "current_tz_offset_s" ];
    [ "Ptime_clock"; "period" ];
    [ "Unix"; "gettimeofday" ];
    [ "Unix"; "time" ];
    [ "Sys"; "time" ];
  ]

let suggestion_for = function
  | [ "Mtime_clock"; _ ] ->
      "take [~now:Mtime.t] as a parameter and pass [Mtime_clock.now ()] from \
       the caller's adapter"
  | [ "Ptime_clock"; _ ] ->
      "take [~now:Ptime.t] as a parameter and pass [Ptime_clock.now ()] from \
       the caller's adapter"
  | [ "Unix"; "gettimeofday" ] | [ "Unix"; "time" ] | [ "Sys"; "time" ] ->
      "take [~now] as a parameter; the caller's adapter is the right place to \
       read the wall clock"
  | _ -> "thread the time value through your state-machine state instead"

let scan_file ctx ~filename =
  let view = Context.file_view ctx filename in
  let display_filename =
    Loc.current_dir_relative (Context.fpath_of_path filename) |> Fpath.to_string
  in
  let findings = ref [] in
  File_view.iter_applications view (fun call ->
      let callee = File_view.Call.callee call in
      let path =
        File_view.Name.prefix callee @ [ File_view.Name.base callee ]
      in
      List.iter
        (fun banned ->
          if List.length path >= List.length banned then
            let suffix =
              let rec drop n xs =
                if n <= 0 then xs
                else match xs with [] -> [] | _ :: xs -> drop (n - 1) xs
              in
              drop (List.length path - List.length banned) path
            in
            if suffix = banned then
              let loc = File_view.Call.loc call in
              findings :=
                {
                  file = display_filename;
                  line = loc.start.line;
                  col = loc.start.col;
                  ident = String.concat "." banned;
                  suggestion = suggestion_for banned;
                }
                :: !findings)
        banned_idents);
  List.rev !findings

(* Source [.ml] files for a library, exactly as dune sees them: the
   [(modules ...)] spec from the [dune] stanza, expanded against the
   library's source directory by [Project_index.Library.files]. *)
let library_ml_files ctx lib =
  Project_index.Library.files lib
  |> List.filter (Fpath.has_ext ".ml")
  |> List.map (Context.resolve ctx)

(* One unit per [.ml] of a library of an I/O-free package: the file and the
   package's opam file, where the finding is reported. *)
type lib_file = { package : string; opam : string; ml : Context.path }

let enumerate (ctx : Context.project) =
  let module P = Project_index.Package in
  Project_index.source_package_list (Context.index ctx)
  |> List.concat_map (fun pkg ->
      if not (Opam_tags.has_io_free (P.tags pkg)) then []
      else
        let opam =
          match P.opam_path pkg with
          | Some path -> Fpath.to_string (Loc.current_dir_relative path)
          | None -> P.name pkg ^ ".opam"
        in
        Project_index.package_libraries pkg
        |> List.filter (fun lib ->
            Project_index.Library.enabled lib
            && not (Project_index.Library.is_test_only lib))
        |> List.concat_map (library_ml_files ctx)
        |> List.map (fun ml -> { package = P.name pkg; opam; ml }))

let check ctx { package; opam; ml } =
  match scan_file ctx ~filename:ml with
  | [] -> []
  | findings ->
      [ Issue.v ~loc:(Issue_location.in_file opam) { package; findings } ]

let pp_finding ppf { file; line; col; ident; suggestion } =
  Fmt.pf ppf "%s:%d:%d ambient clock [%s] in lib code: %s" file line col ident
    suggestion

let pp ppf { package; findings } =
  Fmt.pf ppf "%s: ambient clock in I/O-free lib code: %a" package
    Fmt.(list ~sep:(any "; ") pp_finding)
    findings

let rule =
  Rule.v ~code:"E931" ~title:"Ambient clock in I/O-free library code"
    ~category:Rule.Project_structure
    ~hint:
      "I/O-free packages (tagged [codec.*] or [protocol]) must not read the \
       wall clock or monotonic clock from library code. Time is an input, not \
       a side effect: take [~now] as a parameter, let the caller's adapter or \
       CLI [bin/] call [Mtime_clock.now] / [Ptime_clock.now] / \
       [Unix.gettimeofday] / [Sys.time] and pass the value in. Library \
       attribution follows dune's [(public_name P.X)] via [Project_index] so a \
       sibling adapter package is scanned against its own tags, not its \
       I/O-free sister's. Private libraries referenced only by tests or \
       uninstalled development executables are exempt. Installed private \
       executables retain runtime scope."
    ~examples:[] ~pp
    (Project_files { enumerate; files = (fun u -> [ u.ml ]); check })
