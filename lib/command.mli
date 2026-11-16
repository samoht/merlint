(** Generic command execution utility. *)

val run :
  ?env:string array ->
  ?cwd:Eio.Fs.dir_ty Eio.Path.t ->
  _ Eio.Process.mgr ->
  string ->
  (string, string) result
(** [run ?env ?cwd mgr cmd] executes shell command [cmd] in the environment
    [env], each entry [NAME=value], this process's own by default, and in the
    directory [cwd], this process's own by default. *)
