module First = struct
# 1 "inputs/first.ml"
let run f = try f () with _ -> 0
end
module Second = struct
# 1 "inputs/second.ml"
let run f = f ()
end
