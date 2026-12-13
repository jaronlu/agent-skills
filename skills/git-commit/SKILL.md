---
name: git-commit
description: Draft repository-aware Conventional Commit messages in English or Chinese, or create atomic Git commits from staged or selected working-tree changes (提交, commit message, 提交信息, 原子提交).
---

# Git Commit

## 1. Check repository rules

Before drafting in either mode, check the repo's commit rules in one command instead of reading files one by one. Use any commit guidance already loaded in context. In the same command, search `AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, and `.github/` for commit guidance when they are not loaded, and check whether `commitlint.config.*`, `.commitlintrc*`, or the `package.json` commitlint key exists. Hooks run at commit time, so do not read hook settings in advance. If an enforceable rule conflicts with the format or grouping below, stop and report the rule, its file, and the conflict.

## 2. Choose the mode and changes

- **Draft**: Use the staged diff if present. Otherwise, review unstaged and untracked changes. Say which changes informed the draft. Leave Git state unchanged.
- **Commit**: Use this mode when the user asks you to commit. Before changing the index, run `git rev-parse --git-path <name>` for `MERGE_HEAD`, `REBASE_HEAD`, `CHERRY_PICK_HEAD`, and `REVERT_HEAD`, and check whether each returned path exists. If any exists, report the operation and stop until the user finishes or aborts it. Read `git status --porcelain=v1` (`X` staged, `Y` unstaged, `??` untracked).
- **Commit selection**: If all changes are staged, use the staged changes in scope. If none are staged, use all eligible changes in scope. If both sets exist, ask one question offering **A** (staged only) or **B** (all eligible in-scope changes, split into atomic commits). List every path B would add beyond A and every path it would exclude.
- **Untracked files**: For either all-in-scope selection, include an untracked file only when an existing scope directory contains it. A scope directory is a top-level directory or package directory that exists in `HEAD`; new subdirectories under it are eligible. Untracked files at the repo root, and files under a new top-level or package directory, are excluded and listed for the user to select. Also exclude scratch or sensitive-looking paths such as `notes*`, draft `*.txt`, `*.log`, `*.tmp`, `.env*`, and `*secret*` unless the user explicitly selects them. Never commit suspected secrets. List every excluded untracked path, both in the A/B question and in the final report.
- **Selection checks**: Preserve unrelated changes. If one file mixes unrelated intents, stop and ask about the file and those intents. If selected content contains a suspected secret, stop and report only the path and key name, with the value omitted.

## 3. Group changes and write messages

- **Group by intent**: Split independently revertible changes by scope. Join scopes with `&` only if the same intent must be reverted together: a caller and its implementation change together, or a shared interface and all of its consumers do. Identical edits across packages can still be independent.
- **Subject**: Use `type(scope): subject` with `feat`, `fix`, `docs`, `refactor`, `test`, `perf`, `style`, or `chore`. A scope is required only when the change belongs to a module, package, or area of the repo; otherwise omit it. A required scope must be an existing name: a top-level directory, a `package.json` name, the last segment of the `go.mod` module path, or the `Cargo.toml` package name. Never invent one. If no existing name fits, stop and report the candidates. Mark a breaking change with `!` before `:` or a `BREAKING CHANGE:` footer.
- **Language source**: Pick the language once per run, in this order, and use the first that applies: (1) the language the user asks for in the current request; (2) a commit language rule written in the project's own guidance (`AGENTS.md`, `CONTRIBUTING.md`, a project-level `CLAUDE.md`); (3) the default in the user's global instructions (such as a user-level `CLAUDE.md`); (4) the language of the repo's recent commit subjects; (5) the language of the request; (6) English. When the language does not come from the current request, say which source decided it before drafting or committing.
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

Write each message to a temp file outside the repo (`<msg-file>`). If commitlint is configured and installed locally, validate the file with `npx --no-install commitlint --edit <msg-file>`. Leave dependencies untouched. If commitlint or a hook rejects the message, stop and report the first failing rule and relevant output with secrets redacted. Leave hooks enabled. Delete the message file once its message is delivered or committed.

## 4. Commit and verify

Stay on the current branch, including the default branch. Branch changes, pushes, amends, rebases, hook bypasses, and signing changes require explicit user instruction.

1. Stage only the intended group. Leave other staged content and unstaged edits untouched, including when splitting staged changes. Record the group's paths and the other staged paths from `git diff --cached --name-only -z`. The staged set must equal the two lists together.
2. If other content is staged, commit through a temporary index so that it stays staged: copy `"$(git rev-parse --absolute-git-dir)/index"` to `"$(git rev-parse --absolute-git-dir)/index-commit-group"`, run `GIT_INDEX_FILE=<tmp> git restore --staged -- <other staged paths>`, and commit with `GIT_INDEX_FILE=<tmp>`. Never use `git commit -- <paths>` or `--only`: they commit working-tree content and include unstaged edits.
3. Commit non-interactively with `git commit -F <msg-file>`, so the committed text is exactly what was validated. Never retype the message in `-m` arguments: shell quoting can change backticks or `$` in the body. Delete the temp index afterwards.
4. Compare `git show --name-only --format= HEAD -z` with the group's recorded paths, and confirm that `git diff --cached --name-only -z` now lists only the other staged paths. On a mismatch, report the difference and stop before the next group. Report each created commit's hash and subject, plus every untracked path left out.
