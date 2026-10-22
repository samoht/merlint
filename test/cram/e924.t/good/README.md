# Foo

## Getting started

Read [the guide](doc/guide.md) and [its usage](doc/guide.md#usage), then
[this section](#getting-started). The decoder is in `lib/foo.ml`, at
`lib/foo.ml:1`, and is called `lib/foo.ml:decode`.

A path outside the tree, `etc/hosts`, a URL, [the site](https://example.org/x.md),
and a command in a fence are not read:

```sh
cat lib/missing.ml
```

## `lib/foo_test.ml`

```ocaml
let () = assert (Foo.decode 1 = 1)
```

A package of this layout keeps `lib/foo_test.ml` beside its decoder.
