type payload = {
  file_licence : string;
  package : string;
  package_licence : string;
}

let identifiers _expr = failwith "TODO: implement E957: SPDX expression"

let pp ppf { file_licence; package; package_licence } =
  Fmt.pf ppf
    "SPDX-License-Identifier: %s is outside the licence of package %s (%s)"
    file_licence package package_licence

let check (_ctx : Context.project) : payload Issue.t list =
  failwith "TODO: implement E957: source licence outside its package's"

let rule =
  Rule.v ~code:"E957" ~title:"Source licence outside its package's licence"
    ~hint:
      "A source file's SPDX-License-Identifier names a licence its opam \
       package's license field does not declare. Either the file carries the \
       wrong header, or the package under-declares its licence: code adapted \
       from another project keeps that project's licence, so declare it on the \
       package (for example \"ISC AND Apache-2.0\") or move the file into a \
       package of its own."
    ~category:Rule.Project_structure ~examples:[] ~pp (Project check)
