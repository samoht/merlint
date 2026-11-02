(* A declaration in another namespace cannot make this rename ambiguous. *)
module Other = struct
  let make_output () = Format.formatter_of_out_channel Stdlib.stdout
end

let get_output () = Format.std_formatter
