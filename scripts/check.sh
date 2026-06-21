#!/usr/bin/env sh
set -eu

printf '%s\n' "Running repository checks..."

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(CDPATH='' cd -- "$script_dir/.." && pwd)

# Keep this as the single verification entry point. Add stack-specific
# checks here over time: tests, linting, formatting, type checks, and builds.
for file in \
  "README.md" \
  "AGENTS.md" \
  "docs/context-map.md" \
  "docs/operating-model.md" \
  "docs/quality-gates.md" \
  "docs/workflows.md" \
  "scripts/bootstrap.sh" \
  "scripts/check.sh" \
  "tasks/TEMPLATE.md"
do
  if [ ! -e "$repo_root/$file" ]; then
    printf '%s\n' "Missing required file: $file" >&2
    exit 1
  fi
done

for script in "$repo_root"/scripts/*.sh
do
  sh -n "$script"
done

printf '%s\n' "Repository structure check passed."
