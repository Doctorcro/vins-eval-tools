#!/usr/bin/env bash
# Kept so older commands still work. Same as:  setup_run.sh wr NAME [CASE]
exec "$(dirname "$0")/setup_run.sh" wr "$@"
