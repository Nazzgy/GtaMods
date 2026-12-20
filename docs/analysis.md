# Analysis tools for Codex

The [AgentHub workflow](agenthub.md) is required only when multiple contributors work on the same mod at the same time. Skip AgentHub checks when working alone, with your own subagents or on separate mods. The analysis rules below apply in every case.

| Tool | When to use it | Evidence to keep |
| --- | --- | --- |
| **Graphify — required** | Use the Graphify skill or CLI for source relationships in the active checkout before implementation and review. | Relevant callers, consumers and source locations verified against the files |
| **REA — as needed** | Use Reverse Engineer Anything when source alone cannot explain a binary, a crash or a build difference. | Build identity, SHA-256, observation, scope and limitations |

These requirements concern development. Running a packaged mod, invoking the offline test runner and executing CI do not depend on either plugin being installed.

## Graphify workflow

Run from the checkout root. Check the current branch, revision and local edits. Look for `graphify-out/graph.json`. Rebuild or update when the graph is missing or stale, especially after renames or a branch change. The following commands update the local code graph without a hosted model, then trace a build from selection to staging.

```powershell
git status --short --branch
git rev-parse HEAD
graphify update . --no-cluster
if ($LASTEXITCODE -ne 0) { throw 'Graph update failed' }
graphify query "resolve_mod test_mod build_stage receipt new_project" --budget 600
```

Use names relevant to the task. For a change to mod layout, inspect the project resolver, all three templates, generated Markdown links, receipt keys, package policy, deployment, repository checks and CI. Check the paths in the source files and exercise the real CLI. When using the Codex skill, the corresponding operations are `/graphify . --update` and `/graphify query "resolve_mod test_mod"`.

A partial parse or missing edge does not establish that a caller is absent. Some Luau files and templates produce few symbols. Follow `require(...)` calls, `shared.txt` and staging rules directly, then run [the relevant checks](development.md#routine-checks). If Graphify is unavailable, report the gap, restore the local integration when possible and distinguish source-only findings from graph-backed ones. Keep `graphify-out/` local and do not upload private project content.

## When to use REA

For an unexplained ASI load failure, crash or mismatch between a source revision and an installed executable, start with the actual file named by the test run. Record the version, architecture and digest. Compare the staged file against `tested.json` and the installed copy against the intended deployment. A matching filename alone cannot identify a build.

Use the REA skill and the connected tools appropriate to that artifact. For a native binary, check the current session, open the exact target, inspect the relevant metadata or imports and close the target you opened. Prefer static inspection. A live process test or a deployment needs its own task scope. If an analysis times out, preserve the identity evidence and report the unverified part. A source change with passing offline checks does not need a routine REA scan.

Keep graphs, binaries, private logs, captures and dumps out of Git. Record only the conclusions and their limits in the [evidence register](knowledge.md).
