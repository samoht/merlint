#!/bin/sh
# Dune runs a cram test in the C locale, in which console draws its tables and
# marks in ASCII; a UTF-8 locale draws them as a terminal shows them.
export LC_ALL=C.UTF-8
