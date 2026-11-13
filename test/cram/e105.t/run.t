Build fixture project:
  $ dune build @check

Test bad example - should find catch-all exception handler:
  $ merlint --build -r E105 bad.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (1 total issues)
    [E105] Catch-all Exception Handler (1 issue)
    A handler that matches every exception (with _, with e, | exception _, |
    exception e) and discards it also catches Eio.Cancel.Cancelled and program
    defects such as Not_found or Invalid_argument: a cancelled fiber carries on
    with a made-up answer and a bug reads as an ordinary failure. Match the
    exceptions the call can raise, such as Eio.Io (Eio.Fs.E (Not_found _), _) or
    Unix.Unix_error (ENOENT, _, _), and let the rest propagate. Clean up with
    Fun.protect ~finally or Switch.on_release, or re-raise the bound exception
    with Printexc.raise_with_backtrace. Passing the original exception to a formal
    handler or returning it as typed data makes the handling choice explicit for
    the caller.
    - bad.ml:1:29: Catch-all exception handler found. This can hide unexpected errors.
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬───────────────────────────────────╮
  │ Category     │ Issues                            │
  ├──────────────┼───────────────────────────────────┤
  │ Code Quality │ 1 (1 catch-all exception handler) │
  ╰──────────────┴───────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E105` for the rule's description, hint, and good/bad examples.
  [1]

Test JSON report - should encode the scan report, not only logs:
  $ merlint --build --json -r E105 bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"bad.ml","start":{"line":1,"column":29},"end":{"line":1,"column":30}}}],"excluded":[],"reading":[]}
  [1]

Test good example - should find no issues:
  $ merlint --build -r E105 good.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!

Test bad exception case of a match - `| exception _` catches every exception,
Eio.Cancel.Cancelled and program defects included:
  $ merlint --build --json -r E105 match_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"match_bad.ml","start":{"line":2,"column":48},"end":{"line":2,"column":59}}}],"excluded":[],"reading":[]}
  [1]

Test bad variable-bound exception case of a match that does not re-raise:
  $ merlint --build --json -r E105 match_var_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"match_var_bad.ml","start":{"line":4,"column":4},"end":{"line":4,"column":17}}}],"excluded":[],"reading":[]}
  [1]

Test bad variable-bound try arm that does not re-raise:
  $ merlint --build --json -r E105 var_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"var_bad.ml","start":{"line":3,"column":7},"end":{"line":3,"column":8}}}],"excluded":[],"reading":[]}
  [1]

Test good exception case naming the exception it handles:
  $ merlint --build -r E105 named_good.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!

Test good cleanup arm that re-raises the exception it bound:
  $ merlint --build -r E105 reraise_good.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!

Test good arm that handles one exception by name and re-raises the rest:
  $ merlint --build -r E105 rematch_good.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!

Test good effect handler that hands the exception it bound to the continuation:
discontinue raises it where the effect was performed, so it propagates there:
  $ merlint --build --json -r E105 forward_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}

Every reachable broad path must propagate the caught exception; one branch
or a delayed closure does not establish this.
  $ merlint --build --json -r E105 partial_reraise_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"partial_reraise_bad.ml","start":{"line":5,"column":7},"end":{"line":5,"column":10}}}],"excluded":[],"reading":[]}
  [1]
  $ merlint --build --json -r E105 delayed_reraise_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"delayed_reraise_bad.ml","start":{"line":3,"column":7},"end":{"line":3,"column":10}}}],"excluded":[],"reading":[]}
  [1]
  $ merlint --build --json -r E105 rebound_exception_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"rebound_exception_bad.ml","start":{"line":3,"column":7},"end":{"line":3,"column":11}}}],"excluded":[],"reading":[]}
  [1]
  $ merlint --build --json -r E105 shadowed_raiser_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"shadowed_raiser_bad.ml","start":{"line":2,"column":30},"end":{"line":2,"column":33}}}],"excluded":[],"reading":[]}
  [1]
  $ merlint --build --json -r E105 complete_reraise_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}
  $ merlint --build --json -r E105 alias_reraise_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}
  $ merlint --build --json -r E105 cleanup_reraise_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}
  $ merlint --build --json -r E105 context_reraise_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}

A partially applied helper creates a closure, and a local module may shadow
the standard module. Neither executes the standard rethrow operation:
  $ merlint --build --json -r E105 partial_helper_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"partial_helper_bad.ml","start":{"line":1,"column":30},"end":{"line":1,"column":33}}}],"excluded":[],"reading":[]}
  [1]
  $ merlint --build --json -r E105 shadowed_module_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"shadowed_module_bad.ml","start":{"line":5,"column":30},"end":{"line":5,"column":33}}}],"excluded":[],"reading":[]}
  [1]

Both conditional paths must rethrow. A context format still awaiting an
argument also returns a delayed function instead of propagating:
  $ merlint --build --json -r E105 partial_if_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"partial_if_bad.ml","start":{"line":2,"column":16},"end":{"line":2,"column":19}}}],"excluded":[],"reading":[]}
  [1]
  $ merlint --build --json -r E105 complete_if_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}
  $ merlint --build --json -r E105 partial_context_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"partial_context_bad.ml","start":{"line":3,"column":7},"end":{"line":3,"column":10}}}],"excluded":[],"reading":[]}
  [1]
  $ merlint --build --json -r E105 context_format_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}

A module re-export, a restated Printexc whose raise_with_backtrace is still
the compiler's intrinsic, and a renamed compiler intrinsic still propagate the
exception. A same-named ordinary function that returns does not:
  $ merlint --build --json -r E105 reexport_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}
  $ merlint --build --json -r E105 intrinsic_good.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":0,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":true,"issues":[],"excluded":[],"reading":[]}
  $ merlint --build --json -r E105 reexport_shadow_bad.ml
  {"project_root":"$TESTCASE_ROOT/","files_analyzed":1,"rules_applied":1,"total_issues":1,"unchecked":0,"unchecked_files":[],"unclaimed_files":[],"unbuilt_files":[],"skipped_paths":[],"failed_checks":[],"build_failure":null,"passed":false,"issues":[{"code":"E105","title":"Catch-all Exception Handler","category":"Code Quality","message":"Catch-all exception handler found. This can hide unexpected errors.","location":{"file":"reexport_shadow_bad.ml","start":{"line":7,"column":30},"end":{"line":7,"column":33}}}],"excluded":[],"reading":[]}
  [1]

The explicit exception-router contract delegates the original exception to
the caller's formal handler or returns it as typed data. It also works when
the handler returns a deferred computation. Same-named local fallbacks and
replacement exceptions do not satisfy that contract.

  $ merlint --build -r E105 good_routing.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  Summary: ✓ 0 total issues (applied 1 rule)
  ✓ All checks passed!
  $ merlint --build -r E105 bad_routing.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✗ Code Quality (5 total issues)
    [E105] Catch-all Exception Handler (5 issues)
    A handler that matches every exception (with _, with e, | exception _, |
    exception e) and discards it also catches Eio.Cancel.Cancelled and program
    defects such as Not_found or Invalid_argument: a cancelled fiber carries on
    with a made-up answer and a bug reads as an ordinary failure. Match the
    exceptions the call can raise, such as Eio.Io (Eio.Fs.E (Not_found _), _) or
    Unix.Unix_error (ENOENT, _, _), and let the rest propagate. Clean up with
    Fun.protect ~finally or Switch.on_release, or re-raise the bound exception
    with Printexc.raise_with_backtrace. Passing the original exception to a formal
    handler or returning it as typed data makes the handling choice explicit for
    the caller.
    - bad_routing.ml:5:16: Catch-all exception handler found. This can hide unexpected errors.
    - bad_routing.ml:9:7: Catch-all exception handler found. This can hide unexpected errors.
    - bad_routing.ml:15:7: Catch-all exception handler found. This can hide unexpected errors.
    - bad_routing.ml:21:7: Catch-all exception handler found. This can hide unexpected errors.
    - bad_routing.ml:27:16: Catch-all exception handler found. This can hide unexpected errors.
  ✓ Code Style (0 total issues)
  ✓ Naming Conventions (0 total issues)
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭──────────────┬───────────────────────────────────╮
  │ Category     │ Issues                            │
  ├──────────────┼───────────────────────────────────┤
  │ Code Quality │ 5 (5 catch-all exception handler) │
  ╰──────────────┴───────────────────────────────────╯
  
  
  Summary: ✗ 5 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E105` for the rule's description, hint, and good/bad examples.
  [1]
