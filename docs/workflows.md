# Agentic Workflows

Use these patterns to keep agent work efficient and auditable.

## Implementation Workflow

Best for scoped fixes and features.

1. Provide a task brief from `tasks/TEMPLATE.md`.
2. Ask the agent to inspect relevant files.
3. Let the agent implement the smallest coherent change.
4. Have the agent run `./scripts/check.sh`.
5. Ask for a summary of changed files and verification.

## Planning Workflow

Best when the path is unclear.

1. Ask for repository inspection first.
2. Request two or three viable approaches.
3. Choose one direction.
4. Convert the choice into an implementation task.

## Review Workflow

Best before merging.

1. Ask the agent to review the diff against the target branch.
2. Require findings first, ordered by severity.
3. Fix high-confidence issues.
4. Re-run verification.

## Research Workflow

Best for unfamiliar dependencies, APIs, or current external facts.

1. Ask for primary sources.
2. Capture version numbers and dates.
3. Convert findings into local docs or implementation constraints.

## Context Refresh Workflow

Run this when the project has drifted.

1. Ask the agent to inspect README, docs, setup scripts, and test commands.
2. Update `docs/context-map.md`.
3. Update `AGENTS.md` with current commands.
4. Run `./scripts/check.sh`.
