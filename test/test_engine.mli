(** Rules coordinator tests. *)

val suite : string * unit Alcotest.test_case list
(** [suite] is the test suite for engine functionality. *)

val provenance_suite : string * unit Alcotest.test_case list
(** [provenance_suite] checks generated source ownership and authored findings.
*)
