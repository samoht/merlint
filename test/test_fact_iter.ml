(* Walks of a fact tree: every node, in source order, and no further below a
   node whose function does not call the default. *)

module F = Merlint.Fact
module Fact_iter = Merlint.Fact_iter

let ty = F.Type.v 0 (Other [])

(* A range starting at byte [n] of the line, so a node is named by where it
   starts. *)
let loc n =
  let pos c = { F.line = 1; col = c; offset = c } in
  { F.start = pos n; stop = pos (n + 1); ghost = false }

let expr n desc : F.Expression.t =
  { desc; loc = loc n; type_ = ty; attributes = []; constraints = [] }

let ident n name =
  let id = { F.Ident.name; stamp = 0; scope = Persistent } in
  expr n
    (Ident
       (Ident id, { txt = Name name; loc = loc n }, { type_ = ty; kind = Plain }))

let pat n desc : F.Pattern.t =
  { desc; loc = loc n; type_ = ty; attributes = []; constraints = [] }

let item n desc : F.Structure.item = { desc; loc = loc n }

let attribute n name : F.Attribute.t =
  { name = { txt = name; loc = loc n }; payload = Other; loc = loc n }

(* [let x = f (g y) [@a]] then [let open M in h], as the reader writes them:
   the expressions start at 8, 9, 12, 14, then 30, 39. *)
let tree =
  let binding : F.Value_binding.t =
    {
      pattern =
        pat 4
          (Var
             ( { name = "x"; stamp = 1; scope = Local },
               { txt = "x"; loc = loc 4 } ));
      expression =
        {
          (expr 8
             (Apply
                ( ident 9 "f",
                  [
                    ( Nolabel,
                      Some (expr 12 (Apply (ident 14 "g", [ (Nolabel, None) ])))
                    );
                  ] )))
          with
          attributes = [ attribute 20 "a" ];
        };
      attributes = [];
      loc = loc 0;
    }
  in
  let open_m =
    item 30
      (Open
         {
           expr =
             {
               desc =
                 Ident
                   ( Ident { name = "M"; stamp = 0; scope = Persistent },
                     { txt = Name "M"; loc = loc 35 } );
               loc = loc 35;
               type_ = Signature [];
               attributes = [];
             };
           override = false;
           loc = loc 30;
           attributes = [];
         })
  in
  F.Implementation
    [
      item 0 (Value (Nonrecursive, [ binding ]));
      item 28 (Eval (expr 30 (Local (open_m, ident 39 "h")), []));
    ]

let starts f =
  let seen = ref [] in
  f (fun (l : F.loc) -> seen := l.start.offset :: !seen);
  List.rev !seen

(* Every expression, outer before inner and left before right. A walk that
   skips an application's arguments, a local open's body or an attribute's
   node misses one of these. *)
let test_order () =
  let visited =
    starts (fun note ->
        let expr w (e : F.Expression.t) =
          note e.loc;
          Fact_iter.default.expr w e
        in
        Fact_iter.tree { Fact_iter.default with expr } tree)
  in
  Alcotest.(check (list int)) "expressions" [ 8; 9; 12; 14; 30; 39 ] visited

(* The other kinds reach their nodes too: the binding's pattern, the
   attribute on the argument, the opened module. *)
let test_kinds () =
  let visited =
    starts (fun note ->
        Fact_iter.tree
          {
            Fact_iter.default with
            pat =
              (fun w p ->
                note p.loc;
                Fact_iter.default.pat w p);
            attribute = (fun _ a -> note a.loc);
            module_expr =
              (fun w m ->
                note m.loc;
                Fact_iter.default.module_expr w m);
          }
          tree)
  in
  Alcotest.(check (list int)) "pattern, attribute, module" [ 4; 20; 35 ] visited

(* A function that does not call the default stops the walk below its node:
   the application at 8 hides 9, 12 and 14. *)
let test_prune () =
  let visited =
    starts (fun note ->
        let expr w (e : F.Expression.t) =
          note e.loc;
          match e.desc with Apply _ -> () | _ -> Fact_iter.default.expr w e
        in
        Fact_iter.tree { Fact_iter.default with expr } tree)
  in
  Alcotest.(check (list int)) "pruned" [ 8; 30; 39 ] visited

let core_type n name : F.Core_type.t =
  {
    desc =
      Constr
        ( Ident { name; stamp = 0; scope = Local },
          { txt = Name name; loc = loc n },
          [] );
    type_ = ty;
    loc = loc n;
    attributes = [];
  }

(* [let (x : c) = (e : a :> b)], then [module M : S with type t = d]: the types
   written at 6, 11, 13, then the declaration [t] at 40 and its manifest at
   45. A walk that skips what the source writes on an expression, a pattern or
   a module type misses a reference the source makes. *)
let written =
  let binding : F.Value_binding.t =
    {
      pattern =
        {
          (pat 4
             (Var
                ( { name = "x"; stamp = 1; scope = Local },
                  { txt = "x"; loc = loc 4 } )))
          with
          constraints = [ core_type 6 "c" ];
        };
      expression =
        {
          (ident 9 "e") with
          constraints = [ core_type 11 "a"; core_type 13 "b" ];
        };
      attributes = [];
      loc = loc 0;
    }
  in
  let s : F.Module_type_expr.t =
    {
      desc =
        Ident
          ( Ident { name = "S"; stamp = 0; scope = Local },
            { txt = Name "S"; loc = loc 34 } );
      type_ = Signature [];
      loc = loc 34;
      attributes = [];
    }
  in
  let t : F.Type_declaration.t =
    {
      id = { name = "t"; stamp = 2; scope = Local };
      name = { txt = "t"; loc = loc 40 };
      params = [];
      decl =
        { params = []; kind = Abstract; manifest = Some ty; private_ = false };
      kind = Abstract;
      private_ = false;
      manifest = Some (core_type 45 "d");
      loc = loc 40;
      attributes = [];
    }
  in
  let m : F.Module_binding.t =
    {
      id = None;
      name = { txt = Some "M"; loc = loc 27 };
      expr =
        {
          desc =
            Constraint
              ( {
                  desc = Structure [];
                  loc = loc 30;
                  type_ = Signature [];
                  attributes = [];
                },
                Some { s with desc = With (s, [ Type t ]) } );
          loc = loc 27;
          type_ = Signature [];
          attributes = [];
        };
      attributes = [];
      loc = loc 27;
    }
  in
  F.Implementation
    [ item 0 (Value (Nonrecursive, [ binding ])); item 20 (Module m) ]

let test_written_types () =
  let visited =
    starts (fun note ->
        Fact_iter.tree
          {
            Fact_iter.default with
            typ =
              (fun w t ->
                note t.loc;
                Fact_iter.default.typ w t);
            type_declaration =
              (fun w d ->
                note d.loc;
                Fact_iter.default.type_declaration w d);
          }
          written)
  in
  Alcotest.(check (list int)) "written types" [ 6; 11; 13; 40; 45 ] visited

(* The declarations a walk names a binding by reach their own functions: the
   module binding at 20 (located at 27) holds the declaration of [t]. *)
let test_declarations () =
  let visited =
    starts (fun note ->
        Fact_iter.tree
          {
            Fact_iter.default with
            module_binding =
              (fun w mb ->
                note mb.loc;
                Fact_iter.default.module_binding w mb);
            type_declaration = (fun _ d -> note d.loc);
          }
          written)
  in
  Alcotest.(check (list int)) "declarations" [ 27; 40 ] visited

let suite =
  ( "fact_iter",
    [
      Alcotest.test_case "order" `Quick test_order;
      Alcotest.test_case "kinds" `Quick test_kinds;
      Alcotest.test_case "prune" `Quick test_prune;
      Alcotest.test_case "written types" `Quick test_written_types;
      Alcotest.test_case "declarations" `Quick test_declarations;
    ] )
