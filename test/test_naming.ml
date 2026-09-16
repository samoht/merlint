open Merlint

let test_to_capitalized_snake_case () =
  let test input expected =
    let actual = Naming.to_capitalized_snake_case input in
    Alcotest.(check string)
      (Fmt.str "to_capitalized_snake_case %s" input)
      expected actual
  in

  test "WaitingForInput" "Waiting_for_input";
  test "ProcessingData" "Processing_data";
  test "ErrorOccurred" "Error_occurred";

  test "XMLParser" "XML_parser";
  test "HTMLElement" "HTML_element";
  test "OCaml" "OCaml";
  test "OCamlCompiler" "OCaml_compiler";

  test "PartIII" "Part_III";
  test "ParseHTML" "Parse_HTML";
  test "ConvertToXML" "Convert_to_XML";

  test "HTTPSConnection" "HTTPS_connection";
  test "IOError" "IO_error";

  (* Value naming (should be all lowercase) *)
  test "getUserName" "get_user_name";
  test "myValue" "my_value";

  test "Already_correct" "Already_correct";
  test "Has_underscores" "Has_underscores";

  test "A" "A";
  test "AB" "AB";
  test "ABC" "ABC";
  test "AbC" "AbC";
  test "ABc" "ABc"

let test_is_pascal_case () =
  let test input expected =
    let actual = Naming.is_pascal_case input in
    Alcotest.(check bool) (Fmt.str "is_pascal_case %s" input) expected actual
  in

  test "PascalCase" true;
  test "XMLParser" true;
  test "A" true;
  test "ABC" true;
  test "AbC" true;

  test "snake_case" false;
  test "Snake_case" false;
  test "camelCase" false;
  test "has_underscore" false;
  test "" false;
  test "123" false

let suite =
  ( "naming",
    [
      ("to_capitalized_snake_case", `Quick, test_to_capitalized_snake_case);
      ("is_pascal_case", `Quick, test_is_pascal_case);
    ] )
