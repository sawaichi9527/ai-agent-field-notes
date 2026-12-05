#!/usr/bin/env python3
"""probe-platform-toolsets.py — which platforms resolve to how many tools right now?

Answers the v0.23.6 feishu question ("is this platform's toolset silently empty?") by
running the install's OWN toolset resolver, so it reads the same code the gateway runs.
Run it from the hermes install directory:

    cd ~/.hermes/hermes-agent && .venv/bin/python <repo>/tools/linux/probe-platform-toolsets.py [profile]

With no argument it reads the global config (~/.hermes/config.yaml); with a profile name
it reads that profile's config. For every platform it prints the configured toolset
list (or the composite default), the toolset count, and the resolved tool count.

Exit code: 1 when a platform with an EXPLICIT platform_toolsets list resolves to 0
tools (a config that promises tools but delivers none — e.g. a typo'd toolset name, or
a composite whose plugin is not installed); 0 otherwise. Platforms WITHOUT an explicit
list whose composite resolves to 0 are printed with a "<-- EMPTY" flag but do not fail
the probe. The 2026-12-05 failure was the silent kind — no explicit list, composite
unregistered, 0 tools, no error — so read the EMPTY flags, not just the exit code.

Note on counts: the gateway's own path (_get_platform_tools) can add plugin/MCP
toolsets on top of the configured list, so the "tools" column may read higher than a
plain union of the configured entries (2026-12-06: feishu 29 via the gateway path vs
24 for the configured list alone). The signal is "non-empty and includes skills_list /
terminal", not the exact number.

Read-only. Needs: the hermes install's venv (tools.toolsets, hermes_cli.config).
"""
import os
import sys

PLATFORMS = [
    "cli", "feishu", "telegram", "discord", "whatsapp", "slack", "signal",
    "homeassistant", "qqbot", "teams", "google_chat", "yuanbao",
    "api-server", "cron",
]


def main() -> int:
    profile = sys.argv[1] if len(sys.argv) > 1 else None
    if profile:
        os.environ.setdefault(
            "HERMES_HOME", os.path.expanduser(f"~/.hermes/profiles/{profile}")
        )
    sys.path.insert(0, os.getcwd())
    try:
        from tools.toolsets import _get_platform_tools, resolve_toolset
        from hermes_cli.config import load_config_readonly
    except ModuleNotFoundError as e:
        print(f"cannot import hermes modules ({e}); run from the hermes install "
              f"directory with its venv python", file=sys.stderr)
        return 2

    cfg = load_config_readonly()
    pt = cfg.get("platform_toolsets") or {}
    platforms = list(PLATFORMS)
    for p in pt:  # include anything the config explicitly lists, even if unknown here
        if p not in platforms:
            platforms.append(p)

    print(f"config: {os.environ.get('HERMES_HOME', '~/.hermes (global)')}")
    print(f"{'platform':<16} {'toolsets':>8} {'tools':>6}  configured")
    explicit_empty = []
    empty_flags = []
    for plat in platforms:
        try:
            ts = _get_platform_tools(cfg, plat)
        except Exception as e:  # noqa: BLE001 - report and continue
            print(f"{plat:<16} {'ERR':>8} {'-':>6}  {repr(e)[:60]}")
            continue
        tools = set()
        for t in ts:
            try:
                tools.update(resolve_toolset(t))
            except Exception:  # noqa: BLE001
                pass
        configured = "explicit" if isinstance(pt.get(plat), list) else "default"
        flag = "  <-- EMPTY" if not tools else ""
        print(f"{plat:<16} {len(ts):>8} {len(tools):>6}  {configured}{flag}")
        if not tools:
            empty_flags.append(plat)
            if configured == "explicit":
                explicit_empty.append(plat)

    if empty_flags:
        print(f"\nEMPTY toolset(s): {', '.join(empty_flags)}")
        print("a platform that resolves to 0 tools makes its agent 'talk like it has"
              " tools' —")
        print("no error, no execution (cases/2026-12-05-hermes-v0236-feishu-toolsets-"
              "empty).")
        print("Fix: an explicit platform_toolsets.<platform> list, or register the"
              " composite toolset.")
    else:
        print("\nevery platform resolves to at least one tool.")

    if explicit_empty:
        print(f"\nFAIL: explicitly configured but empty: {', '.join(explicit_empty)}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())