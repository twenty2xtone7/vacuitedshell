# Hermes Integration — Implementation Status

Last updated: 2026-11-29. Source of truth is the working tree at
`/home/twenty2xtone/shell`. API reference lives in `HERMES_INTEGRATION.md`
(official page + a "Project Implementation" section); this file is the work log.

## At a glance

| Area | State |
|---|---|
| Rust bridge (process owner, IPC, socket server) | Done |
| Python worker (`AIAgent`, per-conversation state) | Done |
| QML mode toggle + chip | Done (deployed) |
| Conversation isolation between Native and Hermes | Done |
| Crash recovery, turn timeout, single-instance guard | Done |
| Automated tests (6 Rust, 3 Python) | Done, green |
| Live verification against the real model | Done |
| Thinking indicator in Hermes mode | Open — state is correct, UI does not show it |
| Debug instrumentation | Present, must be removed |
| Release build + install wiring | Not started |
| Tool execution in Hermes mode | Not started (toolsets disabled by design) |

## Architecture

```
QML (AiEngine singleton)  --JSON lines-->  hermes-bridge (Rust)  --framed JSON-->  hermes_worker.py
        ^                                        |                                       |
        +------- delta*/done/error lines --------+------------ run_agent.AIAgent --------+
```

- `hermes-bridge` is started by QML as a long-lived child at shell boot
  (`Process { running: true; command: [..., "--socket", path] }`), restarted by a
  1.5 s timer if it exits.
- The bridge owns the Python worker. The worker is spawned on the first turn and
  kept for the life of the bridge, so per-conversation `AIAgent` instances and
  their message lists stay warm.
- Native mode is untouched: it still uses `XMLHttpRequest` + Qt `Process` tools
  and `ai_chats.json`.

### Files

| Path | Role |
|---|---|
| `services/hermes_worker.py` (240 lines) | Framing, dispatch, `_agents` map, watchdog, `_preload()` |
| `services/hermes-bridge/src/lib.rs` (65) | `dispatch()` shared by stdin/socket/once |
| `services/hermes-bridge/src/worker.rs` (246) | Process spawn, round-trip, crash detection, shutdown/kill |
| `services/hermes-bridge/src/socket.rs` (74) | Unix socket server, one thread per client, single-instance guard |
| `services/hermes-bridge/src/ipc.rs` (106) | 8-hex-length frame reader/writer |
| `services/hermes-bridge/src/main.rs` (171) | CLI: default=stdin, `--socket [path]`, `--once <file>`; env/config discovery |
| `services/hermes-bridge/tests/*.rs` | `worker_mgmt.rs`, `socket_roundtrip.rs` |
| `services/tests/test_hermes_worker.py` | Worker protocol against a stubbed `run_agent` |
| `services/AiEngine.qml` | `hermesMode`, persistence, socket client, mode switching |
| `modules/sidebar/ai/PromptComposer.qml` | Hermes chip, model chip shrink fix |

## Protocol

### QML → bridge (Unix socket, newline-delimited JSON)

Requests: `{"v":1,"type":"chat","id":...,"conversation_id":...,"message":...,"model":"","history":[...]}`,
plus `ping`, `reset`, `kill`, `shutdown`.

Replies for a chat: any number of
`{"type":"delta","id":...,"text":"..."}` then exactly one terminal frame —
`{"ok":true,"type":"done","id":...,"text":...,"messages":[...],"deltas":[...]}` or
`{"ok":false,"id":...,"error":"..."}`.

### Bridge → worker (fd 3 by default, `HERMES_IPC_FD`)

8 lowercase hex digits + `\n` + UTF-8 JSON, 8 MiB cap. Errors:
`bad frame header`, `bad frame length`, `frame too large`. The worker emits a
`{"v":1,"type":"ready","id":"","pid":...}` frame on start, which the bridge skips.

Worker stdout carries frames only. stderr goes to
`~/.local/state/caelestia/hermes-worker.log`.

## Turn lifecycle

1. QML appends the user bubble and an empty assistant bubble (`isFinished:false`),
   sets `isTyping/isThinking/isStreaming`, writes the request line.
2. Bridge ensures a worker, writes the frame, reads until the terminal frame,
   forwarding `delta` frames as they arrive.
3. Worker: `_agent_for(conversation_id)` creates one `AIAgent`
   (`quiet_mode=True, skip_memory=True, skip_context_files=True,
   max_iterations=16, enabled_toolsets=[]`) and calls `run_conversation(...,
   stream_callback=on_delta)`.
4. On `done`, QML stores `messages` in `_hermesMessages`, corrects the bubble text
   only if it disagrees with the streamed deltas, marks it finished, saves history.

Failure paths:

| Event | Behaviour |
|---|---|
| Worker killed mid-turn | Bridge returns `worker closed IPC`; next turn spawns a fresh worker; QML replays `history` |
| Turn exceeds `HERMES_TURN_TIMEOUT` (default 150 s) | Worker emits `error`, exits 70; bridge respawns next turn |
| Bridge dies | QML `onExited` fails the turn, restarts the process and reconnects |
| Abort / mode switch mid-turn | `kill` line sent, worker killed, UI marked finished, switch applied after |

## Interpreter and environment (the hard-won part)

- The Hermes venv `bin/python3` resolves through a site hook that re-launches
  **every** script once via `runpy` with `-I` and sets `sys._hermes_relaunched`.
  A worker that reads its request first loses it to the relaunch.
  `_preload()` therefore imports `run_agent` before the first frame is read.
- `-I` drops `PYTHONPATH`, so the bridge passes the real ELF interpreter
  (`~/.hermes/tools/python-*/bin/python3.*`, symlinks skipped) and puts
  `~/.hermes/hermes-agent` + the venv `site-packages` on `PYTHONPATH`.
- `import run_agent` calls `_early_recovery.restore_interrupted_pull()`, which
  re-execs and exits 0 when `.git/hermes-update-pull` exists and its owner died.
  Not present on this machine; the guard above makes it harmless either way.

## Configuration

Resolution order for model/provider: `HERMES_MODEL`/`HERMES_BASE_URL`/`HERMES_API_KEY`
env → `~/.config/caelestia/hermes.conf.json` → Hermes config
(`~/.hermes/config.yaml`).

Current app config:

```json
{ "model": "AD/deepseek-v4.1-flash-1017" }
```

The configured Hermes default `gcli/grok-4.7` returns 503 from its upstream on the
local gateway (127.0.0.1:20128), which is why the app pins a working model. The env
precedence exists so tests can override without editing files.

| Variable | Default |
|---|---|
| `HERMES_PYTHON` | discovered ELF under `~/.hermes/tools/python-*` |
| `HERMES_WORKER` | `~/shell/services/hermes_worker.py` |
| `HERMES_ROOT` | `~/.hermes/hermes-agent` (worker cwd) |
| `HERMES_PYTHONPATH` | hermes root + venv site-packages |
| `HERMES_WORKER_LOG` | `~/.local/state/caelestia/hermes-worker.log` |
| `HERMES_IPC_FD` | `3` (bridge sets `1` because it pipes stdout) |
| `HERMES_TURN_TIMEOUT` | `150` seconds |

## State and UI

- `hermesMode` (bool), `setHermesMode(on)`; switching mid-turn queues the switch,
  aborts the running turn, then applies.
- Storage: `hermesChatSessions` + `~/.config/caelestia/ai_chats_hermes.json`
  (version 1, `{version,lastChatId,chats}`). Native keeps `allChatSessions` +
  `ai_chats.json`. `activeSessions()` selects the list for the history sheet,
  titles, deletes, clear-all and `loadChat`.
- Chip: `hermesChip` in `PromptComposer`, right of Agentic, icon `neurology`,
  label "Hermes", `m3tertiary` when on.
- Layout: the composer shelf is a `RowLayout` with a trailing spacer. The model
  chip now carries `Layout.fillWidth` (min 110, max 240) so a fourth chip is not
  clipped off the panel edge.

## Tests

```bash
cd ~/shell/services/hermes-bridge && cargo test --offline --jobs 3
python3 ~/shell/services/tests/test_hermes_worker.py
```

Current result: 6 Rust tests pass (3 frame unit tests, 2 worker-management, 1 socket
round-trip), 3 Python tests pass. Coverage: framing errors, streaming deltas,
per-conversation history, mid-turn SIGKILL recovery, timeout watchdog exit code,
single-connection persistence.

## Verified live behaviour

Run with `HERMES_MODEL=AD/deepseek-v4.1-flash-1017` against the local gateway:

| Check | Result |
|---|---|
| Bridge ping over socket | `{"id":"ui-1","ok":true,"type":"pong","v":1}` |
| First UI-owned turn | `bridge-up`, 1 delta, 25.2 s (spawn + import + construct) |
| Memory across turns | "ZAMBUCA" recalled on turn 2, `messages` length 4 |
| Worker SIGKILL mid-turn | `{"error":"worker closed IPC","id":"k1","ok":false}` in 0.0 s |
| Next turn after crash | streamed `re`,`covered`, success |
| Timeout (`HERMES_TURN_TIMEOUT=8`) | `turn timed out after 8s`, process exit 70 |
| Duplicate bridge after shell restart | refused to bind, exactly one bridge remained |
| Chip visible | yes, after the model-chip shrink fix |

Measured costs: `import run_agent` ≈ 5 s, `AIAgent()` ≈ 18 s, a short turn ≈ 3.5 s.
First turn after shell boot therefore takes 25–35 s; later turns skip the first two.

## Known issues

1. **Thinking indicator missing in Hermes mode.** Native shows the ChatView footer
   bubble; Hermes does not. Instrumentation proved `isThinking` really is `true`
   for the whole turn and `finishHermes(ok=true)` runs, so the state machine is
   correct. Prime suspect: `ChatView` only calls `positionViewAtEnd()` on
   `scrollToBottomRequested()`, which is emitted when the bubbles are appended,
   before the footer grows — the thinking bubble ends up below the fold. Fix
   direction: also position at end on `AiEngine.isThinkingChanged`.
   Reported as intermittent, consistent with viewport/content-height dependence.
2. **Debug instrumentation still in the tree.** `services/AiEngine.qml` (and the
   live copy) contain four `[hermes-dbg]` `console.log` calls
   (`onIsThinkingChanged`, `onIsTypingChanged`, send, finish). Remove once issue 1
   is closed.
3. One turn at a time per bridge. Parallel conversations against one bridge
   serialize on the worker mutex.
4. `enabled_toolsets=[]` — Hermes cannot run tools inside the shell; tool
   approvals have no UI path yet.
5. Bridge is loaded from `target/debug/hermes-bridge`. No release build, and
   `CMakeLists.txt`/`install.sh` do not build or install it.
6. The live desktop runs `~/.config/quickshell/caelestia/`, not this repo. Both
   edited QML files were copied there (backups `*.bak.20261128-233107`); every repo
   change needs the same copy plus a shell restart.
7. `install.sh` shows a local, unrelated edit (`cmake --build ... -j 3`).

## Next steps

1. Fix issue 1, then delete the debug logs from both copies.
2. Add a deploy step (or script) that copies `services/AiEngine.qml`,
   `modules/sidebar/ai/PromptComposer.qml` into the live config and restarts.
3. Build the bridge with `--release` and wire it into `CMakeLists.txt` +
   `install.sh`; point QML at the installed path with the debug path as fallback.
4. Decide on tool use in Hermes mode (toolsets + approval bridge to the existing
   `pendingShellApproval` UI) and implement or explicitly scope out.
5. Optional: worker pool keyed by conversation for parallel turns.
6. Optional: surface `HERMES_TURN_TIMEOUT` and the model from the shell settings UI
   instead of `hermes.conf.json`.

## Command cheat sheet

```bash
# build + test bridge
cd ~/shell/services/hermes-bridge && cargo build --offline --jobs 3 && cargo test --offline --jobs 3

# worker protocol tests (stubbed AIAgent, no network)
python3 ~/shell/services/tests/test_hermes_worker.py

# one-shot request through the bridge
echo '{"type":"ping","id":"p"}' > /tmp/req.json
~/shell/services/hermes-bridge/target/debug/hermes-bridge --once /tmp/req.json

# talk to the running shell's bridge
socat - UNIX-CONNECT:$XDG_RUNTIME_DIR/hermes-bridge.sock

# restart the shell (loads QML changes)
ID=$(qs list --all | rg -o 'Instance (\w+):' -r '$1' | head -1)
qs kill -i "$ID" && qs -c caelestia -d

# worker log
tail -f ~/.local/state/caelestia/hermes-worker.log
```
