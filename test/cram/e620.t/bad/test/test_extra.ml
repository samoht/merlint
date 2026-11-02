(** Extra test runner. *)

let () =
  assert (Shared.answer = 42);
  Alcotest.run "e620_bad_extra" []
