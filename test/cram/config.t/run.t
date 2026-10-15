A key merlint has no case for is a typo, a key that was renamed, or one from a
merlint that never existed. Reading past it would leave the file looking like
configuration that is in force when none of it is, and the rule it configures
running at its default.

  $ cat > dune-project <<EOF
  > (lang dune 3.0)
  > EOF

A near miss of a real key is refused with the key that was meant, so the fix
is one edit:

  $ cat > merlint.toml <<EOF
  > disalowed_modules = ["Stdlib.Printf"]
  > EOF
  $ merlint .
  merlint config: ./merlint.toml: unknown key "disalowed_modules" -- did you mean "disallowed_modules"?
  [4]

  $ cat > merlint.toml <<EOF
  > require_mli_file = false
  > EOF
  $ merlint .
  merlint config: ./merlint.toml: unknown key "require_mli_file" -- did you mean "require_mli_files"?
  [4]

A key close to nothing merlint knows is refused without a guess:

  $ cat > merlint.toml <<EOF
  > banana = 3
  > EOF
  $ merlint .
  merlint config: ./merlint.toml: unknown key "banana". Run `merlint help config` for the keys merlint accepts.
  [4]

A key has one spelling, snake_case; its kebab-case form is unknown:

  $ cat > merlint.toml <<EOF
  > require-mli-files = false
  > EOF
  $ merlint .
  merlint config: ./merlint.toml: unknown key "require-mli-files" -- did you mean "require_mli_files"?
  [4]

Every documented key is accepted, including [workspace], which Project reads
rather than Config:

  $ cat > merlint.toml <<EOF
  > max_complexity = 15
  > allowed_words = ["EdDSA", "ECDSA"]
  > disallowed_libraries = ["fmt"]
  > require_mli_files = true
  > workspace = "."
  > EOF
  $ merlint --show-config . | sed -n '6,8p'
  Settings:
    max_complexity: 15
    max_function_length: 50
