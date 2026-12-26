#!/bin/sh
# A linter for the tests of vim-lspkit: reads the file on stdin and prints
# "LINE:COLUMN: CODE message" for each TODO (a warning) and FIXME (an error).
awk '{
  i = index($0, "TODO");  if (i) print NR ":" i ": W100 todo left";
  i = index($0, "FIXME"); if (i) print NR ":" i ": E200 fixme left";
}'
