(** Domain-safe test logging and its capture regression. *)

val suite : string * unit Alcotest.test_case list
(** [suite] checks worker reporting through the current Alcotest capture. *)
