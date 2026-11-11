(** Thin counted wrappers around [Sys] / [Stdlib] filesystem primitives so rules
    can be profiled by I/O class. The counters are process-level and reset by
    {!reset_stats}; the engine snapshots them via {!stats} after each run. *)

type counters = {
  mutable readdirs : int;
  mutable is_directory_checks : int;
  mutable file_exists_checks : int;
  mutable file_opens : int;
}

type stats = {
  readdirs : int;
  is_directory_checks : int;
  file_exists_checks : int;
  file_opens : int;
}

let stats_record : counters =
  {
    readdirs = 0;
    is_directory_checks = 0;
    file_exists_checks = 0;
    file_opens = 0;
  }

let reset_stats () =
  stats_record.readdirs <- 0;
  stats_record.is_directory_checks <- 0;
  stats_record.file_exists_checks <- 0;
  stats_record.file_opens <- 0

let stats () : stats =
  {
    readdirs = stats_record.readdirs;
    is_directory_checks = stats_record.is_directory_checks;
    file_exists_checks = stats_record.file_exists_checks;
    file_opens = stats_record.file_opens;
  }

let readdir dir =
  stats_record.readdirs <- stats_record.readdirs + 1;
  Sys.readdir (Fpath.to_string dir)

let readdir_or_empty dir =
  try readdir dir |> Array.to_list with Sys_error _ -> []

let is_directory path =
  stats_record.is_directory_checks <- stats_record.is_directory_checks + 1;
  try Sys.is_directory (Fpath.to_string path) with Sys_error _ -> false

let file_exists path =
  stats_record.file_exists_checks <- stats_record.file_exists_checks + 1;
  Sys.file_exists (Fpath.to_string path)

let with_open_in path f =
  stats_record.file_opens <- stats_record.file_opens + 1;
  let ic = open_in (Fpath.to_string path) in
  Fun.protect ~finally:(fun () -> close_in ic) (fun () -> f ic)

let read_file path =
  with_open_in path (fun ic -> really_input_string ic (in_channel_length ic))

let default_domain_count () = max 1 (Domain.recommended_domain_count () - 1)

(* Every domain of a pool stops for each minor collection any of them makes,
   and a run's allocation is short-lived (0.2% of its bytes promoted), so a
   pool domain runs on a minor heap of at least [pool_minor_heap_words] (32 MB)
   rather than the runtime's 256k words. A domain's minor heap is its own, so
   each job sizes the one it runs on, once. *)
let pool_minor_heap_words = 4 * 1024 * 1024

let size_minor_heap () =
  let gc = Gc.get () in
  if gc.minor_heap_size < pool_minor_heap_words then
    Gc.set { gc with minor_heap_size = pool_minor_heap_words }

let parallel_map pool xs f =
  Eio.Fiber.List.map
    (fun x ->
      Eio.Executor_pool.submit_exn pool ~weight:1.0 (fun () ->
          size_minor_heap ();
          f x))
    xs

let with_pool dm ?domain_count k =
  let domain_count =
    Option.value domain_count ~default:(default_domain_count ())
  in
  Eio.Switch.run @@ fun sw ->
  let pool = Eio.Executor_pool.create ~sw ~domain_count dm in
  k pool
