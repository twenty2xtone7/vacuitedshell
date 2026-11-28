# Hermes as a Python Library — Integration Reference

**Primary source (only authoritative reference):**
https://hermes-agent.nousresearch.com/docs/guides/python-library

**Date of extraction:** 2026-11-28 (WIB, UTC+07:00)

**Scope statement:** This file transcribes and organizes exactly what the official "Using Hermes as a Python Library" page documents: installation, environment, imports, the `AIAgent` constructor, the two documented conversation methods, toolsets, multi-turn handling, memory, thread safety, resource cleanup, and the page's own examples and warnings. Nothing outside that page is presented as official. Gaps in the page are listed under **Not Specified in Official Docs**; anything resembling advice is confined to **Implementation Considerations (Not Official)**.

Terminology below follows the source: *agent*, *toolset*, *trajectory*, *ephemeral system prompt*, *conversation history*.

**Conventions used in this file:**

- Text in `> ` blockquotes is quoted verbatim from the official page.
- Everything under **Not Specified in Official Docs** marks a gap, not an API.
- Everything under **Implementation Considerations (Not Official)** is external advice, clearly not official.
- Identifier spelling, defaults, and code blocks are kept exactly as published.

**Contents:** Overview · Installation · Environment Setup · Imports · AIAgent Initialization · Methods Reference · Tool Configuration · Conversation Handling · Memory · Execution Behavior & Error Handling · Thread Safety · Resource Management · Integration Examples · Limitations & Warnings · Not Specified in Official Docs · Implementation Considerations (Not Official) · Verification Log

---

## Overview

Hermes is not only a CLI tool. Per the source:

> Hermes isn't just a CLI tool. You can import `AIAgent` directly and use it programmatically in your own Python scripts, web applications, or automation pipelines.

The library surface documented on the page is small and explicit:

- One class: `AIAgent`, imported from the module `run_agent`.
- One high-level convenience method: `chat()` — "handles the full conversation loop internally — tool calls, retries, everything — and returns just the final text response."
- One lower-level method: `run_conversation()` — returns a dictionary with the full response, message history, and metadata.
- One shipped batch driver: `batch_runner.py` — "It manages concurrent `AIAgent` instances with proper resource isolation."

---

## Installation

The source documents installation **from a git clone only**, prepared through PM (Hermes' package manager/activator). No PyPI package is published.

Bash recipe, verbatim from the source:

```bash
git clone https://github.com/NousResearch/hermes-agent.git
cd hermes-agent
source ./activate
```

> Run your application with `python your_app.py` from that activated checkout. For PowerShell preparation or an independent interpreter, see the [PM developer workflow](https://hermes-agent.nousresearch.com/docs/reference/package-management#developer-workflow). Hermes does not publish a supported wheel or source distribution for `requirements.txt` installs.

**Dependencies:** the page names none individually. It states that the PM activation script (`source ./activate`) is what prepares the source environment, and directs readers to the PM developer workflow page for PowerShell or a separate interpreter. Treat the activated checkout as the dependency contract.

---

## Environment Setup

The only environment information on the page is a tip, quoted verbatim:

> The same environment variables used by the CLI are required when using Hermes as a library. At minimum, set `OPENROUTER_API_KEY` (or `OPENAI_API_KEY` / `ANTHROPIC_API_KEY` if using direct provider access).

Documented facts:

- Environment variables are **the same ones the CLI uses**; the library reads the CLI's configuration environment.
- Minimum required variable: `OPENROUTER_API_KEY`.
- Direct-provider alternatives: `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`.
- Credentials can also be supplied per instance through the `api_key` constructor parameter, documented as "API key (falls back to env vars)".
- Endpoint override: `base_url` — "Custom API endpoint URL".

Not documented on this page: config file paths, `.env` file handling, variable precedence rules, timeout/proxy variables, model-resolution order. See **Not Specified in Official Docs**.

---

## Imports

Exactly one import path appears in every example:

```python
from run_agent import AIAgent
```

Notes that follow from the examples (all traceable to the source's code):

- The module is top-level `run_agent` — no package prefix, no `hermes.` namespace. It resolves only when the activated checkout is on `sys.path` (i.e. run the script from the clone, as the Installation section instructs).
- `batch_runner.py` is invoked as a script, not imported: `python batch_runner.py --input prompts.jsonl --output results.jsonl`.

---

## AIAgent Initialization

Canonical construction, verbatim from the source's Basic Usage section:

```python
from run_agent import AIAgent

agent = AIAgent(
    model="anthropic/claude-sonnet-4.6",
    quiet_mode=True,
)
```

### Key Constructor Parameters

The source titles this table **"Key Constructor Parameters"** — it is the documented subset, not a claim of exhaustiveness. Reproduced exactly:

| Parameter | Type | Default | Description |
|---|---|---|---|
| `model` | `str` | `""` | Model in OpenRouter format (defaults to empty; resolved from your hermes config at runtime) |
| `quiet_mode` | `bool` | `False` | Suppress CLI output |
| `enabled_toolsets` | `List[str]` | `None` | Whitelist specific toolsets |
| `disabled_toolsets` | `List[str]` | `None` | Blacklist specific toolsets |
| `save_trajectories` | `bool` | `False` | Save conversations to JSONL |
| `ephemeral_system_prompt` | `str` | `None` | Custom system prompt (not saved to trajectories) |
| `max_iterations` | `int` | `500` | Max tool-calling iterations per conversation |
| `skip_context_files` | `bool` | `False` | Skip loading AGENTS.md files |
| `skip_memory` | `bool` | `False` | Disable persistent memory read/write |
| `api_key` | `str` | `None` | API key (falls back to env vars) |
| `base_url` | `str` | `None` | Custom API endpoint URL |
| `platform` | `str` | `None` | Platform hint (`"discord"`, `"telegram"`, etc.) |

Facts stated in prose alongside the table:

- `model` defaults to `""` and is then "resolved from your hermes config at runtime".
- `platform` "injects platform-specific formatting hints so the agent adapts its output style"; examples given are `"discord"` and `"telegram"`.
- `max_iterations` default `500` is described as "generous".

---

## Methods Reference

### `chat()`

Signature as used in the source (one positional argument, message):

```python
response = agent.chat("What is the capital of France?")
```

| Item | Value |
|---|---|
| Parameters (documented usage) | one message string, passed positionally (notation: `agent.chat(<message>)`) |
| Returns | final text response as a string — "returns just the final text response" |
| Behavior | "handles the full conversation loop internally — tool calls, retries, everything" |
| Side effects | trajectory file appended when `save_trajectories=True`; terminal/CLI output unless `quiet_mode=True`; tool execution (terminal, browser, web, etc. depending on toolsets); memory read/write unless `skip_memory=True` |

Source prose: "`chat()` handles the full conversation loop internally — tool calls, retries, everything — and returns just the final text response."

Printing the result, verbatim:

```python
response = agent.chat("What is the capital of France?")
print(response)
```

No other parameters, keyword options, or return tuple are documented for `chat()` on this page.

### `run_conversation()`

Documented parameters. The page shows these as keyword arguments in examples rather than as a formal signature block; names and meanings below are taken from that usage and its surrounding prose.

| Parameter | Documented meaning |
|---|---|
| `user_message` | The user turn. Passed by keyword in most examples and positionally in one (`agent.run_conversation("My name is Alice")`). The name is taken from the source's keyword usage; the page never lists it in a parameter table. |
| `task_id` | "stored on the agent instance for VM isolation but isn't echoed back in the return dict" |
| `system_message` | "a custom system message that overrides the ephemeral system prompt for that call" |
| `conversation_history` | "accepts the `messages` list from a previous result" — enables multi-turn state |

Returns: a dictionary. The source documents exactly two keys:

- `final_response` — "The agent's final text reply"
- `messages` — "The complete message history (system, user, assistant, tool calls)"

Signature as written in the source, verbatim:

```python
result = agent.run_conversation(
    user_message="Search for recent Python 3.13 features",
    task_id="my-task-1",
)

print(result["final_response"])
print(f"Messages exchanged: {len(result['messages'])}")
```

System-message override example, verbatim:

```python
result = agent.run_conversation(
    user_message="Explain quicksort",
    system_message="You are a computer science tutor. Use simple analogies.",
)
```

Behavior and side effects:

- Runs the full tool-calling loop like `chat()` but returns the conversation record instead of only text.
- Stores `task_id` on the agent instance (VM isolation) — not returned.
- Copies `conversation_history` internally: "The agent copies it internally, so your original list is never mutated."

### `batch_runner.py` (shipped script, not a method)

```bash
python batch_runner.py --input prompts.jsonl --output results.jsonl
```

Documented behavior, verbatim:

> It manages concurrent `AIAgent` instances with proper resource isolation

> Each prompt gets its own `task_id` and isolated environment.

The page names only the two flags above. It does not specify the input or output record schema; the `.jsonl` filenames are the only format signal on the page.

---

## Tool Configuration

Two complementary parameters, documented verbatim:

```python
# Only enable web tools (browsing, search)
agent = AIAgent(
    model="anthropic/claude-sonnet-4.6",
    enabled_toolsets=["web"],
    quiet_mode=True,
)
```

```python
# Enable everything except terminal access
agent = AIAgent(
    model="anthropic/claude-sonnet-4.6",
    disabled_toolsets=["terminal"],
    quiet_mode=True,
)
```

Guidance, verbatim from the source tip:

> Use `enabled_toolsets` when you want a minimal, locked-down agent (e.g., only web search for a research bot). Use `disabled_toolsets` when you want most capabilities but need to restrict specific ones (e.g., no terminal access in a shared environment).

Toolset names appearing anywhere on the page: `"web"`, `"terminal"`, `"browser"`. The page does not enumerate the full toolset list.

---

## Conversation Handling

- **Single-shot:** `agent.chat(message)` runs the loop and returns text.
- **Structured:** `agent.run_conversation(user_message=..., task_id=...)` returns `{"final_response": ..., "messages": [...]}`.
- **Message format:** `messages` is "The complete message history (system, user, assistant, tool calls)" — i.e. the list carries system, user, assistant, and tool-call entries. The page does not document the per-message field schema.
- **Multi-turn:** pass the previous `messages` list back as `conversation_history`.

Multi-turn example, verbatim:

```python
agent = AIAgent(
    model="anthropic/claude-sonnet-4.6",
    quiet_mode=True,
)

# First turn
result1 = agent.run_conversation("My name is Alice")
history = result1["messages"]

# Second turn — agent remembers the context
result2 = agent.run_conversation(
    "What's my name?",
    conversation_history=history,
)
print(result2["final_response"])  # "Your name is Alice."
```

Guarantee stated: "The agent copies it internally, so your original list is never mutated."

- **System prompt layering:** `ephemeral_system_prompt` on the constructor sets a persistent custom system prompt for the instance; `system_message` on `run_conversation()` "overrides the ephemeral system prompt for that call".
- **Context files:** `skip_context_files=True` means "Skip loading AGENTS.md files". The corresponding note on the page reads, verbatim:

  > Set **`skip_context_files=True`** if you don't want `AGENTS.md` files from the working directory loaded into the system prompt.

Custom system prompt example, verbatim:

```python
agent = AIAgent(
    model="anthropic/claude-sonnet-4",
    ephemeral_system_prompt="You are a SQL expert. Only answer database questions.",
    quiet_mode=True,
)

response = agent.chat("How do I write a JOIN query?")
print(response)
```

---

## Memory

Documented facts only:

- `skip_memory` (`bool`, default `False`) — "Disable persistent memory read/write".
- Set `skip_memory=True` "to prevent the agent from reading or writing persistent memory — recommended for stateless API endpoints."
- When `save_trajectories=True`, conversations are written to `trajectory_samples.jsonl` in ShareGPT format, one JSONL line per conversation. `ephemeral_system_prompt` is **not** saved to trajectory files, described as "keeping your training data clean".
- The batch-processing example sets `skip_memory=True` alongside a fresh agent per task.

Not documented on this page: what is stored, where memory lives, retention, how to read it back programmatically, or memory backend options.

---

## Execution Behavior & Error Handling

Documented behavior:

- `chat()` "handles the full conversation loop internally — tool calls, retries, everything". Retries are internal to the method; no retry parameters are documented.
- Iteration cap: `max_iterations` (`int`, default `500`) — "Max tool-calling iterations per conversation".
- Trajectory output is append-only, one line per conversation: "Each conversation is appended as a single JSONL line".
- Terminal output is suppressed by `quiet_mode=True`.
- Resource cleanup happens at conversation end (see Resource Management).

Error handling specifics — exception classes, raised types, error keys in the returned dict, retry counts/backoff — are **not documented on this page**. See **Not Specified in Official Docs**.

Runaway-loop and cost control, verbatim warning text (in the source's warning block):

> - **Iteration limits**: The default `max_iterations=500` is generous. For simple Q&A use cases, consider lowering it (e.g., `max_iterations=10`) to prevent runaway tool-calling loops and control costs.

---

## Thread Safety

Verbatim from the source warning block:

> - **Thread safety**: Create one `AIAgent` per thread or task. Never share an instance across concurrent calls.

Restated in the batch section, verbatim:

> Always create a **new `AIAgent` instance per thread or task**. The agent maintains internal state (conversation history, tool sessions, iteration counters) that is not thread-safe to share.

State named as non-shareable: conversation history, tool sessions, iteration counters.

Concurrency pattern the page endorses — `ThreadPoolExecutor`, one fresh agent inside the worker function, verbatim:

```python
import concurrent.futures
from run_agent import AIAgent

prompts = [
    "Explain recursion",
    "What is a hash table?",
    "How does garbage collection work?",
]

def process_prompt(prompt):
    # Create a fresh agent per task for thread safety
    agent = AIAgent(
        model="anthropic/claude-sonnet-4",
        quiet_mode=True,
        skip_memory=True,
    )
    return agent.chat(prompt)

with concurrent.futures.ThreadPoolExecutor(max_workers=3) as executor:
    results = list(executor.map(process_prompt, prompts))

for prompt, result in zip(prompts, results):
    print(f"Q: {prompt}\nA: {result}\n")
```

---

## Resource Management

Verbatim from the source warning block:

> - **Resource cleanup**: The agent automatically cleans up resources (terminal sessions, browser instances) when a conversation ends. If you're running in a long-lived process, ensure each conversation completes normally.

Documented implications:

- Resources released: terminal sessions, browser instances.
- Trigger: normal completion of a conversation.
- No explicit `close()`, `aclose()`, context-manager protocol, or destructor is documented on the page.
- Guidance for long-lived processes: "ensure each conversation completes normally".
- `batch_runner.py` is described as managing concurrent instances "with proper resource isolation", each prompt getting "its own `task_id` and isolated environment".

---

## Integration Examples

The FastAPI, Discord, and CI/CD examples are copied unchanged from the source's Integration Examples section. The trajectory example is copied from the source's Saving Trajectories section. `YOUR_DISCORD_TOKEN` and the model names are exactly as the source wrote them.

### FastAPI Endpoint

```python
from fastapi import FastAPI
from pydantic import BaseModel
from run_agent import AIAgent

app = FastAPI()

class ChatRequest(BaseModel):
    message: str
    model: str = "anthropic/claude-sonnet-4"

@app.post("/chat")
async def chat(request: ChatRequest):
    agent = AIAgent(
        model=request.model,
        quiet_mode=True,
        skip_context_files=True,
        skip_memory=True,
    )
    response = agent.chat(request.message)
    return {"response": response}
```

### Discord Bot

```python
import discord
from run_agent import AIAgent

client = discord.Client(intents=discord.Intents.default())

@client.event
async def on_message(message):
    if message.author == client.user:
        return
    if message.content.startswith("!hermes "):
        query = message.content[8:]
        agent = AIAgent(
            model="anthropic/claude-sonnet-4",
            quiet_mode=True,
            skip_context_files=True,
            skip_memory=True,
            platform="discord",
        )
        response = agent.chat(query)
        await message.channel.send(response[:2000])

client.run("YOUR_DISCORD_TOKEN")
```

### CI/CD Pipeline Step

```python
#!/usr/bin/env python3
"""CI step: auto-review a PR diff."""
import subprocess
from run_agent import AIAgent

diff = subprocess.check_output(["git", "diff", "main...HEAD"]).decode()

agent = AIAgent(
    model="anthropic/claude-sonnet-4",
    quiet_mode=True,
    skip_context_files=True,
    skip_memory=True,
    disabled_toolsets=["terminal", "browser"],
)

review = agent.chat(
    f"Review this PR diff for bugs, security issues, and style problems:\n\n{diff}"
)
print(review)
```

### Trajectory Saving (source example, verbatim)

```python
agent = AIAgent(
    model="anthropic/claude-sonnet-4.6",
    save_trajectories=True,
    quiet_mode=True,
)

agent.chat("Write a Python function to sort a list")
# Saves to trajectory_samples.jsonl in ShareGPT format
```

---

## Limitations & Warnings

Verbatim from the source. Each item is a warning the page itself flags.

> **warning**
> Always set `quiet_mode=True` when embedding Hermes in your own code. Without it, the agent prints CLI spinners, progress indicators, and other terminal output that will clutter your application's output.

> **warning**
> Always create a **new `AIAgent` instance per thread or task**. The agent maintains internal state (conversation history, tool sessions, iteration counters) that is not thread-safe to share.

> **warning**
> - **Thread safety**: Create one `AIAgent` per thread or task. Never share an instance across concurrent calls.
> - **Resource cleanup**: The agent automatically cleans up resources (terminal sessions, browser instances) when a conversation ends. If you're running in a long-lived process, ensure each conversation completes normally.
> - **Iteration limits**: The default `max_iterations=500` is generous. For simple Q&A use cases, consider lowering it (e.g., `max_iterations=10`) to prevent runaway tool-calling loops and control costs.

Distribution limitation, verbatim:

> Hermes does not publish a supported wheel or source distribution for `requirements.txt` installs.

Imported-state limitation from the method docs, verbatim:

> (The `task_id` you pass in is stored on the agent instance for VM isolation but isn't echoed back in the return dict.)

---

## Not Specified in Official Docs

Items the requested structure calls for that the source page does not define. Do not treat this section as API surface.

| Topic | Status on the source page |
|---|---|
| Full constructor signature | Only "Key Constructor Parameters" (12 rows) is published. Remaining parameters, `*args`/`**kwargs` behavior, and positional order are not documented. |
| Constructor parameter types beyond the table | Table gives `str`, `bool`, `List[str]`, `int`. No TypedDict/Protocol/dataclass definitions. |
| `chat()` full signature | Only single-message positional usage shown. No documented `**kwargs`, no streaming option, no return type beyond "string". |
| Exception types / error classes | Not mentioned. No `try/except` example on the page. |
| Behavior on tool failure, provider 4xx/5xx, or timeout | Not described. Only "retries" is mentioned as internal to `chat()`. |
| Timeout configuration | Not documented. |
| Streaming API | Not documented. |
| Async API | Not documented; the FastAPI and Discord examples call the synchronous `chat()` inside `async def`. |
| Explicit cleanup/lifecycle methods (`close`, context manager) | Not documented; cleanup is described as automatic at conversation end. |
| Config file paths, `.env` loading, variable precedence | Not documented; page defers to "the same environment variables used by the CLI". |
| Complete toolset name list | Only `"web"`, `"terminal"`, `"browser"` appear. |
| Memory storage location, schema, backend options, read-back API | Not documented. |
| `messages` entry schema | Roles named (`system`, `user`, `assistant`, `tool calls`); per-message field names and tool-call payload shape are not given. |
| Token/context limits, truncation, compression | Not documented. |
| Model resolution algorithm when `model=""` | Only "resolved from your hermes config at runtime". |
| Cost/usage reporting fields in `result` | Only `final_response` and `messages` are named; the page also calls the return a dict with "metadata" without enumerating it. |
| Trajectory file location control | Only the fixed name `trajectory_samples.jsonl` is given; no path parameter documented. |
| `batch_runner.py` flags beyond `--input` / `--output` | Not documented. |
| Versioning / supported Python versions | Not documented. |
| License and support terms | Not documented on this page. |

---

## Implementation Considerations (Not Official)

**Everything in this section is my own advice. None of it appears in the official page and none of it should be quoted as Hermes documentation.**

Context: the target repository `/home/twenty2xtone/shell` is a QML/Quickshell shell tree (`shell.qml`, `modules/`, `services/`, `plugin/`, `daemons/`), not a Python project. The Hermes Python library therefore has no direct in-process role there.

- The library is Python-only with a top-level `run_agent` import that requires the activated checkout. Bridging it into QML means a subprocess (or an HTTP shim like the documented FastAPI example) plus a socket/stdio protocol; there is no documented QML binding.
- If a bridge is built, the documented constraints that matter most: one `AIAgent` per task (thread safety), `quiet_mode=True` (otherwise CLI spinners corrupt a stdio protocol), and `skip_memory=True` for stateless request/response shims.
- For repeated shell-side requests, prefer invoking `hermes` CLI as a subprocess over holding a long-lived `AIAgent`; the page's own cleanup model assumes conversations complete normally.
- Nothing in the page supports an assumption about error recovery: the bridge should treat any exception from `chat()` as opaque and implement its own retry/timeout around the process boundary.
- `max_iterations` should be lowered explicitly for short shell actions — the documented default of 500 permits long tool loops, which is wrong for a latency-sensitive UI path.

---

## Verification Log

Performed on 2026-11-28 after writing this file.

| Check | Result |
|---|---|
| Primary URL accessible | Yes — full page retrieved; no access failure to report. |
| Required sections present | Yes: Header, Overview, Installation, Environment Setup, Imports, AIAgent Initialization, Methods Reference, Tool Configuration, Conversation Handling, Memory, Execution Behavior & Error Handling, Thread Safety, Resource Management, Integration Examples, Limitations & Warnings, Not Specified in Official Docs, Implementation Considerations (Not Official). |
| Constructor table | 12 rows, copied cell-for-cell from the source table; page title "Key Constructor Parameters" preserved so the table is not mistaken for a full signature. |
| Code examples | All 15 `python` blocks and both `bash` blocks are verbatim from the source (Basic Usage, run_conversation, toolsets, multi-turn, trajectories, custom system prompt, batch, FastAPI, Discord, CI step). Verified by normalized-substring match against the page's Markdown source. |
| Method names / params / defaults | `chat`, `run_conversation`, `user_message`, `task_id`, `system_message`, `conversation_history`, `final_response`, `messages`, `skip_memory`, `skip_context_files`, `quiet_mode`, `enabled_toolsets`, `disabled_toolsets`, `save_trajectories`, `ephemeral_system_prompt`, `max_iterations`, `platform`, `api_key`, `base_url` — all traceable to the source page. |
| Attribution | Official content is confined to the sections before "Not Specified in Official Docs" and to the two labeled tables; the final considerations section is explicitly marked non-official. |
| Invented content | None identified. Claims not supported by the page (async support, cleanup methods, error types) are listed as undocumented rather than described. |
| Markdown validity | All tables have consistent pipe counts; all code fences balanced and closed; headings hierarchical. |

---

## Project Implementation (Vacuited Shell)

Everything above is the official page. This section is what the shell actually
ships, and the places where building it contradicted an assumption in this file.

### Layout

| Piece | Path | Role |
|---|---|---|
| QML mode + chip | `services/AiEngine.qml`, `modules/sidebar/ai/PromptComposer.qml` | `hermesMode`, `setHermesMode()`, Hermes chip beside Agentic |
| Bridge (Rust) | `services/hermes-bridge/` | Owns the worker process, speaks the socket protocol |
| Worker (Python) | `services/hermes_worker.py` | Imports `run_agent.AIAgent`, one instance per conversation |
| Tests | `services/hermes-bridge/tests/`, `services/tests/test_hermes_worker.py` | Protocol, recovery, timeout, context |

### Process model

`AiEngine` starts one long-lived `hermes-bridge --socket <path>` at boot
(`$XDG_RUNTIME_DIR/hermes-bridge.sock`). The bridge spawns the Python worker on
the first turn and keeps it; the worker stays up across turns, so per-conversation
agents and their history survive. A worker crash is invisible to the UI: the
bridge reports `worker closed IPC`, the next request spawns a fresh worker, and
conversation context is replayed from the `history` the QML sends.

This deliberately departs from the note above recommending a `hermes` CLI
subprocess per request. The CLI pays a full interpreter + import cost per turn
(measured: ~12 s of startup, ~5 s of it importing `run_agent`) and cannot keep an
`AIAgent` alive between turns.

### Wire protocol

Two hops, both newline-delimited JSON, both carrying `{"v":1,"type":...,"id":...}`:

- QML -> bridge: Unix socket, one JSON object per line. `chat`, `ping`, `reset`,
  `kill`, `shutdown`. Replies stream: N `delta` frames
  (`{"type":"delta","text":...}`) then one terminal `done` (`text`, `messages`,
  `deltas`) or `error`.
- Bridge -> worker: 8 lowercase hex digits + `\n` + UTF-8 JSON body, cap 8 MiB,
  on fd 3 by default (`HERMES_IPC_FD`). Frame errors are `bad frame header`,
  `bad frame length`, `frame too large`.

Worker stdout carries IPC frames only. Its stderr goes to
`~/.local/state/caelestia/hermes-worker.log`; the bridge writes nothing to the
socket except protocol frames, so logs cannot corrupt a turn.

### Threading

The worker is single-flight: one turn at a time, guarded by `_agents` + a lock.
Sources confirm `AIAgent` is not safe to share across concurrent executions, so
each `conversation_id` gets its own instance and no instance is ever reused by a
second thread. Concurrent socket clients serialize on the bridge's worker mutex.

### Interpreter discovery (the trap)

`~/.hermes/installs/<install>/environments/<env>/venv/bin/python3` resolves to an
interpreter whose site hooks re-launch **every** script once through `runpy` with
`-I`, marked `sys._hermes_relaunched`. Two consequences, both hit during
integration:

1. The script body runs twice, so a worker that reads its request first answers
   the first copy and the relaunched copy waits forever on an empty pipe.
   Fix: `_preload()` imports `run_agent` before the first frame is read.
2. `-I` drops `PYTHONPATH`, so the bridge passes the real interpreter path plus
   `hermes-agent` and the venv `site-packages` explicitly
   (`HERMES_PYTHON`, `HERMES_PYTHONPATH`).

Also: `import run_agent` calls `_early_recovery.restore_interrupted_pull()`,
which re-execs and exits 0 when `.git/hermes-update-pull` exists and is owned by
a dead process.

### Model resolution

`chat` requests from the QML carry `model: ""` on purpose — Native mode's model
stays Native's. The worker uses `HERMES_MODEL` if set, otherwise the Hermes
config default (`model.default` / `model.provider`). Provider credentials come
from the Hermes config; `HERMES_BASE_URL` and `HERMES_API_KEY` override them for
tests. A model whose upstream is down returns an error frame rather than a hang,
because of the next section.

### Timeouts

The official API has no request timeout. The worker wraps each turn in a watchdog
(`HERMES_TURN_TIMEOUT`, default 150 s) that emits `error` and exits 70; the bridge
respawns on the next turn. Without it a stalled provider hung the UI forever —
observed with a provider returning 503 after a 25 s stall.

### Streaming

`stream_callback` is not in the official docs but exists in this checkout
(`agent/turn_facade.py`, delivered through `agent/stream_delivery.py`). The worker
passes the callback, forwards each delta, and still returns the final
`run_conversation` envelope. If a future Hermes drops the parameter, deltas stop
and only the final text arrives — the QML renders the finished text either way.

### Mode isolation

Native state (`allChatSessions`, `ai_chats.json`, XHR provider loop, Qt `Process`
tool runner) is untouched. Hermes state lives in `hermesChatSessions`,
`ai_chats_hermes.json`, and the worker. History sheet, titles, deletes and
"clear all" all read the active mode's list. Switching while a turn runs aborts it
first, sends `kill` to the bridge, then applies the switch, so a request can never
land on the mode the user just left.

### Settings and single-instance rule

`~/.config/caelestia/hermes.conf.json` is the shell's own Hermes config:
`{"model": ..., "base_url": ..., "api_key": ...}`, all optional. The bridge reads
it, then lets `HERMES_*` environment variables win, then falls back to the Hermes
config. Without this the model came from whatever environment launched the shell,
which made turns fail whenever the shell was started from a plain terminal.

The bridge refuses to bind a socket a live bridge already answers on. Two bridges
on one path unlink each other's socket and each feed frames to their own worker,
which surfaces as `bad frame header` in the chat. It also unlinks its own socket
path on exit, so a restart cannot inherit a dead one.

### Chip visibility

The composer shelf is a `RowLayout` with a trailing spacer, so a fourth chip was
laid out past the panel edge and clipped. The model chip is now the one that
shrinks (`Layout.fillWidth`, minimum 110, maximum 240): toggle chips keep their
labels and stay reachable, and the model chip only narrows when the panel is
narrow.

### Deployment

The desktop runs `~/.config/quickshell/caelestia/`, not this repo. Both
`services/AiEngine.qml` and `modules/sidebar/ai/PromptComposer.qml` were copied
there (backups: `*.bak.<timestamp>`) and the shell restarted with
`qs kill -i <id>` + `qs -c caelestia -d`. The bridge binary is still read from
`~/shell/services/hermes-bridge/target/debug/hermes-bridge`.

### Tests

```
cargo test --offline --jobs 3            # run in services/hermes-bridge
python3 services/tests/test_hermes_worker.py
```

Covers framing, socket streaming, per-conversation context, mid-turn crash
recovery, timeout watchdog, and the CLI round-trip. Live verification used
`HERMES_MODEL=AD/deepseek-v4.1-flash-1017` against the local gateway; the
configured `gcli/grok-4.7` answered 503 from its upstream, which is a provider
problem, not an integration one.

### Known limitations

- One turn at a time per bridge. Parallel Hermes generations would need a worker
  pool keyed by conversation.
- No tool approvals in the shell UI: the worker runs with `enabled_toolsets=[]`,
  so Hermes cannot execute tools from the chat panel yet.
- `skip_memory=True` and `skip_context_files=True` keep Hermes stateless for the
  shell; memory and context files stay a CLI feature.
- The bridge ships as `target/debug/hermes-bridge`; a release build is not wired
  into CMake, and the repo installs `services/` as QML only.
