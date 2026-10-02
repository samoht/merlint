module Stdlib = struct
  let raise _ = ()
end

let protect f = try f () with exn -> Stdlib.raise exn
