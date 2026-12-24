#!/bin/sh
set -eu
test "$#" -eq 1
printf '%s\n' "$1" 'halt' | iris session IRIS -U FHIRDEMO
