(* E331's meaningful-distinction exception: either proposed rename would
   erase the distinction between the shared formatter and a fresh one. *)
let output = ref Format.std_formatter
let get_output () = !output
let make_output () = Format.formatter_of_out_channel Stdlib.stdout
