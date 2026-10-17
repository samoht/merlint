let parse_error msg = Error (Fmt.str "parse: %s" msg)
let qualified msg = Stdlib.Error (Fmt.str "q: %s" msg)
let log s = print_endline s
let trace n = log (Fmt.str "n=%d" n)
let shift n = log (Fmt.str "%a" Fmt.int (n + 1))
let maybe x = Some (Fmt.str "value: %s" x)

let log_event buf kind msg =
  Buffer.add_string buf (Fmt.str "[%s] %s\n" kind msg)

let dump_stdout n = print_endline (Fmt.str "n=%d" n)
let dump_stderr n = prerr_endline (Fmt.str "n=%d" n)
let put_string s = print_string (Fmt.str "%s" s)
let put_error s = prerr_string (Fmt.str "%s" s)
let show fmt n = print_endline (Fmt.str fmt n)
