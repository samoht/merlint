module Prelude = struct
  include Stdlib
end

open Prelude

let protect cleanup f =
  try f ()
  with exn ->
    cleanup ();
    raise exn

let protect_notrace cleanup f =
  try f ()
  with exn ->
    cleanup ();
    raise_notrace exn
