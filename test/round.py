"""round.py <folder of the binaries> <work directory> [section ...]: what no case of the specification can hold, and no model is called.

A case asks a daemon a few things in order. Here is what shows only over many tries or a process ended by force, what rests on
how a file is written, and what a shipped workflow does that no spec rules. Each section has a daemon of its own, and they go at once.
"""
import contextlib, json, os, pathlib, random, shutil, signal, socket, statistics, subprocess, sys, threading, time, traceback
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

PROJECT = pathlib.Path(__file__).resolve().parents[1]
BINARIES, WORK, CHOSEN = pathlib.Path(sys.argv[1]).resolve(), pathlib.Path(sys.argv[2]).resolve(), sys.argv[3:]
NASTY = ' "q" \\ ${x} \u2028\n한글 \U0001f44d'


def until(ready, seconds=30):
    end = time.time() + seconds
    while time.time() < end:
        found = ready()
        if found: return found
        time.sleep(0.02)
    return None


def together(work, items):
    with ThreadPoolExecutor(len(items)) as pool: return list(pool.map(work, items))


class Instance:
    """A daemon with what comes with Forge, whose claude is `agent-stub`. It is waited for until `services` are there."""
    def __init__(self, name, services):
        self.root, self.home = WORK / name, WORK / name / "forge/x"
        self.services, self.said, self.failures = services, [], []
        for folder in ("state", "policy"): (self.home / folder).mkdir(parents=True)
        shutil.copytree(PROJECT / "resource/workflow", self.home / "document")
        shutil.copy(PROJECT / "resource/policy/mailbox.yaml", self.home / "policy/mailbox.yaml")
        claude = self.root / "claude"
        claude.write_text(f'#!/usr/bin/env python3\nimport json, os, sys\nwith open("{self.root}/prompts", "a") as file: file.write(json.dumps(sys.argv[-1]) + "\\n")\n'
                          f'os.execv(sys.executable, [sys.executable, "{PROJECT}/test/agent-stub", *sys.argv[1:]])\n')
        claude.chmod(0o755)
        (self.home / "config.toml").write_text(f'[provider.claude]\nkind = "claude"\nexecutable = "{claude}"\n[permission.correspond]\nclaude = []\n')
        self.env = {k: v for k, v in os.environ.items() if not k.startswith(("CLAUDE", "FORGE_", "ANTHROPIC_"))} | {"XDG_CONFIG_HOME": str(self.root), "FORGE_INSTANCE": "x"}

    def check(self, holds, what, detail=""):
        self.said.append(f"  [{'ok' if holds else 'FAIL'}] {what}")
        if not holds: self.failures.append(what); self.said.append(f"         {str(detail)[:1000]}")
    def note(self, what): self.said.append(f"  [note] {what}")

    def serve(self, writer):
        with open(self.root / "daemon.log", "a") as log:
            self.daemon = subprocess.Popen([BINARIES / "forge", "serve"], env=self.env | {"FORGE_BOOTSTRAP_FD": str(writer)}, pass_fds=[writer], stdin=subprocess.DEVNULL, stdout=log, stderr=log)
        os.close(writer)
    def boot(self):
        reader, writer = os.pipe()
        self.serve(writer)
        with open(reader) as told: self.token = told.readline().strip()
        if not self.token: raise RuntimeError((self.root / "daemon.log").read_text())
        if not self.registered(): raise RuntimeError("a service did not register:\n" + (self.root / "daemon.log").read_text())
    def stop(self):
        self.daemon.send_signal(signal.SIGTERM)
        try: self.daemon.wait(20)
        except subprocess.TimeoutExpired: self.daemon.kill(); self.daemon.wait()

    def connect(self, method, **params):
        """A connection a request was sent on. Whoever closes it has left."""
        line = socket.socket(socket.AF_UNIX); line.settimeout(60); line.connect(str(self.home / "forged.sock"))
        line.sendall(json.dumps({"id": "1", "method": method, "params": params | {"token": self.token}}).encode() + b"\n")
        return line
    def answer(self, line):
        with line, line.makefile() as lines: return json.loads(lines.readline() or '{"error": "no answer"}')
    def ask(self, method, **params): return self.answer(self.connect(method, **params))
    def send(self, service, **payload): return self.ask("service.send", service=service, payload=payload).get("result")
    def run(self, path, **inputs): return self.ask("workflow.dispatch", path=path, inputs=inputs).get("result", {})
    def registered(self): return until(lambda: set(self.services) <= {s["service"] for s in self.ask("service.list")["result"]["services"]})
    def pid(self, service): return next(s.get("pid") for s in self.ask("service.status")["result"]["services"] if s["name"] == service)
    def state(self, service): return next(s["state"] for s in self.ask("service.status")["result"]["services"] if s["name"] == service)
    def letter(self, to, text): return (self.send("mailbox", send={"to": to, "text": text}) or {}).get("id")
    def take(self, name): return self.send("mailbox", take={"name": name})
    def mail(self): return self.send("mailbox", list={})
    def prompts(self):
        file = self.root / "prompts"
        return [json.loads(line) for line in file.read_text().splitlines()] if file.exists() else []

    def killed(self, service, times=4):
        """Ends the service by force and has it started again, and tells how often its file read."""
        readable = 0
        for _ in range(times):
            time.sleep(0.4); old = self.pid(service); os.kill(old, signal.SIGKILL)
            with contextlib.suppress(ValueError): json.loads((self.home / f"state/{service}.json").read_text()); readable += 1
            until(lambda: self.state(service) == "failed"); self.ask("service.run", name=service); self.registered()
        return readable


def race(x):
    """Letters sent and taken at once."""
    sent, takes, sending = [], [], threading.Event(); sending.set()
    def sender(number): sent.extend(x.letter("race", f"{number}/{index}") for index in range(250))
    def taker(_):
        while True:
            last = not sending.is_set(); taken = x.take("race"); takes.append([int(entry["id"][2:]) for entry in taken["letters"]])
            if last and not taken["remaining"]: return
    with ThreadPoolExecutor(3) as pool:
        takers = [pool.submit(taker, n) for n in range(3)]; together(sender, range(4)); sending.clear()
        for each in takers: each.result()
    read = Counter(f"l-{number}" for found in takes for number in found)
    lost, twice = set(sent) - set(read), [ident for ident, times in read.items() if times > 1]
    x.check(len(set(sent)) == 1000 and not lost and not twice, f"1000 letters by four, taken by three: {len(lost)} lost, {len(twice)} read twice", (list(lost)[:5], twice[:5]))
    x.check(all(found == sorted(found) for found in takes), "each take has them in the order they were sent")


def leaving(x, count=400):
    """Takes whose caller leaves at any moment. What such a take was given waits again."""
    spent = []
    for _ in range(50): began = time.time(); x.take("empty"); spent.append(time.time() - began)
    usual = statistics.median(spent); x.note(f"a take of an empty name: median {usual * 1000:.1f} ms, longest {max(spent) * 1000:.1f} ms")
    # Few enough that each is still among the takes the mailbox can take back.
    for batch in range(count // 100):
        names = [f"gone-{batch}-{number}" for number in range(100)]
        for name in names:
            x.letter(name, name); line = x.connect("service.send", service="mailbox", payload={"take": {"name": name}})
            time.sleep(random.uniform(0, usual * 1.5)); line.close()
        time.sleep(0.5); now = x.mail(); delivered = {entry["to"] for entry in now["delivered"]}
        nowhere = [name for name in names if name not in now["waiting"] and name not in delivered]
        x.check(not nowhere, f"{len(names)} callers left: {sum(name in now['waiting'] for name in names)} letters wait, {sum(name in delivered for name in names)} were delivered, {len(nowhere)} are nowhere", nowhere[:5])
        for name in names: x.take(name)


def killed(x):
    """The services ended by force under what is sent to them."""
    kept, read, unheard, busy = [], [], set(), threading.Event(); busy.set()
    def sender(number):
        for index in range(400):
            if not busy.is_set(): return
            if x.letter("kill", f"{number}/{index}"): kept.append(f"{number}/{index}")
            time.sleep(0.02)
    def asker(asked):
        while busy.is_set():
            left = x.send("inbox", leave={"title": "Which?", "choices": [], "group": "kill"})
            if left: asked.append(left["id"])
            time.sleep(0.02)
    def taker():
        while busy.is_set():
            taken = x.take("kill")
            if taken: read.extend(entry["text"] for entry in taken["letters"])
            # What the mailbox ended with may have been given, and is among the latest delivered.
            else: unheard.update(entry["text"] for entry in until(x.mail)["delivered"])
            time.sleep(0.05)
    asked = []
    with ThreadPoolExecutor(6) as pool:
        works = [pool.submit(sender, n) for n in range(4)] + [pool.submit(asker, asked), pool.submit(taker)]
        try: readable = together(x.killed, ["mailbox", "inbox"])
        finally: busy.clear()
        for each in works: each.result()
    x.check(readable == [4, 4], "each service ended four times, its file reads each time", readable)
    now = x.mail(); waits = [entry["text"] for entry in now["waiting"].get("kill", [])]
    gone = set(kept) - set(waits) - set(read) - unheard - {entry["text"] for entry in now["delivered"]}; twice = [text for text, times in Counter(read + waits).items() if times > 1]
    x.check(kept and not gone and not twice, f"{len(kept)} letters were answered with an id: {len(gone)} of them gone, {len(twice)} read twice", (list(gone)[:5], twice[:5]))
    opened = {entry["id"] for entry in x.send("inbox", list={})["open"]}
    x.check(asked and set(asked) <= opened, f"{len(asked)} questions were answered with an id, and each is open", list(set(asked) - opened)[:5])
    x.letter("after", "still here"); before = x.mail(); children = [x.pid("mailbox"), x.pid("inbox")]
    x.daemon.kill(); x.daemon.wait()
    def lives(pid): return subprocess.run(["ps", "-p", str(pid)], capture_output=True).returncode == 0
    x.check(until(lambda: not any(map(lives, children)), 10), "the daemon ended by force, the services leave with it", children)
    x.boot(); x.check(x.mail() == before, "and under a new one the mailbox holds what it held")


def many(x):
    """What hundreds cost, and that each who waits is told."""
    for number in range(300): x.send("inbox", leave={"title": f"{number}", "body": "x" * 2000, "choices": [], "group": "many"})
    held = x.send("inbox", list={}); waits = [x.connect("service.send", service="inbox", payload={"wait": {"revision": held["revision"]}}) for _ in range(20)]
    time.sleep(0.5); began = time.time(); x.send("inbox", answer={"id": held["open"][0]["id"], "text": "one"}); answered = time.time() - began
    told = [x.answer(line).get("result", {}) for line in waits]
    x.check(len(held["open"]) == 300 and all(len(each.get("open", [])) == 299 for each in told), "of 300 questions one is answered, and each of twenty who wait is told")
    x.note(f"the answer took {answered * 1000:.0f} ms, and the twenty were told in {(time.time() - began) * 1000:.0f} ms")
    for _ in range(100): x.letter("large", '"' * 8000)
    began = time.time(); x.letter("large", "one more"); grown = time.time() - began
    began = time.time(); taken = [x.take("large") for _ in range(101)]
    x.check([(len(each["letters"]), each["remaining"]) for each in taken] == [(1, 100 - n) for n in range(101)], "a hundred letters of 8000 quotes come one a take")
    x.note(f"one more took {grown * 1000:.0f} ms, and a take {(time.time() - began) * 10:.0f} ms")


def woken(x, rounds=10, lanes=4):
    """Letters told around the ends of turns. Each is read once, by the turn that goes or by one it opens."""
    told, outputs = [], []
    def letters(text): return [entry["text"] for line in text.split("\n") if line.startswith("{") and '"letters":' in line for entry in json.loads(line)["letters"]]
    def tell(name, text): time.sleep(random.uniform(0, 0.5)); told.append((text, x.run("mailbox:tell.yaml", to=name, text=text).get("status")))
    def lane(number):
        for turn in range(rounds):
            name, mark = f"researcher/race-{number}", f"race-{number}-{turn}"
            orders = json.dumps([{"mark": mark}, {"tool": "Bash"}, {"do": "sleep 0.1"}, {"tool": "Bash"}, {"tell": "read"}])
            with ThreadPoolExecutor(3) as pool:
                ran = pool.submit(x.run, "agent/researcher.yaml", prompt=orders, session=name)
                until(lambda: any(f'"mark": "{mark}"' in prompt for prompt in x.prompts()))
                for each in [pool.submit(tell, name, f"{mark}-{n}{NASTY}") for n in range(2)]: each.result()
                outputs.append(ran.result())
    together(lane, range(lanes))
    quiet = until(lambda: not x.ask("workflow.list_active")["result"]["runs"], 60)
    between = [text for ran in outputs if str(ran.get("output")).startswith("[") for entry in json.loads(ran["output"]) for added in entry["added"] for text in letters(added)]
    opening = [text for prompt in x.prompts() for text in letters(prompt)]
    read = Counter(between + opening); lost = [text for text, _ in told if not read[text]]; twice = [text for text, times in read.items() if times > 1]
    x.check(quiet and all(ran.get("status") == "ok" for ran in outputs) and all(status == "ok" for _, status in told), "every run ends well", [ran for ran in outputs if ran.get("status") != "ok"][:2])
    x.check(len(told) == rounds * lanes * 2 and not lost and not twice, f"{len(told)} letters told around the ends of {rounds * lanes} turns: {len(lost)} lost, {len(twice)} read twice", (lost[:3], twice[:3]))
    x.check(between and opening and not x.mail()["waiting"], f"{len(between)} were read between the calls of a turn and {len(opening)} as one opened, and none waits", x.mail()["waiting"])


def asking(x):
    """The block of `agent/builder.yaml`, which no spec rules: a command runs where a person allows it, and nowhere else."""
    def tries(word, choice=None):
        file = x.root / word; command = f"touch {file}"
        with ThreadPoolExecutor(1) as pool:
            ran = pool.submit(x.run, "agent/builder.yaml", session="builder/b", prompt=json.dumps([{"tool": "Bash", "input": {"command": command}, "run": True}, {"tell": "read"}]))
            if choice:
                question = until(lambda: next((q for q in x.send("inbox", list={})["open"] if q.get("body") == command), None), 15)
                x.check(question and question["group"] == "builder/b" and not file.exists(), f"{word}: the command is asked about first, under the name of the session", question)
                if question: x.send("inbox", answer={"id": question["id"], "choice": choice})
            return file.exists() if ran.result().get("status") == "ok" else ran.result()
    x.check(tries("denied", "deny") is False, "denied, it does not run")
    x.check(tries("allowed", "allow") is True, "allowed, it runs")
    x.ask("service.shutdown", name="inbox")
    x.check(tries("nobody") is False, "with no inbox to ask, it does not run")


def unread(x):
    """A daemon whose first token nobody reads."""
    x.stop(); reader, writer = os.pipe(); os.close(reader); x.serve(writer)
    def answers():
        try: return "result" in x.ask("daemon.status")
        except OSError: return False
    x.check(until(answers, 10) and x.daemon.poll() is None, "it serves though whoever started it left without the token", (x.root / "daemon.log").read_text()[-500:])


def unused(x):
    """A session no invoke has used for longer than the days it is kept."""
    for name in ("old", "new"): x.run("agent/researcher.yaml", prompt="hello", session=f"researcher/{name}")
    def names(): return [entry["name"] for entry in x.ask("session.list")["result"]["sessions"]]
    before = names(); x.stop()
    record = x.home / "state/sessions/researcher/old.json"
    record.write_text(json.dumps(json.loads(record.read_text()) | {"used_at": "2026-01-01T00:00:00Z"}))
    x.boot(); x.check(sorted(before) == ["researcher/new", "researcher/old"] and until(lambda: names() == ["researcher/new"], 5), "it is dropped as the daemon starts, and one used since is not", (before, names()))


def installed(x):
    """The packages that lie beside the binary are there, and none of them is in the configuration."""
    stands = until(lambda: next((status for status in [x.ask("daemon.status")["result"]] if status["state"] != "starting"), None))
    values = {value["key"]: value["value"] for value in stands["config"]["values"]}
    names = [folder.name for folder in (PROJECT / "resource/package").iterdir() if folder.is_dir()]
    x.check(stands["state"] == "ready" and names and all(f"package.{name}" in values for name in names), "the daemon is ready with every package that ships", (stands["state"], stands.get("reasons"), values))
    left = x.run("inbox:leave.yaml", to="ember/home", question="Which?")
    x.check([entry["id"] for entry in x.send("inbox", list={})["open"]] == [left.get("output", {}).get("id")], "a question is left in the inbox that came with it", left)
    x.check((x.home / "state/inbox.json").is_file(), "the inbox keeps what it holds in the state of the instance")


def stalled(x, count=300):
    """Readers of a stream that stop after its first line, while each step of the run tells of a megabyte."""
    def loud(name, steps):
        step = '{ call: { procedure: shell, arguments: { command: [ /bin/sh, -c, "yes | head -c 1000000" ] } } }'
        (x.home / f"document/{name}.yaml").write_text("uses: [Forge]\nprocedures:\n  main:\n    access: public\n    returns: Any\n    failing: anything\n    body:\n" + f"      - value: {step}\n" * steps + "    result: done\n")
        return f"{name}.yaml"
    def followed(path): line = x.connect("workflow.dispatch_stream", path=path).makefile(); return json.loads(line.readline())["result"]["run_id"], line
    def rest(line):
        """The whole lines left of a stream, whose connection stays open after the result."""
        told = []
        for text in line:
            if not text.endswith("\n"): break
            told.append(json.loads(text))
            if told[-1]["kind"] == "workflow.result": break
        return told
    def whole(lines, steps): return sum(line.get("event") == "step.completed" for line in lines) == steps and lines[-1].get("result", {}).get("status") == "ok"
    def highest(run):
        """What the run ended with, and the most megabytes the daemon took until then."""
        most = 0
        while True:
            most = max(most, int(subprocess.run(["ps", "-o", "rss=", "-p", str(x.daemon.pid)], capture_output=True, text=True).stdout) // 1000)
            row = next(iter(x.ask("workflow.watch", run_id=run)["result"]["runs"]), {})
            if row.get("state") == "ended": return row["status"], most
            time.sleep(0.05)
    long, short = loud("long", count), loud("short", 20)
    _, alone = highest(x.ask("workflow.dispatch", path=long, **{"async": True})["result"]["run_id"])
    run, line = followed(long)
    with ThreadPoolExecutor(1) as pool: beside = pool.submit(lambda: rest(followed(short)[1])); status, most = highest(run)
    x.note(f"the daemon took {alone} MB at most with no reader, and {most} MB with one that stopped")
    x.check(status == "ok" and most - alone < 150, f"{count} MB told to a reader that stopped: the run ends well, and the daemon does not hold them", (status, alone, most))
    x.check(whole(beside.result(), 20), "whoever reads beside it is told of every step and of the result")
    left = rest(line); x.check(left and not any(each["kind"] == "workflow.result" for each in left), "the stream it left ends with no result", left[-1:])
    def logged(): return [entry for entry in map(json.loads, (x.home / "log/forge.log.jsonl").read_text().splitlines()) if run in (entry.get("run_id"), entry.get("payload", {}).get("run_id"))]
    x.check(until(lambda: sum(entry["kind"] == "step.completed" for entry in logged()) == count, 10), "the log has every step of the run", Counter(entry["kind"] for entry in logged()))
    run, line = followed(short); status, _ = highest(run); time.sleep(1)
    x.check(status == "ok" and whole(rest(line), 20), "a reader that pauses past the end of 20 MB is told all of it")
    command = subprocess.Popen([BINARIES / "forge", "workflow", "dispatch", long, "--stream"], env=x.env | {"FORGE_ACCESS_TOKEN": x.token}, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    status, _ = highest(json.loads(command.stdout.readline())["result"]["run_id"]); _, said = command.communicate(timeout=30)
    x.check(status == "ok" and command.returncode == 5, "`forge workflow dispatch --stream` whose output nobody read exits with 5, and its run ends well", (status, command.returncode, said))


def apart(x):
    """What `tool/instance.sh` runs, asked for by a caller whose variables lead to this daemon."""
    caller = x.env | {"HOME": str(x.root), "FORGE_SOCKET": str(x.home / "forged.sock"), "FORGE_ACCESS_TOKEN": x.token}
    def tool(folder, script): return subprocess.run([PROJECT / "tool/instance.sh", folder, "/bin/sh", "-c", script], env=caller, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    def lives(pid): return subprocess.run(["ps", "-p", str(pid)], capture_output=True).returncode == 0
    reached = json.loads(subprocess.run([BINARIES / "forge", "status", "--json"], env=caller, capture_output=True, text=True).stdout)["daemon"]
    x.check(reached["pid"] == x.daemon.pid, "the caller's own `forge` speaks to this daemon", reached)
    ran = tool(BINARIES, 'forge serve > /dev/null 2>&1 & forge status --wait > /dev/null; echo "$HOME"; forge status --json; exit 7')
    home, _, told = ran.stdout.partition("\n"); inside = json.loads(told or "{}").get("daemon", {})
    x.check(inside.get("socket") == f"{home}/.config/forge/default/forged.sock" and inside["pid"] != x.daemon.pid, "what the tool runs speaks to the one it started, in a home of its own", (ran.stdout[:300], ran.stderr))
    x.check(ran.returncode == 7 and home and not os.path.exists(home) and not lives(inside.get("pid", 0)), "it exits as its command does, and the daemon and the home are gone with it", (ran.returncode, home, ran.stderr))
    home = tool(BINARIES, 'forge serve > /dev/null 2>&1 & echo "$HOME"').stdout.strip(); time.sleep(2)
    x.check(home and not os.path.exists(home), "a daemon the command leaves as it starts is ended as well, and makes no home again", home)
    leads = x.root / "leads"; leads.mkdir(); (leads / "forge").write_text(f'#!/bin/sh\nFORGE_SOCKET="{x.home}/forged.sock" exec "{BINARIES}/forge" "$@"\n'); (leads / "forge").chmod(0o755)
    ran = tool(leads, f'touch "{x.root}/went"')
    x.check(ran.returncode == 1 and str(x.home) in ran.stderr and not (x.root / "went").exists(), "where a daemon answers before the command, the command is not run", (ran.returncode, ran.stderr))


SECTIONS = {race: ["mailbox"], leaving: ["mailbox"], killed: ["mailbox", "inbox"], many: ["mailbox", "inbox"], woken: ["mailbox"], asking: ["mailbox", "inbox"], unread: [], unused: ["mailbox"], installed: [], stalled: [], apart: []}


def held(section):
    began, x = time.time(), Instance(section.__name__, SECTIONS[section])
    try: x.boot(); section(x)
    except Exception: x.check(False, f"{section.__name__} came to its end", traceback.format_exc()[-1000:])
    finally:
        if hasattr(x, "daemon"): x.stop()
    print(f"\n{section.__name__}: {section.__doc__.strip()} ({time.time() - began:.0f}s)\n" + "\n".join(x.said), flush=True)
    return x.failures


failures = sum(together(held, [section for section in SECTIONS if not CHOSEN or section.__name__ in CHOSEN]), [])
print(f"\n{len(failures)} failed", *failures, sep="\n  - " if failures else ""); sys.exit(bool(failures))
