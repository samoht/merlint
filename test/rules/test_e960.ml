(* Each shape of the deny list is an arm of its own, read without regard to
   case; the rule reads a basename, never a word inside it. *)
let shape name expected =
  Alcotest.test_case name `Quick (fun () ->
      Alcotest.(check (option string)) name expected (Merlint.E960.shape name))

let pkcs12 = Some "*.p12, a PKCS#12 key store"
let pfx = Some "*.pfx, a PKCS#12 key store"
let rsa = Some "id_rsa*, an SSH private key"

let shape_cases =
  [
    shape "ossl.p12" pkcs12;
    shape "OSSL.P12" pkcs12;
    shape "a.pfx" pfx;
    shape "id_rsa" rsa;
    shape "ID_RSA.pub" rsa;
    shape "id_ed25519_test" (Some "id_ed25519*, an SSH private key");
    shape "id_ecdsa" (Some "id_ecdsa*, an SSH private key");
    shape "ossl.der" None;
    shape "valid_id_rsa_reader.ml" None;
    shape "p12" None;
  ]

let suite =
  let code, cases = Test_helpers.fixture_suite Merlint.E960.rule in
  (code, cases @ shape_cases)
