(** Generic command execution utility. *)

val run :
  ?env:string array -> _ Eio.Process.mgr -> string -> (string, string) result
(** [run ?env mgr cmd] executes shell command [cmd] in the environment [env],
    each entry [NAME=value], this process's own by default. *)
