(* One line per file dune does not compile in this build context. They were
   read, so they are no gap in this run's verdict, but a typedtree rule never
   saw them, so they are named. *)
let print ~report_path = function
  | [] -> ()
  | files ->
      List.iter
        (fun file ->
          Fmt.pr "%s: not built in this context: type rules not run@."
            (report_path file))
        files;
      Fmt.pr "@."
