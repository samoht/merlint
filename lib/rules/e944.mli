(** E944: Optional sub-library missing depopt declaration. *)
val required_depopt : string -> string option
(** [required_depopt library] is the opam package its parent builds [library]
    only in the presence of, a [depopts:] entry, as [base-threads] for
    [logs.threaded]; [None] for a library no such entry gates. A package whose
    stanzas link [library] must declare that package. *)

val rule : Rule.t
(** [rule] is the E944 rule definition. *)
