type ('s, 'e) t = { reduce : 's -> 'e -> 's }

let v ~reduce = { reduce }
let step t s e = try Ok (t.reduce s e) with Invalid_argument m -> Error m
