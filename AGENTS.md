# Agent Instructions

These instructions apply to all coding agents working in this repository.

## Operating Rules

- Read existing files before editing.
- Prefer the repository's current patterns over introducing new architecture.
- Keep changes scoped to the task.
- Do not overwrite human changes unless explicitly asked.
- Use `rg` or `rg --files` for search when available.
- Update docs when behavior, setup, commands, or workflows change.
- Before finishing, run the most relevant verification command and report the result.

## Project Context

- Start with [README.md](README.md).
- Use [docs/context-map.md](docs/context-map.md) to find important context quickly.
- Use [docs/quality-gates.md](docs/quality-gates.md) as the definition of done.

## Preferred Workflow

For straightforward tasks:

1. Inspect relevant files.
2. Make the smallest coherent change.
3. Run checks.
4. Summarize changed files and verification.

For ambiguous tasks:

1. Inspect the codebase first.
2. State assumptions and tradeoffs.
3. Propose a short plan.
4. Implement after the direction is clear.

For reviews:

1. Lead with defects, regressions, and missing tests.
2. Cite file paths and line numbers.
3. Keep summaries secondary.

## Verification

Default command:

```sh
./scripts/check.sh
```

If this project gains stack-specific commands, list them here:

- Install: `./scripts/bootstrap.sh`
- Test:
- Lint:
- Format:
- Run locally:

## Communication

- Be concise and concrete.
- Mention assumptions.
- Mention commands run and whether they passed.
- If verification cannot be run, explain why.
