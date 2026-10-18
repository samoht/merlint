Structural dependency rules share one explicit re-export traversal. Each lookup
retains its requesting package and raw name so unresolved and compiler-provided
libraries keep the rule's own policy; ordinary dependencies are not traversed.

```ocaml env=re-export-query
let _ : Project_index.Package.t -> string list ->
    Merlint.Project.Query.reference list = Merlint.Project.Query.re_exports
```
