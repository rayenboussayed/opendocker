# Lessons

Record durable, transferable lessons: mistakes, surprises, environment quirks, root causes, fixes and
rules that prevent repeats. One entry per lesson with date, context, symptom, root cause, fix/prevention
and evidence link. It is not a changelog (what changed), a decision record (why chosen), or a diary.
Append and supersede stale lessons instead of deleting history; keep secrets out.

> Learner-facing eLearning lessons use the LESSON.md format at https://lesson.md/LESSON.md.
> Engineering lessons use the template in `AGENTS.md` under “Lesson entry template”.

## 2026-12-12 - Probe readiness from the client that will use the service

- **When / trigger:** OpenCode could start before the MCP gateway and DinD were actually usable, and a
  `docker info` from the agent timed out even though the DinD container had its own healthcheck.
- **Why it matters:** tool calls fail intermittently, and a container-local healthcheck can be green while
  the client-side path is broken.
- **What to solve:** verify application readiness and the actual client network path before `exec`.
- **Investigation:**
  1. Read `docker-compose.opencode.yml`: `opencode` depended on `mcp-gateway` with `service_started` and
     on `docker` with `service_healthy`.
  2. Probed the gateway: TCP 8080 connected; `GET /mcp` returned 400 (“GET requires an Mcp-Session-Id
     header”); `GET /health` returned 200.
  3. Read the `docker/mcp-gateway` source: `/health` returns 200 only after `reloadConfiguration()` calls
     `SetHealthy()`, and `/health` is excluded from authentication.
  4. Probed DinD from the OpenCode container: `timeout 5 docker info` timed out; TCP 2375 and 2376 also
     timed out. DNS resolved and the `docker-net` route existed, so the daemon/container side was failing.
  5. Chose `docker info` over `docker run` (no side effects) and `/health` over an MCP `initialize`
     (official readiness signal, no session to clean up).
- **Root cause:** `depends_on` only orders startup. The DinD healthcheck runs inside the DinD container, not
  from the OpenCode container, and the gateway had only a container-start dependency.
- **Solution:** the entrypoint now waits for `docker info` over `DOCKER_HOST` and for the gateway's
  `/health` before launching `opencode`, with bounded timeouts and clear failure logs.
- **Verification:** stub tests covered success, timeout, skipped checks and health-URL derivation; the live
  gateway check passed; `shellcheck` and `bash -n` passed. Commit `e1ae7cf`.
- **Prevention:** prefer a service's real readiness signal, and probe from the same namespace and identity
  that will use it.
- **Resources:** https://docs.docker.com/compose/how-tos/startup-order/,
  https://github.com/docker/mcp-gateway (the `examples/health` example and `pkg/gateway/{transport,reload}.go`),
  the `docker-compose-patterns` skill, `docker-compose.opencode.yml`, `entrypoint.sh`.
- **Related / supersedes:** none.

## 2026-12-12 - Verify the skill inventory before writing a routing table

- **Context:** documenting every installed skill in `AGENTS.md`.
- **When / trigger:** the routing table was about to claim it listed all available skills.
- **Why it matters:** a stale or incomplete list sends agents to the wrong skill or makes them think a
  capability is missing.
- **What to solve:** build a complete, accurate inventory from the actual sources, not memory.
- **Investigation:**
  1. Ran `npx skills list -g --json` and extracted the names.
  2. Compared that set with the session's advertised skills.
  3. Found a difference (`mypy` was installed but not in the short session list) and added the session
     built-ins (`opencode`, `report`).
  4. Diffed both directions until there were no missing or extra entries: 49 routed, 49 available.
- **Root cause:** skills come from several sources, and the session advertisement can be partial.
- **Solution:** build the routing table from the CLI inventory plus the session's built-in skills, then add
  short per-section pointers.
- **Verification:** `comm -23` and `comm -13` both returned empty; no duplicate entries.
- **Prevention:** re-run the inventory diff whenever skills are added or removed; never write a “complete”
  list from memory.
- **Resources:** `npx skills list -g --json`, https://www.skills.sh/docs/cli, the session skill list.
- **Related / supersedes:** the MCP tool-path lesson below.

## 2026-12-12 - MCP tool paths are runtime data

- **Context:** documenting how to call Docker MCP gateway tools from Code Mode.
- **When / trigger:** the same namespace printed some tools as `tools["docker-gateway"].name` and others
  as `tools["docker-gateway"]["server__tool"]`.
- **Why it matters:** a normalized or guessed path fails with “tool not found”, wasting a round trip and
  hiding whether the tool exists at all.
- **What to solve:** teach agents to discover and copy the exact path instead of constructing it.
- **Investigation:**
  1. Called `search({ namespace: "docker-gateway" })` and inspected the returned `path` values.
  2. Saw both dot and bracket notation in the same namespace.
  3. Compared the paths with the tool names: the `__` separator and hyphens are part of the runtime name.
  4. Confirmed the corresponding signatures and descriptions before documenting an example.
- **Root cause:** the property chain depends on the characters in the tool name; the catalog is runtime
  data, not a fixed naming convention an agent can reconstruct.
- **Solution:** document “search, read the signature, copy the exact path”, with real dot and bracket
  examples and an explicit rule never to normalize `__`, hyphens or notation.
- **Verification:** both documented example paths came directly from live `search` results.
- **Prevention:** re-search after gateway or catalog updates; treat tool names like external identifiers.
- **Resources:** the live `search` tool, the MCP gateway section of `AGENTS.md`, the `mcp-builder` and
  `opencode` skills.
- **Related / supersedes:** the skill-inventory lesson above.

## 2026-12-12 - Browse and Chromium are different tools

- **Context:** documenting browser capabilities in an agent environment.
- **When / trigger:** both tools are called “browser”, but one drives the user's real browser and the other
  runs headless inside the container.
- **Why it matters:** choosing wrong either loses the user's session or touches their real browser when a
  disposable one was enough.
- **What to solve:** give the agent an explicit choice based on session and profile, not the word “browser”.
- **Investigation:**
  1. Ran `browse status`: the relay was running and the user's Brave browser was paired.
  2. Ran `browse tools` and read the tool descriptions.
  3. Read the official Browse product page and README.
  4. Checked the Debian Chromium package metadata for the container-local alternative.
- **Root cause:** both tools render pages, but they have different profiles, trust boundaries and purposes.
- **Solution:** Browse is for the user's real browser, logins, tabs and handoffs; Chromium is for local
  headless screenshots, PDFs, Playwright/Puppeteer/WebDriver and CDP debugging.
- **Verification:** `browse status` showed an attached extension/browser; the Chromium suite installed and passed
  its version smoke test in a throwaway image.
- **Prevention:** name the browser and profile before choosing a tool; keep the two sections cross-linked.
- **Resources:** https://opencode.ai/product/browse, https://github.com/anomalyco/browse, `browse tools`,
  Debian trixie package metadata, the “Opencode Browse” and “Chromium Browser” sections of `AGENTS.md`.
- **Related / supersedes:** the Chromium-sandbox lesson below.

## 2026-12-12 - A container can make Chromium's sandbox unusable

- **Context:** installing Chromium in an image that runs with `cap_drop: ALL`,
  `no-new-privileges: true`, a seccomp filter and a 64 MB `/dev/shm`.
- **When / trigger:** attempting to launch Chromium in the same container as the agent.
- **Why it matters:** the naive fix is `--no-sandbox` for everything, which turns browsing untrusted pages
  into a serious risk.
- **What to solve:** make trusted headless automation work while keeping untrusted content out of the
  unsandboxed browser.
- **Investigation:**
  1. Read `/proc/self/status`: `CapEff: 0`, `NoNewPrivs: 1`, `Seccomp: 2`.
  2. Checked `/dev/shm`: 64 MB.
  3. Read Debian's Chromium package metadata: `chromium-sandbox` is only a recommendation, and the setuid
     helper needs privilege the container removes.
  4. Read Playwright's Docker guidance: running the Chromium sandbox in a container needs a seccomp profile
     with user-namespace permissions (and often `--ipc=host`); `--no-sandbox` is the common container fallback.
  5. Decided to use `--no-sandbox` only for trusted automation, with `--disable-dev-shm-usage`, a fresh
     `--user-data-dir` and an external `timeout`.
- **Root cause:** Chromium's sandbox needs either a setuid helper or unprivileged user namespaces plus seccomp
  permissions that this container deliberately does not grant.
- **Solution:** document the safe/unsafe split and the dangerous flags; recommend Browse or a separate hardened
  browser container for untrusted pages.
- **Verification:** the full Chromium suite installed in a throwaway image; `chromium --version` and
  `chromedriver --version` both succeeded (`156.0.8078.149`).
- **Prevention:** test browsers in the runtime security context, not only at build time, and document the
  sandbox trade-off next to the install command.
- **Resources:** https://playwright.dev/docs/docker, Chromium's security FAQ
  (https://chromium.googlesource.com/chromium/src/+/main/docs/security/faq.md), Debian package metadata,
  `/proc/self/status`, `df -h /dev/shm`, the “Chromium Browser” section of `AGENTS.md`.
- **Related / supersedes:** the Browse-vs-Chromium lesson above.

## 2026-12-12 - Validate heavy image changes with a representative slice

- **Context:** adding the full Debian Chromium suite to a large multi-purpose image.
- **When / trigger:** the every-layer image rebuild was slow and would hide whether the new packages
  themselves were sound.
- **Why it matters:** waiting for the Rust toolchain and npm layers to rebuild before discovering an apt
  error wastes a long feedback loop.
- **What to solve:** validate the changed slice first, then build the full image once.
- **Investigation:**
  1. Queried the Debian trixie package index to confirm every requested Chromium package exists.
  2. Wrote a throwaway Dockerfile from the same base with only the Chromium apt install and the version smoke
     tests.
  3. Ran `docker build --check` on the real Dockerfile for syntax/build-check warnings.
  4. Let the slice build complete once; it took about 21 minutes in this environment.
- **Root cause:** expensive unrelated layers dominate the feedback loop in a monolithic image.
- **Solution:** validate a representative slice in isolation, then run the full build.
- **Verification:** the slice exited 0 with Chromium and ChromeDriver `156.0.8078.149`; `docker build --check`
  reported no warnings; the full change is commit `90d1c6a`.
- **Prevention:** one heavy build at a time; do not start parallel copies; validate the changed layer first.
- **Resources:** Debian trixie `Packages.xz`, `docker build --check`, a throwaway Dockerfile under
  `/tmp/opencode`, the `docker-compose-patterns` skill for service context.
- **Related / supersedes:** the Chromium-sandbox lesson above.

## 2026-12-12 - Make lint false positives explicit instead of suppressing them

- **Context:** ShellCheck reported `SC2088` for a deliberately quoted literal `~/` prefix.
- **When / trigger:** running `shellcheck entrypoint.sh` after the browser/entrypoint changes.
- **Why it matters:** a suppression hides the intent; a refactor keeps the gate honest and the code clearer.
- **What to solve:** remove the warning without weakening the check or adding an allow comment.
- **Investigation:**
  1. Reproduced the warning in a small snippet.
  2. Confirmed the quoted `~/` was intentional: the code matches a literal prefix before replacing it.
  3. Tried a variable-bound literal (`tilde='~'`) with `"$tilde/"` and re-ran ShellCheck.
- **Root cause:** ShellCheck correctly notes that a quoted tilde does not expand, but the code wanted a literal
  match, not expansion.
- **Solution:** bind the literal to a variable and use `"$tilde/"`, making the intent explicit.
- **Verification:** `shellcheck entrypoint.sh` exited 0 and `bash -n entrypoint.sh` passed.
- **Prevention:** when a linter flags intent rather than a bug, express the intent more clearly before reaching
  for a suppression.
- **Resources:** https://www.shellcheck.net/wiki/SC2088, `npx shellcheck`, `entrypoint.sh`, commit `90d1c6a`.
- **Related / supersedes:** none.
