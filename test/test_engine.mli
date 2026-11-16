(** Rules coordinator tests. *)

val suite : string * unit Alcotest.test_case list
(** [suite] is the test suite for engine functionality. *)

val progress_suite : string * unit Alcotest.test_case list
(** [progress_suite] checks observable completion of each source. *)

val provenance_suite : string * unit Alcotest.test_case list
(** [provenance_suite] checks generated source ownership and authored findings.
*)

val workspace_config_suite : string * unit Alcotest.test_case list
(** [workspace_config_suite] checks typed recovery in nested Dune projects. *)

val recovery_suite : string * unit Alcotest.test_case list
(** [recovery_suite] checks complete typing with absent and partial annotations.
*)

val unread_suite : string * unit Alcotest.test_case list
(** [unread_suite] checks that a source no typed tree describes is unresolved
    and that no rule over facts runs on it. *)
