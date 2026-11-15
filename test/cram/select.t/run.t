Dune's libraries/select specification compiles the selected source under the
target's name. The other branch remains subject to source rules, and contributes
nothing to the unchecked count. The existing unbuilt transcript pins source
rules; this one flips the same two-way select and pins the selected typed rule.

  $ unset DUNE_BUILD_DIR
  $ rm -rf t && mkdir -p t/lib
  $ cp project t/dune-project
  $ cp library t/lib/dune
  $ cp pick.* t/lib/
  $ chmod u+w t/lib/dune t/lib/pick.present.ml

The missing dependency selects the fallback. Obj.magic in the other branch must
not be typechecked, and the report identifies the selected source of each unit:

  $ merlint --build -r E100 t > fallback.txt; echo $?
  0
  $ sed -n '/^Not in this build/,/^$/p' fallback.txt
  Not in this build (type rules not run):
    t/lib/pick.present.ml   selects t/lib/pick.absent.ml
    t/lib/pick.present.mli  selects t/lib/pick.absent.mli
  

Changing the condition to unix selects the other implementation and interface.
Its Obj.magic must be found by E100, while the fallback is outside this build:

  $ sed 's/no_such_select_dependency/unix/g' library > t/lib/dune
  $ merlint --build -r E100 t > present.txt; echo $?
  1
  $ sed -n '/^Not in this build/,/^$/p' present.txt
  Not in this build (type rules not run):
    t/lib/pick.absent.ml   selects t/lib/pick.present.ml
    t/lib/pick.absent.mli  selects t/lib/pick.present.mli
  
  $ sed -n '/^  - .*Usage of Obj.magic/p' present.txt
    - t/lib/pick.present.ml:1:8: Usage of Obj.magic detected - this is extremely unsafe

An ill-typed selected source still refuses the build. Reporting alternatives
must never make this run complete:

  $ echo 'let broken : int = "wrong"' >> t/lib/pick.present.ml
  $ merlint --build -r E100 t > broken.txt 2>&1; echo $?
  4
