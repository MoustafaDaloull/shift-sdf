# Changelog — Shift SDF

All framework changes are recorded here. The framework obeys its own rules: a standard is never edited silently; every change carries a version and a reason.

## 0.2.4 — 2026-12-13

Local first, CI as the final gate — measured on the same second project a month after 0.2.3 (a 5.3-day window, 11,988 billed minutes). 0.2.3 was about how **one** run is spread; this release is about **how many** runs happen. **The saving comes from fewer runs, not shorter ones** — the run itself has grown, and its timeout was raised, not cut. No gate is dropped and no required check is filtered out.

Where the minutes went before: re-checking the main branch after every merge **24%**, failed runs **18%**, runs cancelled by a newer push after they had already been billed **11%**, stacked pull requests **6%** — more than half of all minutes added no new verdict on code entering the main branch.

**Governance**
- `governance/execution-instructions.md` 0.2.3 — **new §9.5**: six levels from the edit to the release (edit · commit hook · full local gate for the change path · pre-push hook · CI on the merge candidate · nightly and manual on the main branch), and four binding standards. (1) The full local gate for the change path runs before a pull request to the main branch is opened. (2) Push once after green; no empty commit to re-run CI — a transient failure is re-run with `gh run rerun <id> --failed`. (3) The main branch is **not** re-checked after every merge: `push: main` is replaced by a full nightly run and a manual run before each release, **only with three conditions together** — strict required checks (so the merge commit's tree is the tree the pull request checked), a full (not thinned) nightly run, and its result read daily by run number; missing any one of them, the push trigger stays. (4) Stacked pull requests run no CI until retargeted to the main branch — and retargeting alone does not fire `pull_request` (`edited` is not a default type): a push or close-and-reopen does. §9.2 gains the `pre-push` row and CI "on pull requests, and nightly on main"; §14 gains the no-empty-commit rule.
- `governance/PROJECT-CONSTITUTION.md` 1.3 — §6(5) lists the pre-push hook and the nightly run; **new principle 12**; three rows in the measured-lessons table.

**Scripts**
- New `scripts/hooks/pre-push` — level 2b: `secret-scan.sh --all` in seconds with no database, then a reminder to run the full local gate before opening a pull request. Not bypassable.

**Profile**
- `profiles/laravel-react/.github/workflows/ci.yml` — `push: main` replaced by `schedule` (02:17 UTC; minute 17 avoids the top-of-hour queue) with the three conditions written beside it and the instruction to restore the push trigger if any is missing; `FULL_SUITE` names `schedule` explicitly; the stacked-PR retarget behaviour is documented at the trigger.
- `profiles/laravel-react/Makefile` — `make hooks` installs all three hooks.

**Checklists** — `project-start.md`: the first green run on main is a manual dispatch, plus an item for the three hooks, the nightly schedule and who reads it; `phase-closure.md`: the green run on main is the latest nightly or a manual run on the current head.

**Lessons** — new section **ي**: `L-060` (re-checking main after merge adds no verdict under strict protection — 24%), `L-061` (stacked PRs are checked twice, and retargeting alone fires nothing — 6%), `L-062` (failed and cancelled runs are the most expensive minutes — 29%), `L-063` (the timeout is re-measured: 30 → 60 minutes as the test gate reached ~1,350 s and the whole gate 26–29 minutes; a timeout fails the job and its verdict jobs with no failing check line).

## 0.2.3 — 2026-10-28

CI efficiency, measured on the second project running this framework. Every change here is about **how often a thing is checked and how the work is spread** — not about what is checked. No gate is dropped, no required check is filtered out, and the deliberate-break rule (§9.3) is untouched.

**Governance**
- `governance/execution-instructions.md` 0.2.2 — **new §9.4**, four binding standards. (1) **One trigger per change**: `on:` stays on `pull_request` and the push to the main branch; branch-pattern pushes are never added beside `pull_request`, because `github.ref` differs between the two events (`refs/heads/<branch>` vs `refs/pull/N/merge`) so their concurrency groups never cancel each other and the run happens twice. Measured over 200 runs on the second project: 84 of 116 (workflow x commit) pairs ran twice, 1,221 of 3,059 runner-minutes (40%) duplicated. (2) **Shard by measurement, not by category**: a matrix costs the time of its *longest* job, so the measured biggest gate is given a job of its own, assigned in `GATE_SHARDS` and derived by the workflow — never a second list in YAML. The joining job still requires every job, and `skipped`/`cancelled` are as red as `failure`. (3) **Timeout at least twice the measured time, re-measured at each slice closure**: the second project sat at 30 minutes while its gate had grown to 26:10. (4) **Thinning the sequence for a purely descriptive change needs both conditions**: the classification lives in the gate script's registry with a row lacking one exiting 2 in every mode and an unknown path always counting as code, **and** the claim "no heavy gate reads a descriptive file" is proven by searching the code. That claim was false on the second project: the approved permission matrix is read by a parity test inside the test gate, so editing the matrix alone would have skipped the only guard on it.
- `governance/PROJECT-CONSTITUTION.md` 1.2 — §6 gains principles 9 and 10 (efficiency is never bought with a check; thinning has two conditions); four new rows in the measured-lessons table.

**Scripts**
- `scripts/quality.sh` — a gate's CI job is now declared in configuration and resolved by the script (`_shard_of`), instead of every gate being hardcoded to `core`. The matrix machinery existed since 0.2.0 and was unused. `GATE_SHARDS` empty — the default — is byte-identical to the previous behaviour: `--list-shards` still prints `["core"]`. An unknown gate id, a missing colon, or an attempt to assign `sync` exits 2, so a typo can never read as a split that did not happen.
- `scripts/config/shift.env` — `GATE_SHARDS`, empty by default, with the measurement rule for choosing a split.

**Profile**
- `profiles/laravel-react/.github/workflows/ci.yml` — `persist-credentials: false` on **both** checkouts (it had none); the `[main]`-only trigger and the 30-minute timeout keep their rationale and gain the measurements that now back them; the matrix comment records that it branches through `GATE_SHARDS` without touching the workflow.

**Lessons** — new section **ط**: `L-055` (two triggers on one change), `L-056` (a matrix costs its longest job), `L-057` (a timeout computed on a stale measurement), `L-058` (the token stays in `.git/config` unless told otherwise), `L-059` ("no check reads a descriptive file" is verified, not assumed).

**Open debt** — the profile's workflow still pins actions by tag (`@v4`, `@v3`, `@v7`), not by commit SHA. A tag is mutable: whoever controls it controls what runs in CI. The second project pins every action by SHA. Raised here, not changed, because it needs a deliberate resolve-and-verify pass over each action.

## 0.2.2 — 2026-10-28

Agent context economy, measured on a second project running this framework.

**Governance**
- `governance/execution-instructions.md` 0.2.1 — **new §8.6**. (a) An agent is assigned a **track**, not a task: a subagent is an independent conversation that loads its whole context at startup and shares nothing with its siblings, so the unit of assignment is a full module slice it lives with until closure, the size cap belongs to the **pull request** and not to the agent, shared files / integration / decisions / `HG-I-*` gates and anything finishing in under ~10 turns stay with the integration owner in the parent session, and a broad **read** agent is the exception — judged by the context it keeps out. The worktree limit N is unchanged. Measured: 174 subagents over seven days, median 0.84 MB, 55% under 1 MB, against parent sessions averaging 48.6 MB — more than half of the week's agents did less work than their own startup cost. (b) **Context handover before clearing**: a summary printed in the conversation is erased with it, so the order is three steps — request it, write it somewhere durable, then clear and point the next session at the file. Defines what it carries (the §17 closing-report lines plus pending approvals, branch heads and open PR numbers), where each kind belongs, when clearing pays off and when it does not, and that the agent prepares the file and names its path but never clears on its own.
- `governance/PROJECT-CONSTITUTION.md` 1.1 — §10(8) assignment by track, not by task; §13(7) context is not cleared before it is written; two new rows in the measured-lessons table.

**Lessons** — `L-053` (agent assigned to a track, not a task) and `L-054` (a handover summary printed in the conversation is erased with it).

**Checklists** — `slice-closure.md` 0.2.1 gains the handover-file item for a session about to be closed or cleared.

## 0.2.1 — 2026-10-12

- `README.md §9` is now the **end-to-end execution guide**: a stage map (0–11) with exit gates, the steps of every stage from the foundational discovery to UAT, handover and project closure, the three loops that run inside every stage (decision closing, change request, report-and-stop), the roles per stage, and a measured timeline example from the reference project. Stage §9.2 absorbs the former "how a new project starts" list.

## 0.2.0 — 2026-10-12

Updated from the reference project's experience between the first extraction (2026-10-01, CR-362) and 2026-10-12 (CR-428): the English-language programme, the SEO programme, the Phase 1B readiness review, the QA-report programme with its comprehensive re-check, the parallel-limit raise, the CI mirror, and the opening of a second project from the framework.

**Governance**
- `governance/PROJECT-CONSTITUTION.md` — the constitution: the rules that do not change from project to project (ten articles, roles and authority, source-of-truth ladder, lifecycle, method, gate principles, human decision gates, Git and parallelism, records and numbering, environment, the agent and its memory, measured lessons, start list, per-project adaptation table). Installed as `CONSTITUTION.md`; every `CLAUDE.md` rule traces to an article.
- `governance/execution-instructions.md` 0.2.0 — §8.4 worktree limit raised only by a recorded decision backed by a capacity measurement and proven by a deliberate breach; **new §8.5** multi-cycle programmes; §9.1 `GATE-I18N` row; §14 number reservation between concurrent sessions, date from the machine clock, post-merge steps; §16 warnings 9–12; §17 report lines for delegated decisions and the resume point, explicit continuation mandate, declared slips, subagent WIP preservation.

**Standards**
- New `standards/internationalization-standard.md` (`I18N-*`) and `standards/seo-public-visibility-standard.md` (`SEO-*`) — wave 3, applied by project scope and declared `N/A` out loud otherwise.
- `coding-standards.md` 0.2.0 — `CS-052` displayed text is not data, `CS-053` no technical token in a user message, `CS-054` translated validation attribute names.
- `automation-strategy.md` 0.2.0 — `AS-037` translation gate, `AS-062` Docker Hub mirror in CI.

**Templates**
- New `templates/discovery/discovery-brief-template.md` — the foundational discovery brief for a project that starts from raw documents (source inventory, conflict and gap registers, questions with options and a recommendation, specification-readiness verdict).
- New `templates/programmes/` — `phase-readiness-review.md`, `qa-report-programme.md` (including the QA-report and per-module acceptance-workbook column schemas and the three-lane comprehensive re-check), `i18n-programme.md`, with a README of shared programme rules.
- `templates/implementation/definition-of-done.md` — suspended test writing becomes measured debt accepted by decision at its size; money slices are named exceptions.

**Scripts**
- New `GATE-I18N` stage (`scripts/i18n/i18n-check.cjs` · `refresh-baseline.sh` · `literals.baseline.json`), configured in `shift.env` (`I18N_*`), `auto` mode declares N/A out loud for single-language projects.
- `agent-worktree.sh` — terminates an env file before appending (an unterminated last line glued `PORT_SLOT` onto it and every tree got slot 1); limit message names the config variable and the measurement rule.
- `scenario-check.sh` — scenario IDs wrapped in backticks in table rows are read (two whole packages had been read as undefined).
- `shift.env` — `MAX_EXTRA_WORKTREES` documented with the measurement rule.

**Profile `laravel-react`** 0.2.0 — CI pulls Docker Hub images through `mirror.gcr.io` in both the daemon and BuildKit (two runs had died before any gate on an anonymous-pull rate limit); `@formatjs/icu-messageformat-parser` dev dependency for the translation gate; README §4A (second language) and §4B; new `docs/local-setup-without-docker.md`.

**Lessons** — L-036..L-052: capacity-measured worktree limit, unterminated env file, backticked IDs, infrastructure failure before the first gate, split sentences, `Accept-Language`, text as data, duplicate fields, the primary page never waits, the literal snapshot as protection without tests, subagents widening permissions, number reservation, date from the clock, demo-only seeds, the comprehensive re-check, ceilings on every activation path, retired audit types.

**Checklists** — new `release-to-staging.md`; `project-start.md` gains §0 discovery, the constitution, language/visibility and worktree-limit decisions, agent memory; `slice-closure.md` gains delegated decisions, dates and numbers, retired types and real seeds, and two report lines.

## 0.1.0 — 2026-10-01

- First extraction from the reference project (sanam-al-ezz): governance instructions for the three phases, baseline template, decision-log and change-request templates, 14 engineering standards, architecture and ADR templates, module documentation package, 14 documentation quality gates, implementation-planning templates, quality-gate scripts with a config layer, the `laravel-react` stack profile, 35 numbered lessons, and four checklists.
- Project-specific content (modules, numbered decisions, measured figures) was deliberately not carried over.
