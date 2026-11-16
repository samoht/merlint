A catalogue compiles several authored sources into one unit, each a nested
module behind the line directive that names its source. No typed tree is named
after an authored source: merlint reads the catalogue's, and lints each source
through the module the catalogue compiled it as, at the source's own lines.
A run keeps what the last one left, so the edited source is written afresh:

  $ rm -rf _build
  $ cat > lib/inputs/first.ml <<'EOF'
  > let run f = try f () with _ -> 0
  > EOF
  $ dune build lib/catalogue.cma
  $ merlint --json -r E105 lib/inputs/first.ml lib/inputs/second.ml
  {"project_root":"$TESTCASE_ROOT","files_analyzed":2,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"lib/inputs/first.ml","start":{"line":1,"column":26},"end":{"line":1,"column":27}}}],"excluded":[],"reading":[]}
  [1]

The catalogue holds the bytes its source had when it was compiled. Edit the
source and the catalogue describes other content, which no build of the
catalogue changes: the source is unchecked, and the catch-all the catalogue
still holds is not reported against it.

  $ printf 'let run f = f ()\n' > lib/inputs/first.ml
  $ merlint --json -r E105 lib/inputs/first.ml 2>/dev/null
  {"project_root":"$TESTCASE_ROOT","files_analyzed":1,"rules_applied":0,"total_issues":0,"unchecked":1,"unchecked_files":["lib/inputs/first.ml"],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[],"excluded":[],"reading":[]}
  [2]
