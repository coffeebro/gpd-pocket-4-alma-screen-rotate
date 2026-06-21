# Quality Gates

A task is done only when the change is implemented, understandable, and verified.

## Required Before Completion

- The change directly addresses the task brief.
- The diff avoids unrelated refactors.
- New behavior is covered by tests when practical.
- Documentation is updated when commands, behavior, setup, or workflows change.
- `./scripts/check.sh` passes, or the failure is explained.

## Review Checklist

- Correctness: Does the code handle the requested behavior and important edge cases?
- Regression risk: Could existing workflows break?
- Tests: Would a failing implementation be caught?
- Maintainability: Is the implementation consistent with local patterns?
- Security: Are secrets, user data, permissions, and external inputs handled safely?
- Operations: Are setup, deployment, and rollback implications clear?

## Definition Of Done Template

```text
Implemented:
Verified:
Tests added or updated:
Docs updated:
Known limitations:
```
