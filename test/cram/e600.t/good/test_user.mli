(** Test module interface - only exports suite *)

val suite : string * unit Alcotest.test_case list
val genesis_recovery_suite : string * unit Alcotest.test_case list
