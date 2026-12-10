# Stacked PRs and restacking after a squash merge

PRs are merged into `main` via **Squash and Merge** (required by `release-please` so each PR title becomes a single commit on `main`).
When a parent branch `A` is squash-merged, its squashed commit arrives on `main` with a brand new SHA. Stacked child branches (`main` ← `A` ← `B` ← `C`) still contain the original un-squashed commits of `A`. A standard merge or naive rebase replays those commits and triggers false conflicts.

**Procedure to update stacked branches after parent merge:**

1. **One-time Git setup:**
   ```bash
   git config --global rebase.updateRefs true
   ```
   Keep "Automatically delete head branches" enabled on GitHub so merged parent branches trigger automatic retargeting of child PRs to `main`.

2. **Rebase child branch using `--onto`:**
   ```bash
   git fetch origin
   git rebase --onto origin/main <old-parent-tip-or-branch> <child-branch>
   ```
   - For a single child `feat/302-xxx` previously based on `feat/301-xxx`:
     ```bash
     git checkout feat/302-xxx
     git rebase --onto origin/main <old-tip-of-301> feat/302-xxx
     ```
   - For a multi-level stack (`main` ← `A` ← `B` ← `C`), checkout the **top** of the stack (`C`) with `rebase.updateRefs true`:
     ```bash
     git switch feat/303-xxx
     git rebase --onto origin/main <old-tip-of-301>
     ```
     `--update-refs` automatically moves intermediate branch refs (`B`) along with `C`.
   - If the local parent branch ref was already deleted, find `<old-parent-tip>` via `git merge-base` or the last commit SHA of the parent branch from its PR.

3. **Verify clean commit log:**
   ```bash
   git log --oneline --graph origin/main..<child-branch>
   ```
   Must display **only** the commits specific to the child branch(es), without replaying squashed parent commits.

4. **Force push with lease:**
   ```bash
   git push --force-with-lease origin <child-branch>
   # If stacked branches were updated via updateRefs:
   git push --force-with-lease origin feat/302-xxx feat/303-xxx
   ```

5. **Merge order:**
   Always merge in topological order (parent first, child next), one PR at a time. Keep dependency stacks shallow (2-3 levels max). Once a foundation PR is merged, branch new work directly off `main`.
