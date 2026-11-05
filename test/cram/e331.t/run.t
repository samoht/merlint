Build fixture project:
  $ dune build @check

Test bad example - should find redundant function prefixes:
  $ merlint --build -r E331 bad.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✗ Naming Conventions (11 total issues)
    [E331] Redundant Function Prefixes (11 issues)
    Functions prefixed with 'create_', 'make_', 'get_', or 'find_' can often omit
    the prefix when the remaining name is descriptive enough. For example,
    'create_user' can be just 'user', 'make_widget' can be 'widget', 'get_name'
    can be 'name', and 'find_user' can be 'user' (returning option). Keep the
    prefix only when it adds meaningful distinction or when the bare name would be
    ambiguous. In modules, 'Module.create_module' should be 'Module.v'.
    - bad.ml:13:0: Function 'create_user' has redundant 'create_' prefix - consider 'user' instead. Create_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:14:0: Function 'create_project' has redundant 'create_' prefix - consider 'project' instead. Create_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:18:0: Function 'get_name' has redundant 'get_' prefix - consider 'name' instead. Get_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:19:0: Function 'get_email' has redundant 'get_' prefix - consider 'email' instead. Get_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:20:0: Function 'get_status' has redundant 'get_' prefix - consider 'status' instead. Get_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:23:0: Function 'find_user_by_id' has redundant 'find_' prefix - consider 'user_by_id' instead. Find_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:24:0: Function 'find_project_by_name' has redundant 'find_' prefix - consider 'project_by_name' instead. Find_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:40:0: Function 'create_temp_file' has redundant 'create_' prefix - consider 'temp_file' instead. Create_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:42:0: Function 'get_current_time' has redundant 'get_' prefix - consider 'current_time' instead. Get_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:43:0: Function 'find_free_port' has redundant 'find_' prefix - consider 'free_port' instead. Find_ functions can often omit the prefix when the function name alone is descriptive.
    - bad.ml:44:0: Function 'find_next_available_port' has redundant 'find_' prefix - consider 'next_available_port' instead. Find_ functions can often omit the prefix when the function name alone is descriptive.
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭────────────────────┬─────────────────────────────────────╮
  │ Category           │ Issues                              │
  ├────────────────────┼─────────────────────────────────────┤
  │ Naming Conventions │ 11 (11 redundant function prefixes) │
  ╰────────────────────┴─────────────────────────────────────╯
  
  
  Summary: ✗ 11 total issues (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E331` for the rule's description, hint, and good/bad examples.
  [1]

Test good example - should find no issues:
  $ merlint --build -r E331 good.ml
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

A qualified allowed_words entry (Allowed.create_table) exempts only that
binding; create_widget is still flagged:
  $ merlint --build -r E331 allowed.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✗ Naming Conventions (1 total issues)
    [E331] Redundant Function Prefixes (1 issue)
    Functions prefixed with 'create_', 'make_', 'get_', or 'find_' can often omit
    the prefix when the remaining name is descriptive enough. For example,
    'create_user' can be just 'user', 'make_widget' can be 'widget', 'get_name'
    can be 'name', and 'find_user' can be 'user' (returning option). Keep the
    prefix only when it adds meaningful distinction or when the bare name would be
    ambiguous. In modules, 'Module.create_module' should be 'Module.v'.
    - allowed.ml:2:0: Function 'create_widget' has redundant 'create_' prefix - consider 'widget' instead. Create_ functions can often omit the prefix when the function name alone is descriptive.
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭────────────────────┬───────────────────────────────────╮
  │ Category           │ Issues                            │
  ├────────────────────┼───────────────────────────────────┤
  │ Naming Conventions │ 1 (1 redundant function prefixes) │
  ╰────────────────────┴───────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E331` for the rule's description, hint, and good/bad examples.
  [1]

A declaration is in the parsetree: its name, its kind and where it is are read
from the source itself, so answering this rule needs nothing the compiler ever
wrote. Record the answer with the artefacts present, take every one of them
away, and the answer does not move -- not the findings and not the verdict,
which would report the run incomplete if a rule had wanted a typedtree:

  $ merlint --build -r E331 bad.ml > built.txt
  [1]
  $ merlint --build -r E331 good.ml > built-good.txt
  $ rm -rf _build
  $ find . -name '*.cmt*'
  $ merlint -r E331 bad.ml > unbuilt.txt
  [1]
  $ merlint -r E331 good.ml > unbuilt-good.txt
  $ diff built.txt unbuilt.txt
  $ diff built-good.txt unbuilt-good.txt

The documented meaningful-distinction exception is scoped to sibling value
declarations. The implementation and its public signature preserve the getter
and constructor names; an unrelated nested module cannot excuse a prefix.
These source declarations need no compiler artefacts.

  $ merlint -r E331 good_distinctions.ml good_distinctions.mli
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 2 files
  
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
  $ merlint -r E331 bad_namespace.ml
  Dune root: $TESTCASE_ROOT/
  Running merlint analysis...
  
  Analyzing 1 files
  
  ✓ Code Quality (0 total issues)
  ✓ Code Style (0 total issues)
  ✗ Naming Conventions (1 total issues)
    [E331] Redundant Function Prefixes (1 issue)
    Functions prefixed with 'create_', 'make_', 'get_', or 'find_' can often omit
    the prefix when the remaining name is descriptive enough. For example,
    'create_user' can be just 'user', 'make_widget' can be 'widget', 'get_name'
    can be 'name', and 'find_user' can be 'user' (returning option). Keep the
    prefix only when it adds meaningful distinction or when the bare name would be
    ambiguous. In modules, 'Module.create_module' should be 'Module.v'.
    - bad_namespace.ml:6:0: Function 'get_output' has redundant 'get_' prefix - consider 'output' instead. Get_ functions can often omit the prefix when the function name alone is descriptive.
  ✓ Documentation (0 total issues)
  ✓ Project Structure (0 total issues)
  ✓ Test Quality (0 total issues)
  ✓ Interop Testing (0 total issues)
  ✓ Code Generation (0 total issues)
  
  ╭────────────────────┬───────────────────────────────────╮
  │ Category           │ Issues                            │
  ├────────────────────┼───────────────────────────────────┤
  │ Naming Conventions │ 1 (1 redundant function prefixes) │
  ╰────────────────────┴───────────────────────────────────╯
  
  
  Summary: ✗ 1 total issue (applied 1 rule)
  ✗ Some checks failed. See details above.
    Run `merlint help E331` for the rule's description, hint, and good/bad examples.
  [1]
