(** Naming convention utilities. *)

val to_capitalized_snake_case : string -> string
(** [to_capitalized_snake_case name] converts PascalCase to Snake_case, for
    modules, variants and constructors. All-uppercase names and names with
    underscores are left as they are; otherwise words are split at boundaries: a
    two-letter acronym stays together when followed by lowercase, trailing
    uppercase letters stay together, other boundaries split. The first word and
    later all-uppercase words keep their capitalization, other words are
    lowercased. *)

val to_lowercase_snake_case : string -> string
(** [to_lowercase_snake_case name] converts any case to lowercase_snake_case,
    for values, types and fields, using the same splitting rules as
    {!to_capitalized_snake_case} then lowercasing everything. *)

val is_pascal_case : string -> bool
(** [is_pascal_case name] checks if name follows PascalCase convention. *)
