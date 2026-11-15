(** Sources outside the active build context. *)

val print :
  fs:Eio.Fs.dir_ty Eio.Path.t ->
  root:Fpath.t ->
  report_path:(string -> string) ->
  Fpath.t list ->
  unit
(** [print ~fs ~root ~report_path files] names the source each select built in
    place of [files], or the disabled stanza that owns them. *)
