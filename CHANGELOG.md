# Changelog — Shift SDF

All framework changes are recorded here. The framework obeys its own rules: a standard is never edited silently; every change carries a version and a reason.

## 0.2.5 — 2026-12-14

Integrity review of the whole framework: eight independent reviewers (governance · instructions and decisions · gate scripts · checker scripts · profile infrastructure · profile code · standards · templates), every finding reproduced or verified before it was fixed. No gate is dropped. The theme is **gates that passed when they should have failed**, and **two documents saying two different things**.

**Breaking — read before upgrading a project**
- A gate in `SUSPENDED_GATES` or `MANUAL_ONLY_GATES` now needs a `DEC-<AREA>-<NNN>` id in `SUSPENSION_DECISION` / the new `MANUAL_ONLY_DECISION`, or `quality.sh` exits 2. `SUSPENSION_DECISION` no longer defaults to a free-text value.
- `I18N_CLIENT_ENTRIES` and `I18N_EXCLUDE_REGEX` default to empty (they held the reference project's layout); with a locales directory present and no entries the i18n gate exits 2. `i18n-check.cjs` now uses the TypeScript compiler API — pin `typescript` 5.x (7.x has no JS API).
- Milestone gates in `PROJECT-BASELINE.md §13` are renamed `HG-M-01..06`; `HG-E-01..06` keep only their engineering meaning (§8 of the engineering instructions).
- Error statuses in the profile: `VALIDATION` 400 → **422**, `BUSINESS_RULE` 422 → **409**; a record that does not exist or is outside the caller's scope → **404 `ERR-SYS-VAL-005`** with an identical body.
- Profile nginx now runs unprivileged on **8080** (was 80). A local `.env` with `INTEGRATION_API_BASE_URL=http://nginx` must become `http://nginx:8080`. Production builds read `PROD_ENV_FILE` (default `.env.production`) and require `CSP_API_ORIGIN`, `VITE_API_BASE_URL`, `MAIL_HOST`, `MAIL_PORT`; run `make prod-preflight`.
- Protected paths now include `scripts/quality.sh`, `scripts/hooks/**`, `scripts/config/shift.env`, `scripts/config/protected-paths.txt`, `.github/workflows/**`, `CONSTITUTION.md`, `CLAUDE*.md`, every `docs/03-development/*.md` and `**/global-navigation-map.md` — changing them needs a CR or decision reference.

**Scripts — fail-open gates closed**
- `secret-scan.sh`: `--history` passed every SHA as an argument and reported "clean" on any repo past ~780 commits (Windows) — it now streams `git log -p`, and any git error is a failure. New `--range <revs>` mode. Staged mode is NUL-safe (`:(literal)`), includes renames (`ACMRT`), runs from the repo root, and ignores environment overrides of the exclude globs. New patterns: OpenAI/Anthropic keys, `github_pat_`, `glpat-`, Stripe, Slack webhooks, credentialed URLs, env-style `NAME=value` secret assignments (line start, no spaces — code constants such as `const API_KEY = process.env.API_KEY` are not flagged), YAML `password:`; any `.env*` except `.env.example` is blocked; provider patterns now also run on Markdown.
- `hooks/pre-push` scans the **pushed commit range** from Git's stdin (it scanned the working tree, so a secret added then removed was pushed). `hooks/pre-commit`: file names are passed as arguments, not spliced into `sh -lc` (command injection), NUL-safe, renames included.
- `protected-paths-check.sh`: renaming a protected file bypassed the check — now `--no-renames`; the glob converter understands `**`.
- `quality.sh` / `sync-check.sh`: the one-run lock lived in `$ROOT/.git/…`, which is a file in a linked worktree, so the lock never held and the run still printed green — now `git rev-parse --absolute-git-dir`, and a failed claim is red. `QG_JOIN` is honoured by `_shard_of` (coverage can no longer be sharded away from tests); `GATE_SHARDS` rejects duplicate gates, empty jobs and invalid job names; `printf | grep -q` SIGPIPE races replaced by here-strings; the container-running check used a form that always returns 0; the environment can no longer re-activate suspended gates in shard mode; manual-only gates are announced in every run.
- `arch-check.sh`: RS-017 passed `-E` and `-P` together — grep refused, the error was swallowed, and the check could never fail. Checks whose directory is missing now print N/A instead of ✓; CS-027 no longer hides `env()` on lines containing a URL; RS-021/022 catch `leftJoin`/`->on()`/double quotes; CS-021 catches float parameters and properties; the modules path derives from `MODULES_NAMESPACE`; bash ≥ 4 and `grep -P` are required (exit 2 otherwise).
- `agent-worktree.sh drop ../<repo>` resolved to the main checkout and deleted its `.env` before failing — names are validated, the target must be a listed linked worktree, and nothing is deleted before the checks pass.
- `coverage-check.php`: an empty Clover report passed — now red. `scenario-check.sh`, `route-check.sh`, `module-digest.sh`, `scaffold-slice.sh`, `decision-sweep.sh`, `stamp-commit.sh`: unquoted paths, missing-argument crashes, unvalidated names, silent N/A, PHPUnit `@covers` collisions, hard-coded paths and prefixes.

**Governance**
- `HG-*` families separated: `HG-I` (execution), `HG-E` (engineering), `HG-M` (project milestones); the Constitution's `HG-01..08` are now `HG-I-01..08` with the same meanings as README and execution §12.
- One source-of-truth order (Constitution §3, instantiated in Baseline §11); execution §3 had ranked the standards layer above owner decisions.
- Direct push to `main`: never, even with approval — `HG-I-07` is deploy · CI change · secrets management. Delegation never bypasses an `HG-I` gate (the Constitution had a named-exception clause).
- `MANUAL_ONLY_GATES` documented as a suspended gate (execution §9.1, `automation-strategy.md`). Execution §9.4(1) and the Constitution's start list still described `push: main` — aligned with §9.5. Track parts `-pN` are branches merged by the integration owner, not PRs to main.
- Decisions: statuses `مرفوض` and `معلَّق` added; a decision-request id is reserved at drafting and reused at resolution; one relation vocabulary; every status mapped to build / blocked / out of scope in the engineering-impact view; the index is regenerated in place, never deleted.
- `identifier-scheme-template.md` registers every family in use (`HG-M`, `AC-US`, `GF`, `EVENT`, `NOTIF`, `PERM-<CODE>-<ACTION>-<RESOURCE>`, `PM` per row, `RT`, `TM`, `NFR`, `SEC`, `R`, `L`, …); error categories `VAL·BIZ·AUZ·SYS·INT`; "first merged to main keeps the number".
- Constitution 1.4: version table (§17), gate categories "in the order `quality.sh` defines", reference-project specifics labelled as examples. README: principle ↔ article mapping, no hard-coded gate count, CI row and §8 describe hooks + PR CI + nightly + manual run, broken §9.12 links, lesson range L-063.
- Checklists: slice closure gains the CI-duration re-measure item that L-057/L-063 cite as their enforcement; module closure gains the closure audit / verdict / `DEC-CLOSE`; phase closure the governance-debt register; release-to-staging a manual run on the current main head and security headers (HSTS, CSP, ASVS level); project start the i18n and suspension-decision settings.

**Standards**
- New `standards/data-dictionary.md` (`DD-001..027`): the `DD-*` rules — including the five sensitivity levels behind SEC-001, API-013, EVT-006, NTF-008 — were cited everywhere and defined nowhere.
- Error contract: `ERR-SYS-VAL-005` (404, not found or out of scope); `BUSINESS_RULE` 409 by default; AUTHZ-011, CS-018, TST-011 aligned; 429 carries `Retry-After`.
- Response language follows I18N-012 (API-033 still mandated `Accept-Language`); machine translation is a project decision consistent with EP-L10N-002.
- Security: AUTH-008 per NIST SP 800-63B with throttling and lockout per account and IP; new AUTH-019 (token storage in the browser); SEC-014 mapped to OWASP Top 10:2021 and ASVS, HSTS and an enforced CSP before production; file uploads verified by content, re-encoded, scanned, stored under server-generated keys, authorised before any signed URL, served from an isolated origin; audit covers authentication events and audit-log reads, and retention changes need a decision.
- Contracts: idempotency keys scoped to `(actor_id, route, key)` with a fingerprint; event envelope gains `actor_id`/`actor_type`; at-least-once requires a transactional outbox; OTP excluded from the default notification retry; `trace_id` is the single correlation name; cross-module contracts live only in `Shared/Contracts`; reference-project choices (mobile+OTP login, unprefixed reference tables, admin prototype) turned into project decisions.

**Templates**
- The tracker's first version row failed TRK-02 on every new project — rewritten, and the TRK-02 / `__COMMIT__` conventions documented.
- `traceability-matrix.md` is now actually gated by the development-readiness gate, and its columns have upstream sources (story sources, TS references, AC-SCR → TS, audit).
- Gates no longer require inputs that do not exist yet; templates and their gates agree on screen states, scenario columns and story fields; `GF-` finding ids; `CONDITIONAL_REVIEW` vocabulary; Phase 0 yaml uses `document_version:` so DOC-VER(d) sees it; the copy step strips the framework front matter.
- New: `templates/module/event-contracts.md`, `templates/module/notification-contracts.md`, `templates/design/global-navigation-map.md` (the format `route-check.sh` parses).

**Profile `laravel-react`**
- Production nginx and web could not start (`cap_drop: ALL` with a root master) — now `nginx-unprivileged` on 8080. php/queue/scheduler sat only on an internal network and could not reach managed MySQL/Redis/SMTP — `egress` network added. `.dockerignore` matched only the root, so `backend/.env` and keys were baked into images — `**/` patterns. Production `${VAR:?}` guards passed on the template's public dummy `APP_KEY` — explicit production env file plus `make prod-preflight`.
- Static-asset locations dropped every security header and the CSP (stored-XSS path for SVG); dev ports bound to `127.0.0.1`; `X-Forwarded-Proto` trusted only from peers in `snippets/trusted-proxies.conf` (default: loopback + Docker range — add the load balancer's range per deployment); Makefile and scripts agree on the Compose project name; `ci.yml` gets `permissions: contents: read`, a secret scan of the PR range, and actions pinned by commit SHA (closes the 0.2.3 open debt).
- Backend: Laravel turns authorization denials into `AccessDeniedHttpException` before render callbacks, so every `authorize()` came out as a SYSTEM 500-class error with an error log — now `AUZ` 403 / 404; `HttpResponseException` no longer becomes 500; an API call without `Accept: application/json` no longer crashes on `route('login')`; `AssignTraceId` prepended; the OpenAPI error schema matches the real envelope; a contract test pins the statuses. Frontend: empty 2xx bodies, `directUpload` exceptions, `useCountdown` after a target change, `vite/client` types, test discovery in `src/modules/**`.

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
