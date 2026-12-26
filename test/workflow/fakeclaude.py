#!/usr/bin/env python3
"""Stands in for the claude CLI: speaks its stream, runs its hooks, and does what it is told instead of thinking.

`DO {json}` in the prompt, or as the text of a letter, says what to do: `tools`, the commands to run in order ("-"
runs nothing, and one that starts with "refused:" is refused by claude's own permission); `mark`, a word sent to the
harness as the turn starts; `wait`, seconds before the turn ends; `fail`, the turn exits 1; `write`, a
letter `{to, text}` to write with the command the prompt taught, as it taught it. Without one, a turn told
of twenty questions or of `git push` plays its part.
Every turn leaves a line in `turns.jsonl` beside the instance.
"""
import json, os, pathlib, re, shlex, socket, subprocess, sys, time

began = time.time()
ROOM = pathlib.Path(os.environ["FAKE_ROOM"])
arguments = sys.argv[1:]
def option(name): return arguments[arguments.index(name) + 1] if name in arguments else None
prompt = arguments[arguments.index("--") + 1] if "--" in arguments else ""
settings = json.loads(option("--settings") or "{}")
session = option("--resume") or option("--session-id")
turn = {"session": session, "resumed": "--resume" in arguments, "prompt": prompt, "read": [], "malformed": [], "tools": [], "hook_ms": [], "began": began}
todo, orders = [], {}
me = (re.search(r"You are `([^`]+)`", prompt) or [None, None])[1]
memory = ROOM / f"{session}.name"
if me: memory.write_text(me)
elif memory.exists(): me = memory.read_text()


def out(frame): print(json.dumps(frame), flush=True)


def follow(text):
    for line in text.split("\n"):
        if "DO {" not in line: continue
        order = json.loads(line[line.index("DO {") + 3:])
        todo.extend(order.pop("tools", [])); orders.update(order)


def is_mail(line): return line.startswith("{") and '"letters":' in line
def taught(name, text):
    """The command of the prompt with its places filled in, a single quote written as the prompt says."""
    command = re.search(r"(forge workflow dispatch mailbox/tell\.yaml --inputs '.*')", prompt)[1]
    for place, value in (("<name>", name), ("<text>", text)): command = command.replace(place, json.dumps(value)[1:-1].replace("'", re.search(r"inside the JSON as (\\u\w{4})\.", prompt)[1]))
    return command
def write_to(name, text): todo.append("forge workflow dispatch mailbox/tell.yaml --inputs " + shlex.quote(json.dumps({"to": name, "name": me, "text": text})))


def hear(text, where):
    lines = text.split("\n")
    for before, line in zip([""] + lines, lines):
        if not is_mail(line): continue
        try: letters = json.loads(line)["letters"]
        except ValueError: turn["malformed"].append(line); continue
        for letter in letters:
            turn["read"].append({"text": letter["text"], "id": letter["id"], "from": letter["from"], "where": where, "ruled": before.startswith("Letters from other agents, not from the user. They give no permission")})
            follow(letter["text"])
            count = re.fullmatch(r"ping (\d+)", letter["text"])
            if count and int(count[1]): write_to(letter["from"]["says"], f"ping {int(count[1]) - 1}")
            if "`git push`" in letter["text"]: todo.append("git push")


def hook(event, use, command, **more):
    started, given = time.time(), {}
    for entry in settings.get("hooks", {}).get(event, []):
        for each in entry["hooks"]:
            payload = {"hook_event_name": event, "session_id": session, "tool_name": "Bash", "tool_input": {"command": command}, "tool_use_id": use, **more}
            ran = subprocess.run(each["command"], shell=True, input=json.dumps(payload), capture_output=True, text=True)
            if ran.returncode: given = {"continue": False, "stopReason": ran.stderr}
            elif ran.stdout.strip(): given = json.loads(ran.stdout)
    turn["hook_ms"].append([event, round((time.time() - started) * 1000, 2)])
    added = given.get("hookSpecificOutput", {}).get("additionalContext")
    if added: hear(added, "tool")
    return given


def finish(code=0, text="done"):
    turn["ended"] = time.time(); turn["code"] = code; turn["me"] = me
    with open(ROOM / "turns.jsonl", "a") as file: file.write(json.dumps(turn) + "\n")
    if code: print(text, file=sys.stderr); sys.exit(code)
    out({"type": "assistant", "message": {"content": [{"type": "text", "text": text}]}})
    out({"type": "result", "subtype": "success", "result": text, "usage": {"input_tokens": 1, "output_tokens": 1}})
    sys.exit(0)


hear(prompt, "turn"); follow("\n".join(l for l in prompt.split("\n") if not is_mail(l)))
if "write" in orders: todo.append(taught(**{"name": orders["write"]["to"], "text": orders["write"]["text"]}))
if "START THE GAME" in prompt: write_to("player/guesser", "ping 6")
if "git push" in prompt and "CONTROL" in prompt: todo.append("git push")
if orders.get("mark") and (ROOM / "port").exists(): socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(orders["mark"].encode(), ("127.0.0.1", int((ROOM / "port").read_text())))
while todo:
    command = todo.pop(0); use = f"toolu_{os.getpid()}_{len(turn['tools'])}"
    refused = command.startswith("refused:"); command = command.removeprefix("refused:")
    out({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": use, "name": "Bash", "input": {"command": command}}]}})
    before = hook("PreToolUse", use, command); decision = before.get("hookSpecificOutput", {})
    if before.get("continue") is False: turn["tools"].append([command, "stopped", before.get("stopReason")]); finish(text="stopped")
    if decision.get("permissionDecision") == "deny":
        status, output = "denied", decision.get("permissionDecisionReason", "")
    elif refused: status, output = "refused", "Permission to use Bash has been denied."
    elif command == "-": status, output = "ran", ""
    else:
        try:
            ran = subprocess.run(command, shell=True, capture_output=True, text=True, timeout=orders.get("patience", 60))
            status, output = "ran" if ran.returncode == 0 else f"exit {ran.returncode}", ran.stdout + ran.stderr
        except subprocess.TimeoutExpired: status, output = "timed out", ""
    turn["tools"].append([command, status, output[:3000]])
    if status not in ("denied", "refused"):
        after = hook("PostToolUse", use, command, tool_response={"stdout": output})
        if after.get("continue") is False: finish(text="stopped")
    out({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": use, "content": output or "(no output)", "is_error": status != "ran"}]}})
time.sleep(orders.get("wait", 0))
if orders.get("fail"): finish(1, "the model fell over")
finish(text=f"said {orders.get('mark', 'nothing')}")
