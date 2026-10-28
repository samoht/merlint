module H = Aliased.Hold

let run () =
  let t = H.bump (H.v "x") in
  assert (t.H.count = 1);
  assert (List.length Aliased.Holds.all = 2)
