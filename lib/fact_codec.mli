(** The bytes of the reader's answers.

    The reader writes each {!Fact.answer} as these bytes, and merlint reads them
    back: a header naming the format and the body's length, then the body. This
    module depends on the standard library and {!Fact} alone, for the reason
    {!Fact} does. *)

val magic : string
(** [magic] starts every answer the reader writes, and changes with the
    definitions above or their encoding: an answer of another form is refused by
    its magic rather than read as this one. *)

val header_length : int
(** [header_length] is the length of the header {!encode} writes: {!magic} and
    the length of the body in sixteen hexadecimal digits. *)

val encode : Fact.answer -> string
(** [encode a] is [a] as the reader writes it: the header, then the body.

    The body is the answer, then the table of the type nodes it refers to. A
    value is written in the order its definition gives its components:
    - a natural (a constructor's index, a length, a node's id) as a
      variable-length integer: seven bits a byte from the least significant, the
      high bit set on every byte but the last;
    - an integer in its zigzag form, [2n] for [n >= 0] and [-2n - 1] below, as a
      natural;
    - a boolean as the byte [0] or [1]; a character as its byte;
    - a string as its length, then its bytes;
    - a list as its length, then its elements; an option as [0], or [1] then its
      value; a pair or a triple as its components;
    - a constructor as its index in its definition, from [0], then its
      arguments; a record as its fields;
    - a type, wherever one appears, as the id of its node.

    The table is its length, then each node as its id and its description. Each
    node appears once, whatever the number of references to it, so a shared node
    stays one node and a cycle takes finite bytes. *)

val body_length : string -> (int, string) result
(** [body_length header] is the length of the answer's body after [header], the
    first {!header_length} bytes of an answer. [Error] when [header] does not
    start with {!magic} or its length does not parse. *)

val decode : string -> (Fact.answer, string) result
(** [decode body] is the answer whose body, the bytes after its header, is
    [body]. [Error] when [body] is not one answer: a constructor's index or a
    length out of range, bytes missing or left over, a node referred to and not
    in the table, or a node twice in it. *)
