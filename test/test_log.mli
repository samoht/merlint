(** Domain-safe test logging and its capture regression. *)

val setup : Logs.level option -> unit
(** [setup level] installs the test reporter at [level]. *)

val suite : string * unit Alcotest.test_case list
(** [suite] checks worker reporting through the current Alcotest capture. *)
