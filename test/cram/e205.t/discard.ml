(* Format.ifprintf and ikfprintf consume a format's arguments and print
   nothing, which no function of Fmt does. *)
let silent fmt = Format.ifprintf Format.err_formatter fmt
let ksilent k fmt = Format.ikfprintf k Format.err_formatter fmt
