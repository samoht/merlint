(* The encoding Fact_codec.encode documents; standard library alone, so the
   reader compiles it as merlint does. *)

open Fact

(* The writer. A type is written as its node's id; the node goes to the queue
   the first time, and the table at the end writes each queued node once. *)
module Out = struct
  type t = {
    mutable buf : Buffer.t;
    seen : (int, unit) Hashtbl.t;
    pending : Type.t Queue.t;
  }

  let rec nat o n =
    if n land lnot 0x7f = 0 then Buffer.add_char o.buf (Char.chr n)
    else (
      Buffer.add_char o.buf (Char.chr (n land 0x7f lor 0x80));
      nat o (n lsr 7))

  let int o n = nat o ((n lsl 1) lxor (n asr (Sys.int_size - 1)))
  let bool o b = nat o (if b then 1 else 0)
  let char o c = Buffer.add_char o.buf c

  let string o s =
    nat o (String.length s);
    Buffer.add_string o.buf s

  let list f o l =
    nat o (List.length l);
    List.iter (f o) l

  let option f o = function
    | None -> nat o 0
    | Some x ->
        nat o 1;
        f o x

  let pair f g o (a, b) =
    f o a;
    g o b

  let position o (p : position) =
    int o p.line;
    int o p.col;
    int o p.offset

  let loc o (l : loc) =
    position o l.start;
    position o l.stop;
    bool o l.ghost

  let located f o (x : _ located) =
    f o x.txt;
    loc o x.loc

  let ident o (id : Ident.t) =
    string o id.name;
    int o id.stamp;
    nat o (match id.scope with Local -> 0 | Persistent -> 1 | Predef -> 2)

  let rec path o : Path.t -> unit = function
    | Ident id ->
        nat o 0;
        ident o id
    | Dot (p, s) ->
        nat o 1;
        path o p;
        string o s
    | Apply (f, x) ->
        nat o 2;
        path o f;
        path o x
    | Derived (p, s) ->
        nat o 3;
        path o p;
        option string o s

  let rec longident o : Longident.t -> unit = function
    | Name s ->
        nat o 0;
        string o s
    | Dot (l, s) ->
        nat o 1;
        longident o l;
        string o s
    | Apply (f, x) ->
        nat o 2;
        longident o f;
        longident o x

  let written o l = located longident o l

  let arg_label o = function
    | Nolabel -> nat o 0
    | Labelled s ->
        nat o 1;
        string o s
    | Optional s ->
        nat o 2;
        string o s

  let type_ o (t : Type.t) =
    nat o t.id;
    if not (Hashtbl.mem o.seen t.id) then (
      Hashtbl.add o.seen t.id ();
      Queue.add t o.pending)

  let tag o : Type.tag -> unit = function
    | Present t ->
        nat o 0;
        option type_ o t
    | Either (constant, ts) ->
        nat o 1;
        bool o constant;
        list type_ o ts
    | Absent -> nat o 2

  let type_desc o : Type.desc -> unit = function
    | Var name ->
        nat o 0;
        option string o name
    | Univar name ->
        nat o 1;
        option string o name
    | Arrow (l, a, b) ->
        nat o 2;
        arg_label o l;
        type_ o a;
        type_ o b
    | Tuple ts ->
        nat o 3;
        list (pair (option string) type_) o ts
    | Constr (p, args) ->
        nat o 4;
        path o p;
        list type_ o args
    | Object fields ->
        nat o 5;
        type_ o fields
    | Field (name, t, rest) ->
        nat o 6;
        string o name;
        type_ o t;
        type_ o rest
    | Nil -> nat o 7
    | Variant row ->
        nat o 8;
        list (pair string tag) o row.tags;
        type_ o row.more;
        bool o row.closed;
        option (pair path (list type_)) o row.name
    | Poly (t, vars) ->
        nat o 9;
        type_ o t;
        list type_ o vars
    | Package (p, constraints) ->
        nat o 10;
        path o p;
        list (pair (list string) type_) o constraints
    | Other ts ->
        nat o 11;
        list type_ o ts

  let value o (v : Value.t) =
    type_ o v.type_;
    match v.kind with
    | Plain -> nat o 0
    | Primitive { name; arity } ->
        nat o 1;
        string o name;
        int o arity
    | Other -> nat o 2

  let field o (f : Field.t) =
    string o f.name;
    bool o f.mutable_;
    type_ o f.type_

  let constructor o (c : Constructor.t) =
    string o c.name;
    (match c.args with
    | Tuple ts ->
        nat o 0;
        list type_ o ts
    | Record fs ->
        nat o 1;
        list field o fs);
    option type_ o c.result

  let type_decl o (d : Type_decl.t) =
    list type_ o d.params;
    (match d.kind with
    | Abstract -> nat o 0
    | Record fs ->
        nat o 1;
        list field o fs
    | Variant cs ->
        nat o 2;
        list constructor o cs
    | Open -> nat o 3);
    option type_ o d.manifest;
    bool o d.private_

  let rec module_type o : Module_type.t -> unit = function
    | Ident p ->
        nat o 0;
        path o p
    | Signature s ->
        nat o 1;
        signature o s
    | Functor (param, result) ->
        nat o 2;
        option module_type o param;
        module_type o result
    | Alias p ->
        nat o 3;
        path o p

  and signature o s = list signature_item o s

  and signature_item o : Module_type.item -> unit = function
    | Value (id, v) ->
        nat o 0;
        ident o id;
        value o v
    | Type (id, d) ->
        nat o 1;
        ident o id;
        type_decl o d
    | Module (id, mty) ->
        nat o 2;
        ident o id;
        module_type o mty
    | Module_type (id, mty) ->
        nat o 3;
        ident o id;
        option module_type o mty
    | Other -> nat o 4

  let attribute o (a : Attribute.t) =
    located string o a.name;
    (match a.payload with
    | String (s, l) ->
        nat o 0;
        string o s;
        loc o l
    | Idents names ->
        nat o 1;
        list (list string) o names
    | Other -> nat o 2);
    loc o a.loc

  let attributes o l = list attribute o l

  let constant o : Constant.t -> unit = function
    | Int s ->
        nat o 0;
        string o s
    | Char c ->
        nat o 1;
        char o c
    | String (s, l, delim) ->
        nat o 2;
        string o s;
        loc o l;
        option string o delim
    | Float s ->
        nat o 3;
        string o s

  let rec_flag o = function Nonrecursive -> nat o 0 | Recursive -> nat o 1

  let partial o : partial -> unit = function
    | Partial -> nat o 0
    | Total -> nat o 1

  let rec core_type o (t : Core_type.t) =
    (match t.desc with
    | Constr (p, l, args) ->
        nat o 0;
        path o p;
        written o l;
        list core_type o args
    | Arrow (label, a, b) ->
        nat o 1;
        arg_label o label;
        core_type o a;
        core_type o b
    | Other ts ->
        nat o 2;
        list core_type o ts);
    type_ o t.type_;
    loc o t.loc;
    attributes o t.attributes

  let rec pattern o (p : Pattern.t) =
    pattern_desc o p.desc;
    loc o p.loc;
    type_ o p.type_;
    attributes o p.attributes;
    list core_type o p.constraints

  and pattern_desc o : Pattern.desc -> unit = function
    | Any -> nat o 0
    | Var (id, name) ->
        nat o 1;
        ident o id;
        located string o name
    | Alias (p, id, name) ->
        nat o 2;
        pattern o p;
        ident o id;
        located string o name
    | Constant c ->
        nat o 3;
        constant o c
    | Tuple ps ->
        nat o 4;
        list (pair (option string) pattern) o ps
    | Construct (l, name, ps) ->
        nat o 5;
        written o l;
        string o name;
        list pattern o ps
    | Variant (tag, p) ->
        nat o 6;
        string o tag;
        option pattern o p
    | Record (fields, closed) ->
        nat o 7;
        list
          (fun o (l, name, p) ->
            written o l;
            string o name;
            pattern o p)
          o fields;
        bool o closed
    | Array ps ->
        nat o 8;
        list pattern o ps
    | Lazy p ->
        nat o 9;
        pattern o p
    | Or (a, b) ->
        nat o 10;
        pattern o a;
        pattern o b
    | Value p ->
        nat o 11;
        pattern o p
    | Exception p ->
        nat o 12;
        pattern o p
    | Other ps ->
        nat o 13;
        list pattern o ps

  let label_declaration o (l : Label_declaration.t) =
    ident o l.id;
    located string o l.name;
    bool o l.mutable_;
    core_type o l.type_;
    loc o l.loc;
    attributes o l.attributes

  let constructor_args o : Constructor_declaration.args -> unit = function
    | Tuple ts ->
        nat o 0;
        list core_type o ts
    | Record ls ->
        nat o 1;
        list label_declaration o ls

  let constructor_declaration o (c : Constructor_declaration.t) =
    ident o c.id;
    located string o c.name;
    constructor_args o c.args;
    option core_type o c.result;
    loc o c.loc;
    attributes o c.attributes

  let type_declaration o (d : Type_declaration.t) =
    ident o d.id;
    located string o d.name;
    list core_type o d.params;
    type_decl o d.decl;
    (match d.kind with
    | Abstract -> nat o 0
    | Variant cs ->
        nat o 1;
        list constructor_declaration o cs
    | Record ls ->
        nat o 2;
        list label_declaration o ls
    | Open -> nat o 3);
    bool o d.private_;
    option core_type o d.manifest;
    loc o d.loc;
    attributes o d.attributes

  let extension_constructor o (e : Extension_constructor.t) =
    ident o e.id;
    located string o e.name;
    (match e.kind with
    | Decl (args, result) ->
        nat o 0;
        constructor_args o args;
        option core_type o result
    | Rebind (p, l) ->
        nat o 1;
        path o p;
        written o l);
    loc o e.loc;
    attributes o e.attributes

  let type_extension o (e : Type_extension.t) =
    path o e.path;
    written o e.written;
    list extension_constructor o e.constructors;
    loc o e.loc;
    attributes o e.attributes

  let type_exception o (e : Type_exception.t) =
    extension_constructor o e.constructor;
    loc o e.loc;
    attributes o e.attributes

  let value_declaration o (v : Value_declaration.t) =
    ident o v.id;
    located string o v.name;
    core_type o v.type_;
    list string o v.prim;
    loc o v.loc;
    attributes o v.attributes

  let open_description o (d : Open_description.t) =
    path o d.path;
    written o d.written;
    bool o d.override;
    loc o d.loc;
    attributes o d.attributes

  let class_field o (f : Class_field.t) =
    (match f.desc with
    | Variable (name, t) ->
        nat o 0;
        string o name;
        core_type o t
    | Method (name, t) ->
        nat o 1;
        string o name;
        core_type o t
    | Other -> nat o 2);
    loc o f.loc;
    attributes o f.attributes

  let rec expression o (e : Expression.t) =
    expression_desc o e.desc;
    loc o e.loc;
    type_ o e.type_;
    attributes o e.attributes;
    list core_type o e.constraints

  and expression_desc o : Expression.desc -> unit = function
    | Ident (p, l, v) ->
        nat o 0;
        path o p;
        written o l;
        value o v
    | Constant c ->
        nat o 1;
        constant o c
    | Let (r, vbs, body) ->
        nat o 2;
        rec_flag o r;
        list value_binding o vbs;
        expression o body
    | Function (params, body) ->
        nat o 3;
        list function_param o params;
        function_body o body
    | Apply (f, args) ->
        nat o 4;
        expression o f;
        list (pair arg_label (option expression)) o args
    | Match (e, cases, effects, p) ->
        nat o 5;
        expression o e;
        list case o cases;
        list case o effects;
        partial o p
    | Try (e, cases, effects) ->
        nat o 6;
        expression o e;
        list case o cases;
        list case o effects
    | Tuple es ->
        nat o 7;
        list (pair (option string) expression) o es
    | Construct (l, name, es) ->
        nat o 8;
        written o l;
        string o name;
        list expression o es
    | Variant (tag, e) ->
        nat o 9;
        string o tag;
        option expression o e
    | Record { fields; extended } ->
        nat o 10;
        list (pair string record_field) o fields;
        option expression o extended
    | Field (e, l, name) ->
        nat o 11;
        expression o e;
        written o l;
        string o name
    | Setfield (e, l, name, v) ->
        nat o 12;
        expression o e;
        written o l;
        string o name;
        expression o v
    | Array es ->
        nat o 13;
        list expression o es
    | If (c, a, b) ->
        nat o 14;
        expression o c;
        expression o a;
        option expression o b
    | Sequence (a, b) ->
        nat o 15;
        expression o a;
        expression o b
    | While (c, body) ->
        nat o 16;
        expression o c;
        expression o body
    | For { index; low; high; body } ->
        nat o 17;
        ident o index;
        expression o low;
        expression o high;
        expression o body
    | Send (e, name) ->
        nat o 18;
        expression o e;
        string o name
    | New p ->
        nat o 19;
        path o p
    | Instvar p ->
        nat o 20;
        path o p
    | Setinstvar (p, e) ->
        nat o 21;
        path o p;
        expression o e
    | Override fields ->
        nat o 22;
        list (pair (located string) expression) o fields
    | Local (item, body) ->
        nat o 23;
        structure_item o item;
        expression o body
    | Assert e ->
        nat o 24;
        expression o e
    | Lazy e ->
        nat o 25;
        expression o e
    | Object es ->
        nat o 26;
        list expression o es
    | Pack m ->
        nat o 27;
        module_expr o m
    | Letop { let_; ands; body } ->
        nat o 28;
        binding_op o let_;
        list binding_op o ands;
        case o body
    | Unreachable -> nat o 29
    | Extension_constructor (l, p) ->
        nat o 30;
        written o l;
        path o p
    | Atomic_loc (e, l, name) ->
        nat o 31;
        expression o e;
        written o l;
        string o name

  and record_field o : Expression.record_field -> unit = function
    | Kept -> nat o 0
    | Overridden (l, e) ->
        nat o 1;
        written o l;
        expression o e

  and function_body o : Expression.body -> unit = function
    | Body e ->
        nat o 0;
        expression o e
    | Cases { cases; partial = p; loc = l; attributes = attrs } ->
        nat o 1;
        list case o cases;
        partial o p;
        loc o l;
        attributes o attrs

  and case o (c : Expression.case) =
    pattern o c.lhs;
    option expression o c.guard;
    expression o c.rhs

  and binding_op o (b : Binding_op.t) =
    path o b.op;
    located string o b.name;
    expression o b.expression;
    loc o b.loc

  and function_param o (p : Function_param.t) =
    arg_label o p.label;
    ident o p.param;
    (match p.kind with
    | Pattern pat ->
        nat o 0;
        pattern o pat
    | Default (pat, e) ->
        nat o 1;
        pattern o pat;
        expression o e);
    loc o p.loc

  and value_binding o (vb : Value_binding.t) =
    pattern o vb.pattern;
    expression o vb.expression;
    attributes o vb.attributes;
    loc o vb.loc

  and module_expr o (m : Module_expr.t) =
    (match m.desc with
    | Ident (p, l) ->
        nat o 0;
        path o p;
        written o l
    | Structure items ->
        nat o 1;
        list structure_item o items
    | Functor (param, body) ->
        nat o 2;
        functor_parameter o param;
        module_expr o body
    | Apply (f, x) ->
        nat o 3;
        module_expr o f;
        module_expr o x
    | Apply_unit f ->
        nat o 4;
        module_expr o f
    | Constraint (m, mty) ->
        nat o 5;
        module_expr o m;
        option module_type_expr o mty
    | Unpack e ->
        nat o 6;
        expression o e);
    loc o m.loc;
    module_type o m.type_;
    attributes o m.attributes

  and functor_parameter o : Functor_parameter.t -> unit = function
    | Unit -> nat o 0
    | Named (id, name, mty) ->
        nat o 1;
        option ident o id;
        located (option string) o name;
        module_type_expr o mty

  and module_type_expr o (m : Module_type_expr.t) =
    (match m.desc with
    | Ident (p, l) ->
        nat o 0;
        path o p;
        written o l
    | Signature items ->
        nat o 1;
        list signature_tree_item o items
    | Functor (param, result) ->
        nat o 2;
        functor_parameter o param;
        module_type_expr o result
    | With (mty, constraints) ->
        nat o 3;
        module_type_expr o mty;
        list constraint_ o constraints
    | Typeof m ->
        nat o 4;
        module_expr o m
    | Alias (p, l) ->
        nat o 5;
        path o p;
        written o l);
    module_type o m.type_;
    loc o m.loc;
    attributes o m.attributes

  and constraint_ o : Module_type_expr.constraint_ -> unit = function
    | Type d ->
        nat o 0;
        type_declaration o d
    | Type_subst d ->
        nat o 1;
        type_declaration o d
    | Module (p, l) ->
        nat o 2;
        path o p;
        written o l
    | Module_subst (p, l) ->
        nat o 3;
        path o p;
        written o l
    | Module_type m ->
        nat o 4;
        module_type_expr o m
    | Module_type_subst m ->
        nat o 5;
        module_type_expr o m

  and module_binding o (m : Module_binding.t) =
    option ident o m.id;
    located (option string) o m.name;
    module_expr o m.expr;
    attributes o m.attributes;
    loc o m.loc

  and module_declaration o (m : Module_declaration.t) =
    option ident o m.id;
    located (option string) o m.name;
    module_type_expr o m.type_;
    attributes o m.attributes;
    loc o m.loc

  and module_type_declaration o (m : Module_type_declaration.t) =
    ident o m.id;
    located string o m.name;
    option module_type_expr o m.type_;
    attributes o m.attributes;
    loc o m.loc

  and class_declaration o (c : Class_declaration.t) =
    located string o c.name;
    list class_field o c.fields;
    list expression o c.expressions;
    loc o c.loc;
    attributes o c.attributes

  and structure_item o (item : Structure.item) =
    (match item.desc with
    | Eval (e, attrs) ->
        nat o 0;
        expression o e;
        attributes o attrs
    | Value (r, vbs) ->
        nat o 1;
        rec_flag o r;
        list value_binding o vbs
    | Primitive v ->
        nat o 2;
        value_declaration o v
    | Type (r, decls) ->
        nat o 3;
        rec_flag o r;
        list type_declaration o decls
    | Typext e ->
        nat o 4;
        type_extension o e
    | Exception e ->
        nat o 5;
        type_exception o e
    | Module m ->
        nat o 6;
        module_binding o m
    | Recmodule ms ->
        nat o 7;
        list module_binding o ms
    | Modtype m ->
        nat o 8;
        module_type_declaration o m
    | Open d ->
        nat o 9;
        module_expr o d.expr;
        bool o d.override;
        loc o d.loc;
        attributes o d.attributes
    | Class cs ->
        nat o 10;
        list class_declaration o cs
    | Class_type cs ->
        nat o 11;
        list class_declaration o cs
    | Include i ->
        nat o 12;
        module_expr o i.expr;
        signature o i.signature;
        loc o i.loc;
        attributes o i.attributes
    | Attribute a ->
        nat o 13;
        attribute o a);
    loc o item.loc

  and signature_tree_item o (item : Signature.item) =
    (match item.desc with
    | Value v ->
        nat o 0;
        value_declaration o v
    | Type (r, decls) ->
        nat o 1;
        rec_flag o r;
        list type_declaration o decls
    | Typesubst decls ->
        nat o 2;
        list type_declaration o decls
    | Typext e ->
        nat o 3;
        type_extension o e
    | Exception e ->
        nat o 4;
        type_exception o e
    | Module m ->
        nat o 5;
        module_declaration o m
    | Modsubst (p, name) ->
        nat o 6;
        path o p;
        located string o name
    | Recmodule ms ->
        nat o 7;
        list module_declaration o ms
    | Modtype m ->
        nat o 8;
        module_type_declaration o m
    | Modtypesubst m ->
        nat o 9;
        module_type_declaration o m
    | Open d ->
        nat o 10;
        open_description o d
    | Include i ->
        nat o 11;
        module_type_expr o i.type_;
        signature o i.signature;
        loc o i.loc;
        attributes o i.attributes
    | Class cs ->
        nat o 12;
        list class_declaration o cs
    | Class_type cs ->
        nat o 13;
        list class_declaration o cs
    | Attribute a ->
        nat o 14;
        attribute o a);
    loc o item.loc

  let unit_facts o (u : unit_facts) =
    string o u.source;
    list string o u.imports;
    match u.tree with
    | Implementation items ->
        nat o 0;
        list structure_item o items
    | Interface items ->
        nat o 1;
        list signature_tree_item o items

  (* A declaration's fields, then a doc comment's, in the order their records
     list them. *)
  let declaration_kind o (k : Declaration.kind) =
    nat o
      (match k with
      | Value -> 0
      | Type -> 1
      | Module -> 2
      | Module_type -> 3
      | Class -> 4
      | Class_type -> 5
      | Constructor -> 6
      | Exception -> 7
      | Extension -> 8
      | Field -> 9
      | Method -> 10
      | Instance_variable -> 11)

  let rec declaration o (d : Declaration.t) =
    string o d.name;
    declaration_kind o d.kind;
    loc o d.loc;
    bool o d.deprecated;
    list string o d.deriving;
    list arg_label o d.arg_labels;
    bool o d.mutable_field;
    list declaration o d.children

  let doc o (d : Doc.t) =
    string o d.text;
    loc o d.loc;
    int o d.offset;
    pair int int o d.declaration

  let parse o (p : parse) =
    list declaration o p.declarations;
    list doc o p.docs

  let nested o (n : Nested.t) =
    string o n.source;
    string o n.name

  let answer o = function
    | Facts u ->
        nat o 0;
        unit_facts o u
    | Unusable why ->
        nat o 1;
        nat o (match why with Absent -> 0 | Stale -> 1 | Partial -> 2)
    | Failed msg ->
        nat o 2;
        string o msg
    | Signature s ->
        nat o 3;
        signature o s
    | Parsed p ->
        nat o 4;
        parse o p
    | Imports names ->
        nat o 5;
        list string o names
    | Catalogue c ->
        nat o 6;
        option string o c.compiled_from;
        list nested o c.nested
    | Located files ->
        nat o 7;
        list string o files

  (* The body: the answer, then its table of type nodes. Writing a node's
     description may queue nodes not yet written, so the table is written
     until the queue is empty. *)
  let body a =
    let o =
      {
        buf = Buffer.create 4096;
        seen = Hashtbl.create 1024;
        pending = Queue.create ();
      }
    in
    answer o a;
    let tree = o.buf in
    let table = Buffer.create 4096 in
    o.buf <- table;
    let count = ref 0 in
    while not (Queue.is_empty o.pending) do
      let t = Queue.pop o.pending in
      incr count;
      nat o t.id;
      type_desc o t.desc
    done;
    o.buf <- tree;
    nat o !count;
    Buffer.add_buffer tree table;
    Buffer.contents tree
end

(* The reader of a body. Every read checks the bytes it needs are there; a
   type's id makes its node on first sight, and the table must then describe
   each node made, once. *)
module In = struct
  exception Malformed of string

  type t = {
    s : string;
    mutable pos : int;
    nodes : (int, Type.t) Hashtbl.t;
    described : (int, unit) Hashtbl.t;
  }

  let malformed what pos =
    raise (Malformed (what ^ " at byte " ^ string_of_int pos))

  let byte i =
    if i.pos >= String.length i.s then malformed "bytes missing" i.pos;
    let c = i.s.[i.pos] in
    i.pos <- i.pos + 1;
    Char.code c

  (* A natural fits in an OCaml int: nine bytes of seven bits. The loop takes
     [i] as an argument rather than closing over it, so reading a natural
     allocates nothing. *)
  let rec nat_from i acc shift =
    if shift > 56 then malformed "an integer too long" i.pos;
    let b = byte i in
    let acc = acc lor ((b land 0x7f) lsl shift) in
    if b land 0x80 = 0 then acc else nat_from i acc (shift + 7)

  let nat i = nat_from i 0 0

  let int i =
    let z = nat i in
    (z lsr 1) lxor -(z land 1)

  let index i =
    let n = nat i in
    if n < 0 then malformed "an index out of range" i.pos;
    n

  let bad i n =
    malformed ("constructor " ^ string_of_int n ^ " out of range") i.pos

  let bool i = match nat i with 0 -> false | 1 -> true | n -> bad i n
  let char i = Char.chr (byte i)

  let length i =
    let n = index i in
    if n > String.length i.s - i.pos then
      malformed "a length out of range" i.pos;
    n

  let string i =
    let n = length i in
    let s = String.sub i.s i.pos n in
    i.pos <- i.pos + n;
    s

  (* The elements are read first to last: each read moves [i.pos]. *)
  let list f i =
    let rec go acc n =
      if n = 0 then List.rev acc else go (f i :: acc) (n - 1)
    in
    go [] (length i)

  let option f i = match nat i with 0 -> None | 1 -> Some (f i) | n -> bad i n

  let pair f g i =
    let a = f i in
    let b = g i in
    (a, b)

  let position i =
    let line = int i in
    let col = int i in
    let offset = int i in
    { line; col; offset }

  let loc i =
    let start = position i in
    let stop = position i in
    let ghost = bool i in
    { start; stop; ghost }

  let located f i =
    let txt = f i in
    let loc = loc i in
    { txt; loc }

  let ident i : Ident.t =
    let name = string i in
    let stamp = int i in
    let scope : Ident.scope =
      match nat i with
      | 0 -> Local
      | 1 -> Persistent
      | 2 -> Predef
      | n -> bad i n
    in
    { name; stamp; scope }

  let rec path i : Path.t =
    match nat i with
    | 0 -> Ident (ident i)
    | 1 ->
        let p = path i in
        Dot (p, string i)
    | 2 ->
        let f = path i in
        Apply (f, path i)
    | 3 ->
        let p = path i in
        Derived (p, option string i)
    | n -> bad i n

  let rec longident i : Longident.t =
    match nat i with
    | 0 -> Name (string i)
    | 1 ->
        let l = longident i in
        Dot (l, string i)
    | 2 ->
        let f = longident i in
        Apply (f, longident i)
    | n -> bad i n

  let written i = located longident i

  let arg_label i =
    match nat i with
    | 0 -> Nolabel
    | 1 -> Labelled (string i)
    | 2 -> Optional (string i)
    | n -> bad i n

  let type_ i =
    let id = index i in
    match Hashtbl.find_opt i.nodes id with
    | Some t -> t
    | None ->
        let t = Type.v id (Other []) in
        Hashtbl.add i.nodes id t;
        t

  let tag i : Type.tag =
    match nat i with
    | 0 -> Present (option type_ i)
    | 1 ->
        let constant = bool i in
        Either (constant, list type_ i)
    | 2 -> Absent
    | n -> bad i n

  let type_desc i : Type.desc =
    match nat i with
    | 0 -> Var (option string i)
    | 1 -> Univar (option string i)
    | 2 ->
        let l = arg_label i in
        let a = type_ i in
        Arrow (l, a, type_ i)
    | 3 -> Tuple (list (pair (option string) type_) i)
    | 4 ->
        let p = path i in
        Constr (p, list type_ i)
    | 5 -> Object (type_ i)
    | 6 ->
        let name = string i in
        let t = type_ i in
        Field (name, t, type_ i)
    | 7 -> Nil
    | 8 ->
        let tags = list (pair string tag) i in
        let more = type_ i in
        let closed = bool i in
        Variant { tags; more; closed; name = option (pair path (list type_)) i }
    | 9 ->
        let t = type_ i in
        Poly (t, list type_ i)
    | 10 ->
        let p = path i in
        Package (p, list (pair (list string) type_) i)
    | 11 -> Other (list type_ i)
    | n -> bad i n

  let value i : Value.t =
    let type_ = type_ i in
    let kind : Value.kind =
      match nat i with
      | 0 -> Plain
      | 1 ->
          let name = string i in
          Primitive { name; arity = int i }
      | 2 -> Other
      | n -> bad i n
    in
    { type_; kind }

  let field i : Field.t =
    let name = string i in
    let mutable_ = bool i in
    { name; mutable_; type_ = type_ i }

  let constructor i : Constructor.t =
    let name = string i in
    let args : Constructor.args =
      match nat i with
      | 0 -> Tuple (list type_ i)
      | 1 -> Record (list field i)
      | n -> bad i n
    in
    { name; args; result = option type_ i }

  let type_decl i : Type_decl.t =
    let params = list type_ i in
    let kind : Type_decl.kind =
      match nat i with
      | 0 -> Abstract
      | 1 -> Record (list field i)
      | 2 -> Variant (list constructor i)
      | 3 -> Open
      | n -> bad i n
    in
    let manifest = option type_ i in
    { params; kind; manifest; private_ = bool i }

  let rec module_type i : Module_type.t =
    match nat i with
    | 0 -> Ident (path i)
    | 1 -> Signature (signature i)
    | 2 ->
        let param = option module_type i in
        Functor (param, module_type i)
    | 3 -> Alias (path i)
    | n -> bad i n

  and signature i = list signature_item i

  and signature_item i : Module_type.item =
    match nat i with
    | 0 ->
        let id = ident i in
        Value (id, value i)
    | 1 ->
        let id = ident i in
        Type (id, type_decl i)
    | 2 ->
        let id = ident i in
        Module (id, module_type i)
    | 3 ->
        let id = ident i in
        Module_type (id, option module_type i)
    | 4 -> Other
    | n -> bad i n

  let attribute i : Attribute.t =
    let name = located string i in
    let payload : Attribute.payload =
      match nat i with
      | 0 ->
          let s = string i in
          String (s, loc i)
      | 1 -> Idents (list (list string) i)
      | 2 -> Other
      | n -> bad i n
    in
    { name; payload; loc = loc i }

  let attributes i = list attribute i

  let constant i : Constant.t =
    match nat i with
    | 0 -> Int (string i)
    | 1 -> Char (char i)
    | 2 ->
        let s = string i in
        let l = loc i in
        String (s, l, option string i)
    | 3 -> Float (string i)
    | n -> bad i n

  let rec_flag i =
    match nat i with 0 -> Nonrecursive | 1 -> Recursive | n -> bad i n

  let partial i : partial =
    match nat i with 0 -> Partial | 1 -> Total | n -> bad i n

  let rec core_type i : Core_type.t =
    let desc : Core_type.desc =
      match nat i with
      | 0 ->
          let p = path i in
          let l = written i in
          Constr (p, l, list core_type i)
      | 1 ->
          let label = arg_label i in
          let a = core_type i in
          Arrow (label, a, core_type i)
      | 2 -> Other (list core_type i)
      | n -> bad i n
    in
    let type_ = type_ i in
    let loc = loc i in
    { desc; type_; loc; attributes = attributes i }

  let rec pattern i : Pattern.t =
    let desc = pattern_desc i in
    let loc = loc i in
    let type_ = type_ i in
    let attributes = attributes i in
    { desc; loc; type_; attributes; constraints = list core_type i }

  and pattern_desc i : Pattern.desc =
    match nat i with
    | 0 -> Any
    | 1 ->
        let id = ident i in
        Var (id, located string i)
    | 2 ->
        let p = pattern i in
        let id = ident i in
        Alias (p, id, located string i)
    | 3 -> Constant (constant i)
    | 4 -> Tuple (list (pair (option string) pattern) i)
    | 5 ->
        let l = written i in
        let name = string i in
        Construct (l, name, list pattern i)
    | 6 ->
        let tag = string i in
        Variant (tag, option pattern i)
    | 7 ->
        let fields =
          list
            (fun i ->
              let l = written i in
              let name = string i in
              (l, name, pattern i))
            i
        in
        Record (fields, bool i)
    | 8 -> Array (list pattern i)
    | 9 -> Lazy (pattern i)
    | 10 ->
        let a = pattern i in
        Or (a, pattern i)
    | 11 -> Value (pattern i)
    | 12 -> Exception (pattern i)
    | 13 -> Other (list pattern i)
    | n -> bad i n

  let label_declaration i : Label_declaration.t =
    let id = ident i in
    let name = located string i in
    let mutable_ = bool i in
    let type_ = core_type i in
    let loc = loc i in
    { id; name; mutable_; type_; loc; attributes = attributes i }

  let constructor_args i : Constructor_declaration.args =
    match nat i with
    | 0 -> Tuple (list core_type i)
    | 1 -> Record (list label_declaration i)
    | n -> bad i n

  let constructor_declaration i : Constructor_declaration.t =
    let id = ident i in
    let name = located string i in
    let args = constructor_args i in
    let result = option core_type i in
    let loc = loc i in
    { id; name; args; result; loc; attributes = attributes i }

  let type_declaration i : Type_declaration.t =
    let id = ident i in
    let name = located string i in
    let params = list core_type i in
    let decl = type_decl i in
    let kind : Type_declaration.kind =
      match nat i with
      | 0 -> Abstract
      | 1 -> Variant (list constructor_declaration i)
      | 2 -> Record (list label_declaration i)
      | 3 -> Open
      | n -> bad i n
    in
    let private_ = bool i in
    let manifest = option core_type i in
    let loc = loc i in
    {
      id;
      name;
      params;
      decl;
      kind;
      private_;
      manifest;
      loc;
      attributes = attributes i;
    }

  let extension_constructor i : Extension_constructor.t =
    let id = ident i in
    let name = located string i in
    let kind : Extension_constructor.kind =
      match nat i with
      | 0 ->
          let args = constructor_args i in
          Decl (args, option core_type i)
      | 1 ->
          let p = path i in
          Rebind (p, written i)
      | n -> bad i n
    in
    let loc = loc i in
    { id; name; kind; loc; attributes = attributes i }

  let type_extension i : Type_extension.t =
    let path = path i in
    let written = written i in
    let constructors = list extension_constructor i in
    let loc = loc i in
    { path; written; constructors; loc; attributes = attributes i }

  let type_exception i : Type_exception.t =
    let constructor = extension_constructor i in
    let loc = loc i in
    { constructor; loc; attributes = attributes i }

  let value_declaration i : Value_declaration.t =
    let id = ident i in
    let name = located string i in
    let type_ = core_type i in
    let prim = list string i in
    let loc = loc i in
    { id; name; type_; prim; loc; attributes = attributes i }

  let open_description i : Open_description.t =
    let path = path i in
    let written = written i in
    let override = bool i in
    let loc = loc i in
    { path; written; override; loc; attributes = attributes i }

  let class_field i : Class_field.t =
    let desc : Class_field.desc =
      match nat i with
      | 0 ->
          let name = string i in
          Variable (name, core_type i)
      | 1 ->
          let name = string i in
          Method (name, core_type i)
      | 2 -> Other
      | n -> bad i n
    in
    let loc = loc i in
    { desc; loc; attributes = attributes i }

  let rec expression i : Expression.t =
    let desc = expression_desc i in
    let loc = loc i in
    let type_ = type_ i in
    let attributes = attributes i in
    { desc; loc; type_; attributes; constraints = list core_type i }

  and expression_desc i : Expression.desc =
    match nat i with
    | 0 ->
        let p = path i in
        let l = written i in
        Ident (p, l, value i)
    | 1 -> Constant (constant i)
    | 2 ->
        let r = rec_flag i in
        let vbs = list value_binding i in
        Let (r, vbs, expression i)
    | 3 ->
        let params = list function_param i in
        Function (params, function_body i)
    | 4 ->
        let f = expression i in
        Apply (f, list (pair arg_label (option expression)) i)
    | 5 ->
        let e = expression i in
        let cases = list case i in
        let effects = list case i in
        Match (e, cases, effects, partial i)
    | 6 ->
        let e = expression i in
        let cases = list case i in
        Try (e, cases, list case i)
    | 7 -> Tuple (list (pair (option string) expression) i)
    | 8 ->
        let l = written i in
        let name = string i in
        Construct (l, name, list expression i)
    | 9 ->
        let tag = string i in
        Variant (tag, option expression i)
    | 10 ->
        let fields = list (pair string record_field) i in
        Record { fields; extended = option expression i }
    | 11 ->
        let e = expression i in
        let l = written i in
        Field (e, l, string i)
    | 12 ->
        let e = expression i in
        let l = written i in
        let name = string i in
        Setfield (e, l, name, expression i)
    | 13 -> Array (list expression i)
    | 14 ->
        let c = expression i in
        let a = expression i in
        If (c, a, option expression i)
    | 15 ->
        let a = expression i in
        Sequence (a, expression i)
    | 16 ->
        let c = expression i in
        While (c, expression i)
    | 17 ->
        let index = ident i in
        let low = expression i in
        let high = expression i in
        For { index; low; high; body = expression i }
    | 18 ->
        let e = expression i in
        Send (e, string i)
    | 19 -> New (path i)
    | 20 -> Instvar (path i)
    | 21 ->
        let p = path i in
        Setinstvar (p, expression i)
    | 22 -> Override (list (pair (located string) expression) i)
    | 23 ->
        let item = structure_item i in
        Local (item, expression i)
    | 24 -> Assert (expression i)
    | 25 -> Lazy (expression i)
    | 26 -> Object (list expression i)
    | 27 -> Pack (module_expr i)
    | 28 ->
        let let_ = binding_op i in
        let ands = list binding_op i in
        Letop { let_; ands; body = case i }
    | 29 -> Unreachable
    | 30 ->
        let l = written i in
        Extension_constructor (l, path i)
    | 31 ->
        let e = expression i in
        let l = written i in
        Atomic_loc (e, l, string i)
    | n -> bad i n

  and record_field i : Expression.record_field =
    match nat i with
    | 0 -> Kept
    | 1 ->
        let l = written i in
        Overridden (l, expression i)
    | n -> bad i n

  and function_body i : Expression.body =
    match nat i with
    | 0 -> Body (expression i)
    | 1 ->
        let cases = list case i in
        let partial = partial i in
        let loc = loc i in
        Cases { cases; partial; loc; attributes = attributes i }
    | n -> bad i n

  and case i : Expression.case =
    let lhs = pattern i in
    let guard = option expression i in
    { lhs; guard; rhs = expression i }

  and binding_op i : Binding_op.t =
    let op = path i in
    let name = located string i in
    let expression = expression i in
    { op; name; expression; loc = loc i }

  and function_param i : Function_param.t =
    let label = arg_label i in
    let param = ident i in
    let kind : Function_param.kind =
      match nat i with
      | 0 -> Pattern (pattern i)
      | 1 ->
          let p = pattern i in
          Default (p, expression i)
      | n -> bad i n
    in
    { label; param; kind; loc = loc i }

  and value_binding i : Value_binding.t =
    let pattern = pattern i in
    let expression = expression i in
    let attributes = attributes i in
    { pattern; expression; attributes; loc = loc i }

  and module_expr i : Module_expr.t =
    let desc : Module_expr.desc =
      match nat i with
      | 0 ->
          let p = path i in
          Ident (p, written i)
      | 1 -> Structure (list structure_item i)
      | 2 ->
          let param = functor_parameter i in
          Functor (param, module_expr i)
      | 3 ->
          let f = module_expr i in
          Apply (f, module_expr i)
      | 4 -> Apply_unit (module_expr i)
      | 5 ->
          let m = module_expr i in
          Constraint (m, option module_type_expr i)
      | 6 -> Unpack (expression i)
      | n -> bad i n
    in
    let loc = loc i in
    let type_ = module_type i in
    { desc; loc; type_; attributes = attributes i }

  and functor_parameter i : Functor_parameter.t =
    match nat i with
    | 0 -> Unit
    | 1 ->
        let id = option ident i in
        let name = located (option string) i in
        Named (id, name, module_type_expr i)
    | n -> bad i n

  and module_type_expr i : Module_type_expr.t =
    let desc : Module_type_expr.desc =
      match nat i with
      | 0 ->
          let p = path i in
          Ident (p, written i)
      | 1 -> Signature (list signature_tree_item i)
      | 2 ->
          let param = functor_parameter i in
          Functor (param, module_type_expr i)
      | 3 ->
          let mty = module_type_expr i in
          With (mty, list constraint_ i)
      | 4 -> Typeof (module_expr i)
      | 5 ->
          let p = path i in
          Alias (p, written i)
      | n -> bad i n
    in
    let type_ = module_type i in
    let loc = loc i in
    { desc; type_; loc; attributes = attributes i }

  and constraint_ i : Module_type_expr.constraint_ =
    match nat i with
    | 0 -> Type (type_declaration i)
    | 1 -> Type_subst (type_declaration i)
    | 2 ->
        let p = path i in
        Module (p, written i)
    | 3 ->
        let p = path i in
        Module_subst (p, written i)
    | 4 -> Module_type (module_type_expr i)
    | 5 -> Module_type_subst (module_type_expr i)
    | n -> bad i n

  and module_binding i : Module_binding.t =
    let id = option ident i in
    let name = located (option string) i in
    let expr = module_expr i in
    let attributes = attributes i in
    { id; name; expr; attributes; loc = loc i }

  and module_declaration i : Module_declaration.t =
    let id = option ident i in
    let name = located (option string) i in
    let type_ = module_type_expr i in
    let attributes = attributes i in
    { id; name; type_; attributes; loc = loc i }

  and module_type_declaration i : Module_type_declaration.t =
    let id = ident i in
    let name = located string i in
    let type_ = option module_type_expr i in
    let attributes = attributes i in
    { id; name; type_; attributes; loc = loc i }

  and class_declaration i : Class_declaration.t =
    let name = located string i in
    let fields = list class_field i in
    let expressions = list expression i in
    let loc = loc i in
    { name; fields; expressions; loc; attributes = attributes i }

  and structure_item i : Structure.item =
    let desc : Structure.desc =
      match nat i with
      | 0 ->
          let e = expression i in
          Eval (e, attributes i)
      | 1 ->
          let r = rec_flag i in
          Value (r, list value_binding i)
      | 2 -> Primitive (value_declaration i)
      | 3 ->
          let r = rec_flag i in
          Type (r, list type_declaration i)
      | 4 -> Typext (type_extension i)
      | 5 -> Exception (type_exception i)
      | 6 -> Module (module_binding i)
      | 7 -> Recmodule (list module_binding i)
      | 8 -> Modtype (module_type_declaration i)
      | 9 ->
          let expr = module_expr i in
          let override = bool i in
          let loc = loc i in
          Open { expr; override; loc; attributes = attributes i }
      | 10 -> Class (list class_declaration i)
      | 11 -> Class_type (list class_declaration i)
      | 12 ->
          let expr = module_expr i in
          let signature = signature i in
          let loc = loc i in
          Include { expr; signature; loc; attributes = attributes i }
      | 13 -> Attribute (attribute i)
      | n -> bad i n
    in
    { desc; loc = loc i }

  and signature_tree_item i : Signature.item =
    let desc : Signature.desc =
      match nat i with
      | 0 -> Value (value_declaration i)
      | 1 ->
          let r = rec_flag i in
          Type (r, list type_declaration i)
      | 2 -> Typesubst (list type_declaration i)
      | 3 -> Typext (type_extension i)
      | 4 -> Exception (type_exception i)
      | 5 -> Module (module_declaration i)
      | 6 ->
          let p = path i in
          Modsubst (p, located string i)
      | 7 -> Recmodule (list module_declaration i)
      | 8 -> Modtype (module_type_declaration i)
      | 9 -> Modtypesubst (module_type_declaration i)
      | 10 -> Open (open_description i)
      | 11 ->
          let type_ = module_type_expr i in
          let signature = signature i in
          let loc = loc i in
          Include { type_; signature; loc; attributes = attributes i }
      | 12 -> Class (list class_declaration i)
      | 13 -> Class_type (list class_declaration i)
      | 14 -> Attribute (attribute i)
      | n -> bad i n
    in
    { desc; loc = loc i }

  let unit_facts i =
    let source = string i in
    let imports = list string i in
    let tree =
      match nat i with
      | 0 -> Implementation (list structure_item i)
      | 1 -> Interface (list signature_tree_item i)
      | n -> bad i n
    in
    { source; imports; tree }

  let declaration_kind i : Declaration.kind =
    match nat i with
    | 0 -> Value
    | 1 -> Type
    | 2 -> Module
    | 3 -> Module_type
    | 4 -> Class
    | 5 -> Class_type
    | 6 -> Constructor
    | 7 -> Exception
    | 8 -> Extension
    | 9 -> Field
    | 10 -> Method
    | 11 -> Instance_variable
    | n -> bad i n

  let rec declaration i : Declaration.t =
    let name = string i in
    let kind = declaration_kind i in
    let loc = loc i in
    let deprecated = bool i in
    let deriving = list string i in
    let arg_labels = list arg_label i in
    let mutable_field = bool i in
    let children = list declaration i in
    {
      name;
      kind;
      loc;
      deprecated;
      deriving;
      arg_labels;
      mutable_field;
      children;
    }

  let doc i : Doc.t =
    let text = string i in
    let loc = loc i in
    let offset = int i in
    let declaration = pair int int i in
    { text; loc; offset; declaration }

  let parse i =
    let declarations = list declaration i in
    let docs = list doc i in
    { declarations; docs }

  let nested i : Nested.t =
    let source = string i in
    let name = string i in
    { source; name }

  let answer i =
    match nat i with
    | 0 -> Facts (unit_facts i)
    | 1 -> (
        match nat i with
        | 0 -> Unusable Absent
        | 1 -> Unusable Stale
        | 2 -> Unusable Partial
        | n -> bad i n)
    | 2 -> Failed (string i)
    | 3 -> Signature (signature i)
    | 4 -> Parsed (parse i)
    | 5 -> Imports (list string i)
    | 6 ->
        let compiled_from = option string i in
        let nested = list nested i in
        Catalogue { compiled_from; nested }
    | 7 -> Located (list string i)
    | n -> bad i n

  let table i =
    for _ = 1 to length i do
      let t = type_ i in
      if Hashtbl.mem i.described t.id then
        malformed ("type node " ^ string_of_int t.id ^ " described twice") i.pos;
      Hashtbl.add i.described t.id ();
      Type.set t (type_desc i)
    done;
    Hashtbl.iter
      (fun id _ ->
        if not (Hashtbl.mem i.described id) then
          malformed
            ("type node " ^ string_of_int id ^ " not in the table")
            i.pos)
      i.nodes

  let body s =
    let i =
      {
        s;
        pos = 0;
        nodes = Hashtbl.create 1024;
        described = Hashtbl.create 1024;
      }
    in
    match
      let a = answer i in
      table i;
      if i.pos <> String.length s then malformed "bytes left over" i.pos;
      a
    with
    | a -> Ok a
    | exception Malformed msg -> Error msg
end

let magic = "merlint-facts-3"
let length_digits = 16
let header_length = String.length magic + length_digits

let hex n =
  String.init length_digits (fun k ->
      "0123456789abcdef".[(n lsr (4 * (length_digits - 1 - k))) land 15])

let encode answer =
  let body = Out.body answer in
  magic ^ hex (String.length body) ^ body

let body_length header =
  let m = String.length magic in
  if String.length header <> header_length || String.sub header 0 m <> magic
  then Error "not a merlint fact answer"
  else
    match int_of_string_opt ("0x" ^ String.sub header m length_digits) with
    | Some n when n >= 0 -> Ok n
    | _ -> Error "a merlint fact answer of unreadable length"

let decode = In.body
