let print_status passed = if passed then "✓" else "✗"
let style_pass = Console.Style.(fg Console.Color.green)
let style_fail = Console.Style.(fg Console.Color.red)

let print_color passed text =
  Fmt.str "%a"
    (Console.Style.styled
       (if passed then style_pass else style_fail)
       Fmt.string)
    text
