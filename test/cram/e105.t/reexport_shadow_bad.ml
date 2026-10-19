module Prelude = struct
  let raise _ = ()
end

open Prelude

let protect f = try f () with exn -> raise exn
