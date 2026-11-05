module Prelude = struct
  include Stdlib

  module Printexc = struct
    include Stdlib.Printexc
  end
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

let protect_backtrace cleanup f =
  try f ()
  with exn ->
    let backtrace = Printexc.get_raw_backtrace () in
    cleanup ();
    Printexc.raise_with_backtrace exn backtrace
