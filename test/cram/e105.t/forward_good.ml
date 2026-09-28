type _ Effect.t += Ask : int Effect.t

let forward f =
  Effect.Deep.try_with f ()
    {
      effc =
        (fun (type a) (e : a Effect.t) ->
          match e with
          | Ask ->
              Some
                (fun (k : (a, _) Effect.Deep.continuation) ->
                  match Effect.perform Ask with
                  | v -> Effect.Deep.continue k v
                  | exception exn -> Effect.Deep.discontinue k exn)
          | _ -> None);
    }
