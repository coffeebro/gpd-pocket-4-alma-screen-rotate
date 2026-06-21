# Operating Model

This repository is structured for short, verifiable agentic work loops.

## Work Types

| Type | Best Agent Mode | Expected Output |
| --- | --- | --- |
| Bug fix | Direct implementation | Patch, regression test, check result |
| Small feature | Direct implementation | Patch, focused tests, docs if needed |
| Ambiguous feature | Plan first | Options, tradeoffs, then implementation |
| Refactor | Plan first | Scope, migration path, verification |
| Review | Review stance | Findings ordered by severity |
| Research | Source-backed summary | Links, implications, recommendation |

## Task Loop

1. Define the smallest useful outcome.
2. Capture assumptions in a task brief.
3. Let the agent inspect local context.
4. Implement in a narrow slice.
5. Run verification.
6. Review the diff.
7. Merge or iterate.

## Task Sizing

Prefer tasks that can be completed and verified in one sitting.
Split work when a task crosses unrelated modules, requires unclear product choices,
or needs more than one verification strategy.

## Human Responsibilities

- Provide product intent and constraints.
- Resolve ambiguous tradeoffs.
- Review behavior that requires taste, policy, or business judgment.

## Agent Responsibilities

- Discover local context before changing files.
- Preserve unrelated work.
- Explain assumptions.
- Keep diffs focused.
- Run checks and report failures clearly.
