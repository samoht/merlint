type t = { name : string; count : int }

let v name = { name; count = 0 }
let bump t = { t with count = t.count + 1 }
