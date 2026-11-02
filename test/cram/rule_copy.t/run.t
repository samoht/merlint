The Dune rule reference defines a copy from its declared dependency to its
declared target. A compiler-version source is compiled as the target module;
the handwritten input remains subject to typed rules, with its own filename.

  $ dune build @check
  $ cmp payload.version.ml _build/default/shadow_seen
  $ merlint --json -r E105 payload.version.ml > source.json
  [1]
  $ python3 -c 'import json; r=json.load(open("source.json")); assert r["unchecked"] == 0; assert [(i["code"], i["location"]["file"], i["location"]["start"]["line"]) for i in r["issues"]] == [("E105", "payload.version.ml", 1)]; print("compiled copy input is examined under its own identity")'
  compiled copy input is examined under its own identity
