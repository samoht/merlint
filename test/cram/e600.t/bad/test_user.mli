(** Test module interface that exports more than just suite *)

val suite : string * unit Alcotest.test_case list
val genesis_recovery_suite : unit -> unit

(* This should not be here - test modules should only export suite *)
val helper_function : unit -> unit
