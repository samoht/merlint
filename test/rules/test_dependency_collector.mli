(** Declared dependency-collector package policy. *)

val suite : string * unit Alcotest.test_case list
(** [suite] checks empty-package boundaries against native project rules. *)
