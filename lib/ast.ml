(* Bare [Parse], [Parsetree], [Lexer], [Docstrings] and [Syntaxerr] here are
   compiler-libs': merlin's vendored lexer has docstring handling switched off,
   so every parse -- and every doc comment read from one -- comes from this
   module. *)

type t =
  | Implementation of Parsetree.structure
  | Interface of Parsetree.signature

let pp ppf = function
  | Implementation structure -> Pprintast.structure ppf structure
  | Interface signature -> Pprintast.signature ppf signature

let empty ~interface = if interface then Interface [] else Implementation []

let v ?service ~filename ~content () =
  let interface = File_kind.is_mli filename in
  let lexbuf = Lexing.from_string content in
  lexbuf.lex_curr_p <- { lexbuf.lex_curr_p with pos_fname = filename };
  (* The lexer and the docstring collector are process-global, so a parse runs
     under the mutex every entry into compiler-libs runs under and starts from a
     reset state. *)
  let section =
    match service with
    | Some service -> Merlin.Cl_lock.Service.run service
    | None -> Merlin.Cl_lock.with_lock
  in
  section (fun () ->
      Lexer.init ();
      Docstrings.init ();
      (* Source that does not parse declares nothing this run can say anything
         about, which is the answer a source declaring nothing gives too: a file
         caught mid-edit is not a reason to fail. *)
      try
        if interface then Interface (Parse.interface lexbuf)
        else Implementation (Parse.implementation lexbuf)
      with Syntaxerr.Error _ | Lexer.Error _ -> empty ~interface)
