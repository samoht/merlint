let supervise xs =
  List.map
    (fun x ->
      if x > 0 then
        if x < 100 then
          if x mod 2 = 0 then
            if x mod 3 = 0 then
              if x mod 5 = 0 then x else 0
            else 0
          else 0
        else 0
      else 0)
    xs
