Installed dependency evidence follows the explicit active switch even when
one valid compiled checkout has no local switch link.

  $ test -n "$OPAM_SWITCH_PREFIX"
  $ active_switch=$OPAM_SWITCH_PREFIX
  $ for tree in linked unlinked; do
  >   mkdir -p "$tree/lib"
  >   echo '(lang dune 3.0)' > "$tree/dune-project"
  >   echo 'opam-version: "2.0"' > "$tree/probe.opam"
  >   echo '(library (name probe) (public_name probe) (libraries fmt))' > "$tree/lib/dune"
  >   echo 'let answer = 42' > "$tree/lib/probe.ml"
  > done
  $ ln -s "$active_switch" linked/_opam
  $ for tree in linked unlinked; do dune build --root "$tree" @check 2> "$tree.build"; done
  $ for tree in linked unlinked; do
  >   OPAM_SWITCH_PREFIX="$active_switch" merlint --json -r E956 "$tree/" > "$tree.json"; echo "$tree exit=$?"
  > done
  linked exit=1
  unlinked exit=1
  $ python3 - <<'PYTHON'
  > import json
  > for name in ('linked', 'unlinked'):
  >     report = json.load(open(name + '.json'))
  >     print(name, 'unchecked=' + str(report['unchecked']), [(x['code'], x['message']) for x in report['issues']])
  > PYTHON
  linked unchecked=0 [('E956', "fmt is linked by stanza probe but never imported: no compilation unit of fmt appears in the stanza's .cmt imports. Remove it from (libraries ...).")]
  unlinked unchecked=0 [('E956', "fmt is linked by stanza probe but never imported: no compilation unit of fmt appears in the stanza's .cmt imports. Remove it from (libraries ...).")]
