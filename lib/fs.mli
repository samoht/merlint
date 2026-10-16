(** Counted filesystem primitives.

    [Fs] wraps the [Sys] and [Stdlib] calls the rules make, counting each call
    by I/O class. Paths are {!Fpath.t}; they become strings here, at the call
    into [Sys]. *)

type stats = {
  readdirs : int;
  is_directory_checks : int;
  file_exists_checks : int;
  file_opens : int;
}
(** Snapshot of cumulative I/O counts since the last {!reset_stats}. *)

val stats : unit -> stats
(** [stats ()] snapshots the current counters. *)

val reset_stats : unit -> unit
(** [reset_stats ()] zeroes every counter. Call once at the start of a run. *)

val readdir : Fpath.t -> string array
(** [readdir dir] is [Sys.readdir dir] with the call counted. *)

val readdir_or_empty : Fpath.t -> string list
(** [readdir_or_empty dir] is [readdir dir |> Array.to_list], or [[]] when
    [readdir dir] raises [Sys_error]. *)

val is_directory : Fpath.t -> bool
(** [is_directory p] is [Sys.is_directory p] with the call counted. This is
    [false] when [p] does not exist or cannot be accessed. *)

val file_exists : Fpath.t -> bool
(** [file_exists p] is [Sys.file_exists p] with the call counted. *)

val with_open_in : Fpath.t -> (in_channel -> 'a) -> 'a
(** [with_open_in p f] is [f ic] with [ic] the text channel on [p], closed when
    [f] returns or raises. The open is counted. *)

val with_open_in_bin : Fpath.t -> (in_channel -> 'a) -> 'a
(** [with_open_in_bin p f] is {!with_open_in} for binary mode. *)

val read_file : Fpath.t -> string
(** [read_file p] is the contents of [p], read through {!with_open_in}.

    @raise Sys_error if [p] cannot be opened. *)

val parallel_map : Eio.Executor_pool.t -> 'a list -> ('a -> 'b) -> 'b list
(** [parallel_map pool xs f] applies [f] to every [xs] element on [pool].
    Results are returned in [xs] order. Caller must guarantee that [f] is safe
    to run concurrently across domains -- merlint's rules walk typedtree records
    with no global mutable state, which qualifies; rules that mutate shared
    accumulators must serialise on their own. *)

val default_domain_count : unit -> int
(** [default_domain_count ()] is the runtime's recommended domain count, minus
    the calling domain, with a floor of one. *)

val with_pool :
  _ Eio.Domain_manager.t ->
  ?domain_count:int ->
  (Eio.Executor_pool.t -> 'a) ->
  'a
(** [with_pool dm ?domain_count k] creates a fresh [Eio.Executor_pool] in a
    scoped [Eio.Switch] and runs [k] with it; the pool is torn down when [k]
    returns. Use this once at the top of a pipeline so every downstream
    {!val-parallel_map} shares the same pool. [domain_count] defaults to
    {!default_domain_count}. *)
