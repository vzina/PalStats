# Issue tracker: GitHub

这个 repo 的 issues 和 specs 存放在 GitHub issues 中。所有操作都使用 `gh` CLI。

## Conventions（约定）

- **Create an issue（创建）**: `gh issue create --title "..." --body "..."`。多行 body 用 heredoc。
- **Read an issue（读取）**: `gh issue view <number> --json number,title,body,labels,comments`。
- **List issues（列出）**: `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'`，按需加 `--label` 与 `--state` filters。
- **Make an issue a sub-issue of a parent（设为子 issue）**: `gh issue create --parent <parent> ...`，或事后 `gh issue edit <parent> --add-sub-issue <child>`（`gh` 2.94+）。旧版 `gh`：`gh api --method POST repos/<owner>/<repo>/issues/<parent>/sub_issues -F sub_issue_id=<child-db-id>`（database id，同下文 **Blocking**）。没有 sub-issues 时，把 `Part of #<parent>` 放在 child body 顶部。
- **Blocking（阻塞）**: GitHub 的 **native issue dependencies（原生 issue 依赖）**——规范的、UI 可见的表示。用 `gh issue create --blocked-by <n>,<n> ...` 或 `gh issue edit <child> --add-blocked-by <blocker>` 添加 edge（`gh` 2.94+）。旧版 `gh`：`gh api --method POST repos/<owner>/<repo>/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`，其中 `<blocker-db-id>` 是 blocker 的数字 **database id**（`gh api repos/<owner>/<repo>/issues/<n> --jq .id`，_不是_ `#number` 或 `node_id`）。没有 dependencies 时，退回把 `Blocked by: #<n>, #<n>` 写在 child body 顶部。所有 blocker 都关闭后 ticket 即为 unblocked（解除阻塞）。
- **Count open blockers（数开放阻塞数）**: `gh api repos/<owner>/<repo>/issues/<n> --jq .issue_dependencies_summary.blocked_by`（只数 open blockers；0 表示可开工）。`gh issue view <n> --json blockedBy` 会连 closed blockers 一起列出,所以要过滤：`--jq '[.blockedBy.nodes[] | select(.state == "OPEN")] | length'`。
- **Comment on an issue（评论）**: `gh issue comment <number> --body "..."`
- **Apply / remove labels（加/删标签）**: `gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **Close（关闭）**: 先用 `gh issue comment <number> --body "..."` 发布说明，再 `gh issue close <number>`。对已关闭的 issue，`gh issue close --comment` 会丢掉评论却仍以 0 退出。

从 `git remote -v` 推断 repo；在 clone 内运行时 `gh` 会自动处理。

只把 issues 提到用户自己的 repo 里。绝不往 `mattpocock/skills`（这些 skills 的来源 repo）提 issue,除非用户拥有它。在 fork 中 `gh` 可能默认指向上游父 repo,所以 session 里第一次 `gh issue create` 之前用 `gh repo view --json nameWithOwner` 检查目标;若不是用户的 repo,向用户确认。

## Pull requests as a triage surface（把 PR 作为 triage 面）

**PRs as a request surface: no.** _（如果本 repo 把外部 PR 当作 feature requests,设为 `yes`；`/triage` 读这个 flag。）_

设为 `yes` 时，PRs 走与 issues 相同的 labels 和 states，用 `gh pr` 的对应命令：

- **Read a PR（读 PR）**: `gh pr view <number>`,再 `gh pr view <number> --comments`（非 TTY 下 `--comments` 只打印评论、不含 body），diff 用 `gh pr diff <number>`。
- **List external PRs for triage（列外部 PR）**: `gh api --paginate 'repos/{owner}/{repo}/pulls?state=open' --jq '.[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR") | not) | {number, title, author: .user.login, author_association, labels: [.labels[].name]}'`。
- **Comment / label / close（评论/标签/关闭）**: `gh pr comment`、`gh pr edit --add-label`/`--remove-label`、`gh pr close`。

GitHub 上 issues 和 PRs 共享同一个编号空间，所以裸 `#42` 可能是两者之一：先用 `gh pr view 42` 解析，失败再回退 `gh issue view 42`。

## When a skill says "publish to the issue tracker"（发布到 tracker 时）

创建一个 GitHub issue。

## When a skill says "fetch the relevant ticket"（拉取相关 ticket 时）

按上文 **Read an issue** 读取。

## Wayfinding operations（wayfinder 操作）

供 `/wayfinder` 使用。**map（地图）** 是单个 issue，其 **child（子）issues** 是 tickets。

- **Map（地图）**: 单个带 `wayfinder:map` label 的 issue，正文保存 Notes / Decisions-so-far / Fog。`gh issue create --label wayfinder:map`。
- **Child ticket（子 ticket）**: 作为 GitHub sub-issue 挂到 map 下的 issue（见 **Make an issue a sub-issue of a parent**）。未启用 sub-issues 时，把 child 加进 map 正文的 task list，并在 child body 顶部写 `Part of #<map>`。Labels：`wayfinder:<type>`（`research`/`prototype`/`grilling`/`task`）。被 claim 后，ticket assign 给 driving dev（驱动开发的 dev）。
- **Blocking（阻塞）**: 见 Conventions 里的 **Blocking**。
- **Frontier query（前沿查询）**: 列出 map 的 open children（`gh issue list --state open`，限定在该 map 的 sub-issues / task list），丢弃带 open blocker（见 **Count open blockers**，或 `Blocked by` 行中有 open issue）或有 assignee 的；按 map 顺序第一个胜出。
- **Claim（认领）**: `gh issue edit <n> --add-assignee @me`——session 的第一次写入。
- **Resolve（解决）**: `gh issue comment <n> --body "<answer>"`，然后 `gh issue close <n>`，最后往 map 的 Decisions-so-far 追加一个 context pointer（摘要 + 链接）。
