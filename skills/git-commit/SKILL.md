---
name: git-commit
description: Draft repository-aware Conventional Commit messages in English or Chinese, or create atomic Git commits from staged or selected working-tree changes (提交, commit message, 提交信息, 原子提交).
---

# Git Commit

## 1. Preflight (one call)

Run `sh <skill_dir>/scripts/preflight.sh` from the target repository (read-only). It reports in one call: in-progress Git operations (`MERGE_HEAD`, `REBASE_HEAD`, `CHERRY_PICK_HEAD`, `REVERT_HEAD`), `status --porcelain=v1`, staged and unstaged diffstats, recent commit subjects, existing scope candidates (top-level directories and package names), commitlint config and local install, and commit-guidance excerpts from `AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, and `.github/`. Use commit guidance already loaded in context; read a guidance file only when the excerpt is insufficient. Hooks run at commit time, so do not read hook settings in advance.

- If a special head exists, report the operation and stop until the user finishes or aborts it.
- If an enforceable rule conflicts with the format or grouping below, stop and report the rule, its file, and the conflict.

## 2. Choose the mode and changes

- **Draft**: Use the staged diff if present. Otherwise, review unstaged and untracked changes. Say which changes informed the draft. Leave Git state unchanged.
- **Commit**: Use this mode when the user asks you to commit. Select changes from the preflight status (`X` staged, `Y` unstaged, `??` untracked).
- **Commit selection**: If all changes are staged, use the staged changes in scope. If none are staged, use all eligible changes in scope. If both sets exist, ask one question offering **A** (staged only) or **B** (all eligible in-scope changes, split into atomic commits). List every path B would add beyond A and every path it would exclude.
- **Fast path**: When all eligible changes are already staged and form one intent, skip the A/B question and grouping: write one message and make a single §4 call with no paths.
- **Untracked files**: For either all-in-scope selection, include an untracked file only when an existing scope directory contains it. A scope directory is a top-level directory or package directory that exists in `HEAD`; new subdirectories under it are eligible. Untracked files at the repo root, and files under a new top-level or package directory, are excluded and listed for the user to select. Also exclude scratch or sensitive-looking paths such as `notes*`, draft `*.txt`, `*.log`, `*.tmp`, `.env*`, and `*secret*` unless the user explicitly selects them. Never commit suspected secrets. List every excluded untracked path, both in the A/B question and in the final report.
- **Selection checks**: Preserve unrelated changes. If one file mixes unrelated intents, stop and ask about the file and those intents. If selected content contains a suspected secret, stop and report only the path and key name, with the value omitted.

## 3. Group changes and write messages

- **Group by intent**: Split independently revertible changes by scope. Join scopes with `&` only if the same intent must be reverted together: a caller and its implementation change together, or a shared interface and all of its consumers do. Identical edits across packages can still be independent.
- **Subject**: Use `type(scope): subject` with `feat`, `fix`, `docs`, `refactor`, `test`, `perf`, `style`, or `chore`. A scope is required only when the change belongs to a module, package, or area of the repo; otherwise omit it. A required scope must be an existing name from the preflight scope candidates: a top-level directory, a `package.json` name, the last segment of the `go.mod` module path, or the `Cargo.toml` package name. Never invent one. If no existing name fits, stop and report the candidates. Mark a breaking change with `!` before `:` or a `BREAKING CHANGE:` footer.
- **Language source**: Pick the language once per run, in this order, and use the first that applies: (1) the language the user asks for in the current request; (2) a commit language rule written in the project's own guidance (`AGENTS.md`, `CONTRIBUTING.md`, a project-level `CLAUDE.md`); (3) the default in the user's global instructions (such as a user-level `CLAUDE.md`); (4) the language of the repo's recent commit subjects (from preflight); (5) the language of the request; (6) English. When the language does not come from the current request, say which source decided it before drafting or committing.
- **Language**: Use the chosen language throughout all subjects and bodies. In English, use an imperative verb, skip the trailing period, and aim for at most 50 characters. In Chinese, keep `type`, `scope`, `!`, and format punctuation in ASCII, with a space after `:`. Keep the subject at 25 Chinese characters or fewer, omit terminal `。`, and space Chinese and Latin words. Preserve identifiers, filenames, API names, and type names. Use the request language for replies and questions.
- **Body**: Explain the reason or impact. For multiple details, write one flat line per detail without repeating the subject scope, and never drop the leading dash: every detail line must start with `- ` (a dash and a space), with no grouping or nesting. An `&` message always has one `- scope: desc` line per scope in subject order, and each of those lines also starts with `- `.

```text
feat(auth): add WeChat QR login
fix(api): handle null user response
docs: update authentication guide
feat(api)!: remove legacy authentication
feat(auth): 支持微信扫码登录

feat(common&tool): share retry logic

- common: add retry helper
- tool: reuse the helper
```

Write each message to a temp file outside the repo (`<msg-file>`). If commitlint is configured and installed locally (per preflight), validate the file with `npx --no-install commitlint --edit <msg-file>`. Leave dependencies untouched. If commitlint or a hook rejects the message, stop and report the first failing rule and relevant output with secrets redacted. Leave hooks enabled. The commit script deletes the message file on success; in Draft mode, delete it once the message is delivered.

## 4. Commit and verify (one call per group)

Stay on the current branch, including the default branch. Branch changes, pushes, amends, rebases, hook bypasses, and signing changes require explicit user instruction.

For each group, run `bash <skill_dir>/scripts/commit-group.sh <msg-file> [--staged] [-- <paths>]` from the repo root:

- No paths: commit the staged index as-is (fast path).
- Paths: stage them from the worktree, then commit only their staged content. The script aborts when a path mixes staged and unstaged edits — resolve the mix, or stage the intended content and rerun with `--staged`.
- `--staged`: commit only already-staged content of the paths; use it when splitting staged changes while the worktree holds other edits.

The script preserves other staged content through a temporary index, commits with `git commit -F` so the committed text is exactly what was validated (never retype it in `-m` arguments: shell quoting can change backticks or `$`), keeps hooks enabled, verifies HEAD's paths against the group and the remaining staged paths against the other list, removes the temp index, and on success deletes the message file and prints the commit hash and subject. On any failure or mismatch it stops with the difference and keeps the message file — report it and stop before the next group. Never replace the script with `git commit -- <paths>` or `--only`: they commit working-tree content and include unstaged edits.

Report each created commit's hash and subject, plus every untracked path left out.
