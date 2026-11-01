(** Suite declarations use both the tuple and the canonical library alias. *)

val suite : string * unit Alcotest.test_case list
val genesis_recovery_suite : unit Alcotest.test
