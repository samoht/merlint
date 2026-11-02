(** Test runner. *)

let () =
  assert (Shared.answer = 42);
  Alcotest.run "e620_bad" []
