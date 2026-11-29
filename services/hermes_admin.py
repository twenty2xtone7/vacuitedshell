#!/usr/bin/env python3
"""JSON-in/JSON-out administration helper for the Hermes bridge.

The bridge runs this with Hermes's own Python and PYTHONPATH so it can reuse
Hermes's document extractor and its comment-preserving YAML reader. Every
command prints exactly one JSON object on stdout.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HOME = Path(os.path.expanduser("~"))
HERMES_HOME = Path(os.environ.get("HERMES_HOME") or (HOME / ".hermes"))
SKILLS_ROOT = HERMES_HOME / "skills"
CONFIG_PATH = HERMES_HOME / "config.yaml"
MEMORY_DIR = HERMES_HOME / "memories"
TASKS_PATH = HOME / ".config/caelestia/hermes_tasks.json"
TASKS_LOG_DIR = HOME / ".local/state/caelestia/hermes-tasks"
MAX_TEXT = 200_000
MAX_FILE_BYTES = 25 * 1024 * 1024


def _yaml():
    from ruamel.yaml import YAML

    yaml = YAML()
    yaml.preserve_quotes = True
    return yaml


def _load_config():
    yaml = _yaml()
    with CONFIG_PATH.open("r", encoding="utf-8") as handle:
        return yaml, yaml.load(handle)


def _save_config(yaml, data):
    tmp = CONFIG_PATH.with_suffix(".yaml.tmp")
    with tmp.open("w", encoding="utf-8") as handle:
        yaml.dump(data, handle)
    os.replace(tmp, CONFIG_PATH)


def _under(path, root):
    try:
        resolved = Path(path).expanduser().resolve()
        base = Path(root).expanduser().resolve()
        resolved.relative_to(base)
        return resolved
    except (OSError, ValueError):
        raise ValueError("path is outside %s" % root)


def _read_text(path, limit=MAX_TEXT):
    raw = Path(path).read_bytes()
    text = raw.decode("utf-8", errors="replace")
    return text[:limit]


def _run_hermes(command, timeout=90):
    """Run the Hermes CLI with no TTY (its prompts then take their defaults).

    Writes go through the CLI so its own validation, comment-preserving save
    path and side effects (e.g. OAuth cleanup) stay in charge.
    """
    binary = str(HOME / ".local/bin/hermes")
    if not os.path.exists(binary):
        binary = "hermes"
    try:
        proc = subprocess.run(
            [binary] + list(command),
            cwd=str(HOME),
            capture_output=True,
            text=True,
            timeout=timeout,
            env=os.environ.copy(),
            stdin=subprocess.DEVNULL,
        )
    except subprocess.TimeoutExpired:
        raise ValueError("hermes %s timed out after %ss" % (" ".join(command), timeout))
    output = (proc.stdout + proc.stderr).strip()
    if proc.returncode != 0:
        raise ValueError((output or "hermes %s failed" % " ".join(command))[-2000:])
    return output[-8000:]


def _skill_entry(skill_file):
    directory = skill_file.parent
    content = ""
    try:
        content = skill_file.read_text(encoding="utf-8", errors="replace")
    except OSError:
        pass
    name = directory.name
    description = ""
    front = re.match(r"^---\s*\n(.*?)\n---\s*\n", content, re.S)
    if front:
        block = front.group(1)
        try:
            meta = _yaml().load(block) or {}
        except Exception:
            meta = {}
        if isinstance(meta, dict):
            name = str(meta.get("name") or name)
            description = str(meta.get("description") or "")
    if not description:
        description = re.sub(r"\s+", " ", content.replace("---", " "))[:160].strip()
    try:
        stat = directory.stat()
        mtime = int(stat.st_mtime * 1000)
    except OSError:
        mtime = 0
    try:
        size = sum(p.stat().st_size for p in directory.rglob("*") if p.is_file())
    except OSError:
        size = 0
    return {
        "name": name,
        "dir": directory.name,
        "path": str(directory),
        "description": description[:300],
        "updated": mtime,
        "bytes": size,
    }


TIER_LABELS = {0: "project", 2: "create_dir", 3: "external"}


def _hermes_skills():
    """Rows resolved exactly as `hermes skills list` does.

    Reuses Hermes's own catalog (root precedence, symlinks, shadowing, platform
    gates), the hub lock file, the builtin manifest and the disabled-name
    resolver, so the shell lists what the agent actually loads.
    """
    from agent.skill_utils import get_disabled_skill_names
    from tools.skills_hub import HubLockFile
    from tools.skills_sync import _read_manifest
    from tools.skills_tool import _skill_catalog

    hub = {str(entry.get("name")): entry for entry in HubLockFile().list_installed()}
    builtin = {str(name) for name in _read_manifest()}
    disabled = get_disabled_skill_names()
    rows = []
    for skill in _skill_catalog(skip_disabled=True):
        name = skill.get("load_name") or ""
        if not name:
            continue
        path = Path(skill["path"])
        entry = hub.get(name)
        if entry is not None:
            source = "hub"
            trust = str(entry.get("trust_level") or "community")
        else:
            source = "builtin" if name in builtin else TIER_LABELS.get(skill.get("tier"), "local")
            trust = source
        rows.append({
            "name": name,
            "dir": path.parent.name,
            "path": str(path.parent),
            "description": skill.get("description") or "",
            "category": skill.get("category") or "",
            "source": source,
            "trust": trust,
            "enabled": name not in disabled,
        })
    rows.sort(key=lambda item: (item["category"], item["name"].lower()))
    return rows


def cmd_skills_list(_args):
    try:
        return {"ok": True, "skills": _hermes_skills()}
    except Exception:
        # Hermes is not importable in this interpreter: keep the panel usable
        # with a shallow scan, but this is not the authoritative list.
        skills = []
        for skill_file in sorted(SKILLS_ROOT.glob("*/SKILL.md")) + sorted(SKILLS_ROOT.glob("*/*/SKILL.md")):
            if skill_file.is_file():
                skills.append(dict(_skill_entry(skill_file), source="local", enabled=True, category=""))
        skills.sort(key=lambda item: item["name"].lower())
        return {"ok": True, "skills": skills}


def _skill_config():
    from hermes_cli.config import load_config

    return load_config()


def cmd_skills_set_enabled(args):
    from hermes_cli.skills_config import get_disabled_skills, save_disabled_skills

    name = (args.get("name") or "").strip()
    if not name:
        raise ValueError("missing skill name")
    enabled = bool(args.get("enabled", True))
    config = _skill_config()
    disabled = get_disabled_skills(config)
    if enabled:
        disabled.discard(name)
    else:
        disabled.add(name)
    save_disabled_skills(config, disabled)
    return {"ok": True, "name": name, "enabled": enabled}


def cmd_skills_install(args):
    identifier = (args.get("identifier") or "").strip()
    if not identifier:
        raise ValueError("give a skill identifier or SKILL.md URL")
    command = ["skills", "install", identifier, "--yes"]
    if (args.get("category") or "").strip():
        command += ["--category", args["category"].strip()]
    output = _run_hermes(command, timeout=180)
    return {"ok": True, "output": output}


def cmd_skills_uninstall(args):
    name = (args.get("name") or "").strip()
    if not name:
        raise ValueError("missing skill name")
    output = _run_hermes(["skills", "uninstall", name, "--yes"], timeout=120)
    return {"ok": True, "removed": name, "output": output}


def _skill_roots():
    """Every directory `hermes skills list` scans, plus the local skills dir."""
    try:
        from agent.skill_utils import get_skill_search_roots

        roots = [Path(directory) for _tier, directory in get_skill_search_roots()]
    except Exception:
        roots = [SKILLS_ROOT]
    return [path for path in (SKILLS_ROOT, *roots)]


def _under_any(path, roots):
    for root in roots:
        try:
            return _under(path, root)
        except (OSError, ValueError):
            continue
    raise ValueError("path is outside the Hermes skill directories")


def cmd_skills_read(args):
    path = _under_any(args.get("path", ""), _skill_roots())
    if not (path / "SKILL.md").is_file():
        raise ValueError("not a skill directory")
    return {"ok": True, "text": _read_text(path / "SKILL.md")}


def cmd_skills_delete(args):
    name = (args.get("name") or "").strip()
    path = _under_any(args.get("path", ""), _skill_roots())
    if not (path / "SKILL.md").is_file():
        raise ValueError("not a skill directory")
    # Hub installs own a lock-file entry and possibly OAuth state; let the CLI
    # uninstall them. Everything else is a plain directory under a scan root.
    try:
        from tools.skills_hub import HubLockFile

        installed = HubLockFile().list_installed()
    except Exception:
        installed = []
    for entry in installed:
        if str(entry.get("name")) in {name, path.name}:
            _run_hermes(["skills", "uninstall", str(entry.get("name")), "--yes"], timeout=120)
            return {"ok": True, "removed": str(path)}
    shutil.rmtree(path)
    return {"ok": True, "removed": str(path)}


def _mcp_entry(name, entry):
    entry = entry or {}
    args = entry.get("args") or []
    if isinstance(args, str):
        args = [args]
    try:
        from tools.mcp_tool_common import mcp_server_enabled

        enabled = mcp_server_enabled(entry)
    except Exception:
        enabled = entry.get("enabled", True) is not False and entry.get("disabled", False) is not True
    tools_cfg = entry.get("tools") if isinstance(entry.get("tools"), dict) else {}
    include = tools_cfg.get("include") if isinstance(tools_cfg.get("include"), list) else None
    exclude = tools_cfg.get("exclude") if isinstance(tools_cfg.get("exclude"), list) else None
    if include is not None:
        tools = "%d selected" % len(include)
    elif exclude:
        tools = "-%d excluded" % len(exclude)
    else:
        tools = "all"
    return {
        "name": name,
        "command": str(entry.get("command") or ""),
        "args": [str(item) for item in args],
        "url": str(entry.get("url") or ""),
        "enabled": bool(enabled),
        "tools": tools,
        "timeout": entry.get("timeout", 120),
        "envKeys": sorted((entry.get("env") or {}).keys()) if isinstance(entry.get("env"), dict) else [],
    }


def _mcp_servers():
    """The same ``mcp_servers`` mapping `hermes mcp list` reads.

    Uses the merged config (profile-aware, env-expanded) so defaults and
    managed scopes are seen; the raw YAML is the fallback when Hermes's config
    layer is unavailable in this interpreter.
    """
    try:
        from hermes_cli.config import load_config

        servers = load_config().get("mcp_servers")
        return servers if isinstance(servers, dict) else {}
    except Exception:
        _yaml_reader, data = _load_config()
        servers = data.get("mcp_servers")
        return servers if isinstance(servers, dict) else {}


def cmd_mcp_list(_args):
    servers = _mcp_servers()
    rows = [_mcp_entry(name, servers.get(name)) for name in sorted(servers)]
    return {"ok": True, "servers": rows}


def _clean_name(name):
    name = (name or "").strip()
    if not re.fullmatch(r"[A-Za-z0-9_.-]{1,64}", name):
        raise ValueError("server name must be 1-64 letters, digits, dot, dash or underscore")
    return name


def cmd_mcp_add(args):
    name = _clean_name(args.get("name"))
    command = (args.get("command") or "").strip()
    url = (args.get("url") or "").strip()
    if not command and not url:
        raise ValueError("give a command or a URL")
    yaml, data = _load_config()
    servers = data.get("mcp_servers")
    if servers is None:
        data["mcp_servers"] = servers = {}
    entry = {"enabled": True}
    if command:
        entry["command"] = command
        entry["args"] = [str(item) for item in (args.get("args") or [])]
    if url:
        entry["url"] = url
    env = args.get("env") or {}
    if isinstance(env, dict) and env:
        entry["env"] = {str(k): str(v) for k, v in env.items()}
    if args.get("timeout"):
        entry["timeout"] = int(args["timeout"])
    servers[name] = entry
    _save_config(yaml, data)
    return {"ok": True, "server": _mcp_entry(name, entry)}


def cmd_mcp_remove(args):
    name = _clean_name(args.get("name"))
    yaml, data = _load_config()
    servers = data.get("mcp_servers") or {}
    if name not in servers:
        raise ValueError("no such MCP server: %s" % name)
    # Raw edit keeps comments and applies immediately. ponytail: skips the
    # CLI's OAuth-token cleanup; run `hermes mcp remove` for an OAuth server.
    del servers[name]
    _save_config(yaml, data)
    return {"ok": True, "removed": name}


def cmd_mcp_toggle(args):
    name = _clean_name(args.get("name"))
    enabled = bool(args.get("enabled", True))
    yaml, data = _load_config()
    servers = data.get("mcp_servers") or {}
    if name not in servers:
        raise ValueError("no such MCP server: %s" % name)
    # Same two fields `tools.mcp_tool_common.write_mcp_server_enabled` writes:
    # a legacy ``disabled`` would otherwise keep winning over ``enabled``.
    servers[name]["enabled"] = enabled
    servers[name].pop("disabled", None)
    _save_config(yaml, data)
    return {"ok": True, "server": _mcp_entry(name, servers[name])}


def cmd_mcp_test(args):
    name = _clean_name(args.get("name"))
    output = _run_hermes(["mcp", "test", name], timeout=90)
    return {"ok": True, "output": output}


def _memory_file(name):
    if name not in ("MEMORY.md", "USER.md"):
        raise ValueError("unknown memory file")
    return MEMORY_DIR / name


def _memory_entries(name):
    path = _memory_file(name)
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return []
    parts = re.split(r"(?m)^\s*§\s*$", text)
    return [part.strip() for part in parts if part.strip()]


def _write_memory(name, entries):
    path = _memory_file(name)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n§\n".join(entries) + ("\n" if entries else ""), encoding="utf-8")


def cmd_memory_read(_args):
    files = []
    for name in ("MEMORY.md", "USER.md"):
        entries = _memory_entries(name)
        files.append({
            "file": name,
            "entries": [{"index": index, "text": text} for index, text in enumerate(entries)],
        })
    return {"ok": True, "files": files}


def cmd_memory_add(args):
    name = args.get("file") or "MEMORY.md"
    text = (args.get("text") or "").strip()
    if not text:
        raise ValueError("empty memory entry")
    entries = _memory_entries(name)
    entries.append(text)
    _write_memory(name, entries)
    return cmd_memory_read({})


def cmd_memory_delete(args):
    name = args.get("file") or "MEMORY.md"
    index = int(args.get("index", -1))
    entries = _memory_entries(name)
    if index < 0 or index >= len(entries):
        raise ValueError("memory index out of range")
    entries.pop(index)
    _write_memory(name, entries)
    return cmd_memory_read({})


def _provider_rows():
    cache_path = HERMES_HOME / "provider_models_cache.json"
    try:
        cache = json.loads(cache_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return []
    rows = []
    for key, entry in sorted(cache.items()):
        models = entry.get("models") if isinstance(entry, dict) else None
        if not isinstance(models, list):
            continue
        provider = key
        base_url = ""
        if key.startswith("custom:"):
            base_url = key[len("custom:"):].split("#", 1)[0]
            provider = "custom"
        rows.append({
            "id": key,
            "provider": provider,
            "baseUrl": base_url,
            "models": [str(model) for model in models][:400],
            "count": len(models),
        })
    return rows


def cmd_models_list(_args):
    _yaml_reader, data = _load_config()
    model_cfg = data.get("model") or {}
    if not isinstance(model_cfg, dict):
        model_cfg = {}
    return {
        "ok": True,
        "current": {
            "model": str(model_cfg.get("default") or ""),
            "provider": str(model_cfg.get("provider") or ""),
            "baseUrl": str(model_cfg.get("base_url") or ""),
        },
        "providers": _provider_rows(),
    }


def cmd_models_set(args):
    model = (args.get("model") or "").strip()
    if not model:
        raise ValueError("empty model")
    _run_hermes(["config", "set", "model.default", model], timeout=45)
    return {"ok": True, "model": model}


def cmd_extract(args):
    raw_path = (args.get("path") or "").strip()
    if not raw_path:
        raise ValueError("no path")
    path = Path(raw_path).expanduser()
    if not path.is_file():
        raise ValueError("not a file: %s" % path)
    size = path.stat().st_size
    if size > MAX_FILE_BYTES:
        raise ValueError("file is larger than 25 MB")
    suffix = path.suffix.lower()
    text = ""
    if suffix in (".txt", ".md", ".markdown", ".csv", ".tsv", ".json", ".yaml", ".yml",
                  ".toml", ".ini", ".conf", ".log", ".xml", ".html", ".css", ".js",
                  ".ts", ".tsx", ".jsx", ".py", ".sh", ".c", ".h", ".cpp", ".hpp",
                  ".rs", ".go", ".java", ".kt", ".lua", ".qml", ".sql", ".diff", ".patch"):
        text = _read_text(path)
    else:
        try:
            from tools.read_extract import extract_document_text
            text = extract_document_text(str(path))
        except Exception as first:
            try:
                text = _read_text(path)
            except Exception:
                raise ValueError("cannot extract %s: %s" % (path.name, first))
    truncated = len(text) > MAX_TEXT
    return {
        "ok": True,
        "name": path.name,
        "path": str(path),
        "bytes": size,
        "text": text[:MAX_TEXT],
        "truncated": truncated,
    }


TASK_WRAPPER = (
    "import subprocess,sys\n"
    "log,rc,cmd=sys.argv[1],sys.argv[2],sys.argv[3:]\n"
    "with open(log,'wb') as out:\n"
    "    code=subprocess.call(cmd,stdout=out,stderr=subprocess.STDOUT)\n"
    "open(rc,'w').write(str(code))\n"
)


def _load_tasks():
    try:
        data = json.loads(TASKS_PATH.read_text(encoding="utf-8"))
        return data if isinstance(data, list) else []
    except (OSError, json.JSONDecodeError):
        return []


def _save_tasks(tasks):
    TASKS_PATH.parent.mkdir(parents=True, exist_ok=True)
    TASKS_PATH.write_text(json.dumps(tasks, indent=2), encoding="utf-8")


def _pid_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError):
        return False


def _task_view(task):
    pid = task.get("pid")
    rc_path = Path(task.get("rcPath") or "")
    log_path = Path(task.get("logPath") or "")
    running = bool(pid) and _pid_alive(pid)
    rc = None
    try:
        rc = int(rc_path.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        pass
    tail = ""
    try:
        with log_path.open("rb") as handle:
            handle.seek(0, os.SEEK_END)
            size = handle.tell()
            handle.seek(max(0, size - 4000))
            tail = handle.read().decode("utf-8", errors="replace")
    except OSError:
        pass
    return {
        "id": task.get("id"),
        "prompt": task.get("prompt", ""),
        "model": task.get("model", ""),
        "startedAt": task.get("startedAt", 0),
        "running": running,
        "exitCode": rc,
        "output": tail,
        "logPath": str(log_path),
    }


def cmd_tasks_list(_args):
    tasks = [_task_view(task) for task in reversed(_load_tasks())]
    return {"ok": True, "tasks": tasks}


def cmd_tasks_start(args):
    prompt = (args.get("prompt") or "").strip()
    if not prompt:
        raise ValueError("empty prompt")
    model = (args.get("model") or "").strip()
    task_id = "task_%d" % int(time.time() * 1000)
    TASKS_LOG_DIR.mkdir(parents=True, exist_ok=True)
    log_path = TASKS_LOG_DIR / (task_id + ".log")
    rc_path = TASKS_LOG_DIR / (task_id + ".rc")
    binary = str(HOME / ".local/bin/hermes")
    if not os.path.exists(binary):
        binary = "hermes"
    command = [binary, "-z", prompt]
    if model:
        command += ["-m", model]
    proc = subprocess.Popen(
        [sys.executable, "-c", TASK_WRAPPER, str(log_path), str(rc_path)] + command,
        cwd=str(HOME),
        env=os.environ.copy(),
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    task = {
        "id": task_id,
        "prompt": prompt,
        "model": model,
        "pid": proc.pid,
        "startedAt": int(time.time() * 1000),
        "logPath": str(log_path),
        "rcPath": str(rc_path),
    }
    tasks = _load_tasks()
    tasks.append(task)
    _save_tasks(tasks)
    return {"ok": True, "task": _task_view(task)}


def cmd_tasks_stop(args):
    task_id = args.get("id")
    tasks = _load_tasks()
    for task in tasks:
        if task.get("id") != task_id:
            continue
        pid = task.get("pid")
        if pid and _pid_alive(pid):
            try:
                os.killpg(os.getpgid(int(pid)), 15)
            except OSError:
                try:
                    os.kill(int(pid), 15)
                except OSError:
                    pass
            # The wrapper dies with its group before it can record an exit
            # status; write the signal so the row reads as stopped, not unknown.
            deadline = time.time() + 2
            while _pid_alive(pid) and time.time() < deadline:
                time.sleep(0.05)
            rc_path = Path(task.get("rcPath") or "")
            if str(rc_path) != "." and not rc_path.exists():
                try:
                    rc_path.write_text("-15", encoding="utf-8")
                except OSError:
                    pass
        return {"ok": True, "task": _task_view(task)}
    raise ValueError("no such task")


def cmd_tasks_remove(args):
    task_id = args.get("id")
    tasks = [task for task in _load_tasks() if task.get("id") != task_id]
    if len(tasks) == len(_load_tasks()):
        raise ValueError("no such task")
    _save_tasks(tasks)
    return {"ok": True}


COMMANDS = {
    "skills.list": cmd_skills_list,
    "skills.read": cmd_skills_read,
    "skills.delete": cmd_skills_delete,
    "skills.set_enabled": cmd_skills_set_enabled,
    "skills.install": cmd_skills_install,
    "skills.uninstall": cmd_skills_uninstall,
    "mcp.list": cmd_mcp_list,
    "mcp.add": cmd_mcp_add,
    "mcp.remove": cmd_mcp_remove,
    "mcp.toggle": cmd_mcp_toggle,
    "mcp.test": cmd_mcp_test,
    "memory.read": cmd_memory_read,
    "memory.add": cmd_memory_add,
    "memory.delete": cmd_memory_delete,
    "models.list": cmd_models_list,
    "models.set": cmd_models_set,
    "extract": cmd_extract,
    "tasks.list": cmd_tasks_list,
    "tasks.start": cmd_tasks_start,
    "tasks.stop": cmd_tasks_stop,
    "tasks.remove": cmd_tasks_remove,
}


def main():
    try:
        request = json.loads(sys.stdin.read() or "{}")
        if not isinstance(request, dict):
            raise ValueError("request must be a JSON object")
        command = request.get("cmd", "")
        handler = COMMANDS.get(command)
        if handler is None:
            raise ValueError("unknown command: %s" % command)
        result = handler(request)
        result.setdefault("cmd", command)
    except Exception as error:
        result = {"ok": False, "error": "%s: %s" % (type(error).__name__, error)}
    sys.stdout.write(json.dumps(result, ensure_ascii=False))
    sys.stdout.flush()


if __name__ == "__main__":
    main()
