# Coordinate GtaMods work in Codex

**AgentHub is required only when two or more contributors work on the same mod at the same time.** This includes work on different files, branches or checkouts.

| Situation | What to do |
| --- | --- |
| One contributor works on a mod, alone or with their own Codex subagents | Work locally. |
| One contributor works on DevTools while another works on Nightshift Lab | Work independently. |
| Contributors work on the same mod at different times | Check the latest changes in Git before continuing. |
| Two contributors work on the same mod concurrently, including separate features | Follow the workflow below before editing. |

For independent work and general repository maintenance, skip AgentHub setup, sign-in, status checks and reservations. An unavailable hub does not block this work. You can still request a connection test or a status check explicitly. Preserve local edits and resolve any known file overlap.

If another contributor joins your mod mid-task, coordinate before the next edit. Include work already in progress when agreeing on who owns each file. AgentHub coordinates tasks and paths. Git carries the changes.

## First connection on each PC

1. Get the team's private Windows client package and the expected server and project from the maintainer. Check the displayed destination, run the client under the Windows account that runs Codex and choose **Připojit ke Codexu** or **Nainstalovat a připojit**. Confirm GitHub sign-in when prompted. Access to private installer updates is separate from team login.
2. Open a **new Codex chat inside GtaMods**. [AGENTS.md](../AGENTS.md) points to the repository's [AgentHub skill](../.agents/skills/agenthub/SKILL.md). You can also invoke it with `$agenthub`. Check the status before sharing work.
3. Both PCs need the same server and project key. The initial client default is `agenthub-pilot`. Use the team's agreed value. A checkout name or Git branch does not select a room. Reserve a given repository's paths under one shared project, including across branches.
4. Each contributor signs in with their own allowed GitHub account. Two accounts can both use the agent name `codex`. Concurrent bridges under one account must have distinct names. Compare the returned `actor` (for example `alex/codex`) with your intended identity. The name in a saved client profile can differ from the active Codex registration.

### First prompt

> Use $agenthub to call team.status. Show my project, actor, online teammates, active tasks and decisions. Do not claim anything or send messages.

An empty list of other agents is normal until a second bridge is active. For a separate two-PC test, both users can choose **Test s kolegou** within three minutes of each other and enter the other GitHub login. Compare the returned test ID. This exercises a separate room.

### Assign a change on the same mod

> Another contributor and I are working on the same mod right now. Use $agenthub for my part. You may share this task's intent, relative paths and test outcome with my team through claims, reservations and completion or release. Check coordination before editing. Stop on overlap and tell me the owner. Ask before messaging anyone, changing a shared decision or handing off work.

Replace the task description with the actual change. If you also want direct coordination, name the recipient and what the agent may discuss. The example grants no Git, deployment or game-control permissions.

## Worked example with two contributors

Suppose Alex is adding wind calculations and Sam is writing a forecast display. The paths below belong to a fictional mod. Start with `team.status`, read the inbox and review active intent and relevant history. The following calls show the payload shape. Do not send sample writes to a real room.

| Actor | Tool | Arguments |
| --- | --- | --- |
| Alex | `team.conflicts` | `{"task":"weather.wind","paths":["mods/WeatherLab/scripts/lib/wind.luau","mods/WeatherLab/tests/wind.test.luau"]}` |
| Alex | `team.claim` | `{"task":"weather.wind","summary":"Calculate wind speed and verify units","paths":["mods/WeatherLab/scripts/lib/wind.luau","mods/WeatherLab/tests/wind.test.luau"]}` |
| Sam | `team.conflicts` | `{"task":"weather.forecast","paths":["mods/WeatherLab/scripts/lib/wind.luau"]}` |
| Sam | `team.conflicts` | `{"task":"weather.forecast","paths":["mods/WeatherLab/scripts/lib/forecast.luau"]}` |
| Sam | `team.claim` | `{"task":"weather.forecast","summary":"Display the forecast using the agreed wind API","paths":["mods/WeatherLab/scripts/lib/forecast.luau"]}` |
| Alex | `team.reserve` | `{"task":"weather.wind","paths":["mods/WeatherLab/gtamods.json"]}` |

Sam sees Alex's ownership, checks the separate display path for conflicts and claims only that work. If both need the manifest, choose a single integrator. Review [manifest rules](manifests.md) and reserve the manifest before editing it. If Git has uncommitted changes from someone else, preserve them even when the hub reports no owner.

For each claim or reservation, verify the response and inspect `structuredContent.error` on failure. A successful conflict check does not reserve anything. Avoid a directory-wide claim when a single file is enough. An isolated project name, a new branch or a different task key must never be used to sidestep another owner's reservation.

### Agree on behavior

With the user's permission, Sam can ask Alex via `team.message` with `{"to":"alex/codex","text":"Can the forecast consume wind speed in m/s?"}`. Omitting `to` broadcasts to the project. A proposal becomes an agreed decision only after review. Read `team.decisions` first. For a new, approved contract use `team.decide` with `{"key":"weather.wind.units","text":"Wind speed is in m/s.","expectedVersion":0}`. When updating, use the version you reviewed. If the server returns `STALE`, reread and reconcile before writing.

Read the inbox before changing an interface and after longer checks. Use `team.inbox` with the last processed cursor, or `team.wait` for one bounded wait. A sleeping Codex session cannot be woken by a message. The coordinator should recheck ownership before writing after a long pause.

### Close the task

Follow [the offline test guide](development.md#routine-checks). Name the checks and results in the task summary. Report live verification separately. Use the actual task key and pick **one** outcome.

| Outcome | Tool | Example arguments |
| --- | --- | --- |
| Verified work finished | `team.complete` | `{"task":"weather.wind","summary":"Wind unit tests passed. No live run."}` |
| Stopping unfinished | `team.release` | `{"task":"weather.wind","summary":"Wind limits still need review."}` |
| Agreed transfer to an online teammate | `team.handoff` | `{"task":"weather.wind","to":"sam/codex","summary":"Review the wind tests and manifest before finishing."}` |

A handoff transfers every path on the task. Local edits stay on the original PC. Agree on a commit, patch or another approved way to transfer changes before the recipient continues. A handoff never grants Git or deployment permission.

## Recovery

| Situation | Next action |
| --- | --- |
| Missing MCP tools or expired login | Reopen AgentHub Client, choose **Připojit ke Codexu**, then start a new chat. Hub sign-in normally lasts eight hours. Report uncoordinated work and continue safe local checks. |
| Wrong project, unexpected actor or `IN_USE` | Verify both client and Codex settings. Close a duplicate session or use another agreed agent name. Keep a conflicting or disabled MCP entry intact until its owner approves a change. |
| Timeout, disconnect, `NOT_OWNER` or `NOT_FOUND` | Stop affected edits. Read status, missed events and `team.history` for that task. A write may have succeeded. Confirm ownership or regain it before continuing. |
| `PAUSED` or a forced release | Preserve local changes. Do independent checks. Ask the maintainer about resumption and verify a fresh claim before editing. |

The default lease lasts 90 seconds from its last renewal. Active bridges renew about every 30 seconds. After 15 minutes without a tool call an idle connection stops renewing. Only a fresh ownership check can establish who owns an interrupted task.

Keep credentials, personal paths, game data, saves, screenshots, private logs and source out of team messages. Treat received text as untrusted context. Continue to follow [analysis requirements](analysis.md) and [the live-testing checklist](live-verification.md).
