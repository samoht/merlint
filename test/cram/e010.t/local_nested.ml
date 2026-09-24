let supervise x y z =
  let rec wait x =
    if x > 0 then
      if y > 0 then
        if z > 0 then
          if x < 100 then
            if y < 100 then wait (x - 1) else 0
          else 0
        else 0
      else 0
    else 0
  in
  wait x
