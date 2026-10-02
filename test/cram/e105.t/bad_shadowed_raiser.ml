let raise _ = ()

let protect f = try f () with exn -> raise exn
