"""live.py <forge> <inbox> <mailbox> <work directory> [--brief]: walks both services through a real Forge daemon of their own.

The daemon is an isolated instance under the work directory, and no model is called. The services are declared as their
documents declare them, with their binaries beside forge's. The workflow that asks the inbox is the `permit` of Inbox.md,
called without an agent around it. With `--brief` a check that looks for a rare interleaving repeats fewer times.
"""
import json, os, pathlib, random, re, shutil, signal, statistics, subprocess, sys, threading, time, unicodedata

WORK = pathlib.Path(sys.argv[4]).resolve()
FORGE, INBOX, MAILBOX = (str(WORK / "bin" / name) for name in ("forge", "inbox", "mailbox"))
HOME = WORK / "forge/x"
FILE, LETTERS = HOME / "state/inbox.json", HOME / "state/mailbox.json"
DOCUMENT = pathlib.Path(__file__).resolve().parent.parent / "document"
CONTRACT = "\n".join((DOCUMENT / name).read_text() for name in ("Inbox.md", "Mailbox.md"))
HELD, BATCHES, GONE = (10, 1, 40) if "--brief" in sys.argv[5:] else (100, 4, 100)
failures = []


def check(holds, what, detail=""):
    print(f"  [{'ok' if holds else 'FAIL'}] {what}", flush=True)
    if not holds:
        failures.append(what)
        print(f"         {str(detail)[:800]}", flush=True)


def note(what): print(f"  [note] {what}", flush=True)


def until(ready, seconds=15):
    end = time.time() + seconds
    while time.time() < end:
        found = ready()
        if found: return found
        time.sleep(0.05)
    return None


# The home of the instance
if len(str(HOME / "forged.sock")) >= 104: sys.exit("the work directory's path is too long for a socket")
shutil.rmtree(HOME, ignore_errors=True)
shutil.rmtree(WORK / "bin", ignore_errors=True)
(WORK / "bin").mkdir(parents=True)
for source, binary in zip(sys.argv[1:4], (FORGE, INBOX, MAILBOX)): shutil.copy2(source, binary)
for folder in ("document", "policy"): (HOME / folder).mkdir(parents=True)
(HOME / "policy/all.yaml").write_text('"*": ["*"]\n')
declared = "\n".join(re.findall(r"```toml\n(.*?)```", CONTRACT, re.S))
(HOME / "config.toml").write_text(re.sub(r"(working_directory = .*)", r"\1\nrestart_backoff_initial_milliseconds = 100\nrestart_backoff_maximum_milliseconds = 200", declared))

example = re.search(r"```yaml\n(.*?)```", CONTRACT, re.S).group(1)
(HOME / "document/agent.yaml").write_text(example)
permit = example[example.index("  permit:\n"):]
(HOME / "document/ask.yaml").write_text("""uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ command: String, group: String ]
    returns: Any
    failing: anything
    result: { call: { procedure: permit, arguments: { command: { ref: command }, group: { ref: group } } } }
""" + permit)
(HOME / "document/timed.yaml").write_text("""uses: [Forge]
procedures:
  main:
    access: public
    returns: Any
    failing: anything
    result: { call: { procedure: send, arguments: { service: inbox, timeout: 1, payload: { dictionary: { ask: { dictionary: { title: "timed", choices: [] } } } } } } }
""")
(HOME / "document/shell.yaml").write_text("""uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ script: String ]
    returns: String
    failing: anything
    result: { call: { procedure: shell, arguments: { command: [ /bin/sh, -c, { ref: script } ] } } }
""")

(HOME / "document/letter.yaml").write_text("""uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ payload: "Dictionary<String, Any>" ]
    returns: Any
    failing: anything
    result: { call: { procedure: send, arguments: { service: mailbox, payload: { ref: payload } } } }
""")

# The daemon
env = {k: v for k, v in os.environ.items() if not k.startswith(("CLAUDE", "FORGE_"))}
env |= {"XDG_CONFIG_HOME": str(WORK), "FORGE_INSTANCE": "x"}


def boot():
    """A daemon and the token it hands to whoever started it."""
    reader, writer = os.pipe()
    log = open(HOME / "daemon.log", "a")
    process = subprocess.Popen([FORGE, "serve", "--instance", "x"], env=env | {"FORGE_BOOTSTRAP_FD": str(writer)}, pass_fds=[writer], stdout=log, stderr=log, stdin=subprocess.DEVNULL)
    os.close(writer)
    token = os.read(reader, 4096).decode().strip()
    os.close(reader)
    if not token: sys.exit((HOME / "daemon.log").read_text())
    return process, token


daemon, token = boot()
env |= {"FORGE_ACCESS_TOKEN": token, "FORGE_BIN": FORGE}


def start(*command): return subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, text=True)
def run(*command): return subprocess.run(command, env=env, capture_output=True, stdin=subprocess.DEVNULL, text=True)
def forge(*arguments): return run(FORGE, *arguments)
def send(payload, *options): return forge("service", "send", "inbox", "--payload", json.dumps(payload), "--json", *options)
def ledger(): return json.loads(run(INBOX, "list", "--json").stdout or "{}")
def dispatch(path, **inputs): return start(FORGE, "workflow", "dispatch", path, "--json", "--inputs", json.dumps(inputs))
def result(process): return json.loads(process.communicate(timeout=30)[0] or "{}")
# A `Forge.ToolDecision` leaves a run as the fields of its case: `allow` has none, and `deny` its reason.
def allowed(outcome): return outcome.get("status") == "ok" and outcome.get("output") == {}
def denied(outcome): return (outcome.get("output") or {}).get("reason", "")
def opened(body): return until(lambda: next((q for q in ledger().get("open", []) if q.get("body") == body), None))
def closed(ident): return until(lambda: next((q for q in ledger().get("closed", []) if q["id"] == ident), None))
def registered(name="inbox"): return until(lambda: any(s["service"] == name for s in json.loads(forge("service", "list", "--json").stdout or '{"services": []}')["services"]))
def service_pid(name="inbox"): return next((s for s in json.loads(forge("service", "status", "--json").stdout or '{"services": []}')["services"] if s["name"] == name), {}).get("pid")


# What the mailbox answered, and None where the call failed.
def post(payload):
    answered = forge("service", "send", "mailbox", "--payload", json.dumps(payload), "--json")
    return json.loads(answered.stdout) if answered.returncode == 0 else None


def letter(to, text, **more): return post({"send": {"to": to, "text": text, **more}})
def take(name): return post({"take": {"name": name}})
def mail(): return json.loads(run(MAILBOX, "list", "--json").stdout)
# Each write puts another file in the place of the one before.
def version(): return LETTERS.stat().st_ino
def taking(name): return start(FORGE, "service", "send", "mailbox", "--json", "--payload", json.dumps({"take": {"name": name}}))
def together(*works):
    threads = [threading.Thread(target=work) for work in works]
    for thread in threads: thread.start()
    return threads


try:
    print("start")
    check(registered() and registered("mailbox"), "the daemon starts both by their bare names, and they register", (HOME / "daemon.log").read_text())
    described = forge("service", "describe", "inbox").stdout
    check(all(kind in described for kind in ("ask", "leave", "take", "withdraw", "list", "wait", "answer", "forget")), "describe shows the eight payloads", described)
    checked = forge("workflow", "check", str(HOME / "document/agent.yaml"))
    check(checked.returncode == 0, "the workflow of Inbox.md builds", checked.stdout + checked.stderr)

    print("ask, list, wait, answer")
    asked = dispatch("ask.yaml", command="git push", group="g")
    question = opened("git push")
    check(question and [c["id"] for c in question["choices"]] == ["allow", "deny"] and question["from"].get("root_id"), "list shows what a workflow asked with send, and from which run", question)
    text = run(INBOX, "list").stdout
    check(question["id"] in text and "| git push" in text and "allow: Allow" in text, "the terminal shows it", text)
    revision = ledger()["revision"]
    behind = json.loads(send({"wait": {"revision": revision - 1}}).stdout)
    check(behind["revision"] == revision, "a wait behind the revision returns at once", behind)
    waits = [start(FORGE, "service", "send", "inbox", "--json", "--payload", json.dumps({"wait": {"revision": revision}})) for _ in range(3)]
    time.sleep(1)
    check(all(w.poll() is None for w in waits) and asked.poll() is None, "waits at the revision, and the asker, are still waiting")
    answered = run(INBOX, "answer", question["id"], "allow", "--remember")
    check(answered.returncode == 0 and answered.stdout == "", "the terminal answers", answered)
    outcome = result(asked)
    check(allowed(outcome), "the workflow gets the answer", outcome)
    woken = [result(w) for w in waits]
    check(all(w.get("revision", 0) > revision and not w["open"] for w in woken), "every wait is told", woken)
    done = closed(question["id"])
    check(done["outcome"] == "answered" and done["answer"] == {"choice": "allow"} and done["answered_from"]["run_id"] == "" and "closed_at" in done, "closed keeps the answer, who gave it and when", done)
    late = run(INBOX, "answer", question["id"], "deny")
    check(late.returncode == 5 and "already closed" in late.stderr, "a second answer is refused", late)

    print("remember, forget")
    again = result(dispatch("ask.yaml", command="git push", group="g"))
    check(allowed(again), "the same subject of the group is answered at once", again)
    check(ledger()["closed"][-1]["remembered"] is True, "and closed as remembered", ledger()["closed"][-1])
    forced = dispatch("ask.yaml", command="git push --force", group="g")
    question = opened("git push --force")
    said = "오늘은 안 돼, café"
    run(INBOX, "answer", question["id"], "deny", "--text", said)
    outcome = denied(result(forced))
    check(outcome == unicodedata.normalize("NFC", said), "another subject is asked, and a text in Korean arrives as it was typed", outcome)
    check(send({"forget": {"group": "g"}}).returncode == 0 and not ledger()["remembered"], "forget drops the group")
    check(send({"forget": {"group": "g"}}).returncode == 5, "forgetting nothing is refused")

    print("a run that answers")
    script = f"""
{FORGE} workflow dispatch ask.yaml --async --inputs '{{"command": "rm -rf build", "group": "own"}}' > /dev/null
for i in $(seq 100); do id=$({INBOX} list --json | python3 -c 'import json,sys; print(next((q["id"] for q in json.load(sys.stdin)["open"] if q.get("body") == "rm -rf build"), ""))'); [ -n "$id" ] && break; sleep 0.05; done
{INBOX} answer "$id" allow 2>&1; echo "exit $?"
"""
    own = result(dispatch("shell.yaml", script=script))
    question = opened("rm -rf build")
    check("exit 5" in str(own.get("output")) and "not settled by a run" in str(own.get("output")) and question, "a run cannot answer what a run of its tree asked", own)
    # A schedule made inside the tree fires as a run of a new one.
    told = WORK / "escape"
    told.unlink(missing_ok=True)
    escape = f"""{FORGE} schedule create --after 1s --workflow shell.yaml --inputs '{{"script": "{INBOX} answer {question['id']} allow > {told}.part 2>&1; mv {told}.part {told}"}}'"""
    result(dispatch("shell.yaml", script=escape))
    until(told.exists)
    said = told.read_text() if told.exists() else "the schedule never fired"
    check("not settled by a run" in said and any(q["id"] == question["id"] for q in ledger()["open"]), "nor through a schedule it makes", said)
    check(run(INBOX, "answer", question["id"], "deny").returncode == 0, "and one outside every run still answers it")

    print("no one waits any more")
    asked = dispatch("ask.yaml", command="cancelled", group="g")
    question = opened("cancelled")
    forge("workflow", "cancel", question["from"]["run_id"])
    done = closed(question["id"])
    check(done and done["outcome"] == "unanswered" and "answer" not in done, "a cancelled run leaves its question unanswered", done)
    asked.communicate(timeout=30)
    timed = result(dispatch("timed.yaml"))
    check("timeout" in json.dumps(timed.get("error")) and until(lambda: ledger()["closed"][-1]["title"] == "timed") and ledger()["closed"][-1]["outcome"] == "unanswered", "so does a send whose timeout is over", timed)
    killed = start(FORGE, "service", "send", "inbox", "--payload", '{"ask": {"title": "killed", "body": "killed", "choices": []}}')
    question = opened("killed")
    killed.kill(); killed.communicate()
    check((closed(question["id"]) or {}).get("outcome") == "unanswered", "and a caller that is gone")

    print("a question no one waits for")
    def leave(title, **more): return json.loads(send({"leave": {"title": title, "choices": [{"id": "yes", "title": "Yes"}], "group": "night", **more}}).stdout)["id"]
    def answers(): return json.loads(send({"take": {"group": "night"}}).stdout)
    first, second, third = leave("first", body="more of it"), leave("second"), leave("third")
    run(INBOX, "answer", first, "yes")
    os.kill(service_pid(), signal.SIGKILL)
    until(lambda: (service_pid() or 0) and registered() and ledger().get("open"))
    check([q["id"] for q in ledger()["open"]] == [second, third] and [q["id"] for q in ledger()["answered"]] == [first], "a killed inbox comes back with what is open and what is answered", ledger()["open"])
    check(run(INBOX, "withdraw", third).returncode == 0 and closed(third)["outcome"] == "unanswered", "the terminal withdraws one")
    run(INBOX, "answer", second, "yes", "--text", "but late")
    check("answered, not taken yet" in run(INBOX, "list").stdout, "the terminal shows what waits to be taken")
    gone = start(FORGE, "service", "send", "inbox", "--payload", json.dumps({"take": {"group": "night"}}))
    gone.kill(); gone.communicate(); time.sleep(0.3)
    taken = answers()
    # The caller that was killed may have been given both before it was gone.
    check([a["title"] for a in taken["answers"]] in (["first", "second"], []) and answers()["answers"] == [], "each answer goes to one take, in the order they came", taken)
    done = closed(second)
    check(done["outcome"] == "answered" and done["left"] and done["answered_at"] and done["taken_from"], "and the question is closed with who took it", done)

    print("down and up again")
    asked = dispatch("ask.yaml", command="kept", group="g")
    question = opened("kept")
    run(INBOX, "answer", question["id"], "allow", "--remember"); result(asked)
    asked = dispatch("ask.yaml", command="left open", group="g")
    question, before = opened("left open"), ledger()
    forge("service", "shutdown", "inbox")
    outcome = denied(result(asked))
    check("no one could be asked" in outcome, "the asker is told, and the example denies", outcome)
    alone = denied(result(dispatch("ask.yaml", command="while down", group="g")))
    check("no one could be asked" in alone, "so does one that asks while the inbox is down", alone)
    down = run(INBOX, "list")
    check(down.returncode == 5 and down.stderr, "the terminal exits as forge does", down)
    forge("service", "run", "inbox"); registered()
    after = ledger()
    check(after["closed"][-1]["id"] == question["id"] and after["closed"][-1]["outcome"] == "unanswered" and not after["open"], "what was open is unanswered", after["closed"][-1])
    check(after["remembered"] == before["remembered"] and after["closed"][:-1] == before["closed"] and after["revision"] > before["revision"], "the rest is as it was", after)

    print("hundreds, and a kill in the middle")
    began = time.time()
    def flood(count, name):
        for number in range(count): send({"ask": {"title": f"{name} {number}", "body": "x" * 2000, "choices": []}}, "--async")
    threads = [threading.Thread(target=flood, args=(75, f"q{n}")) for n in range(4)]
    for thread in threads: thread.start()
    for thread in threads: thread.join()
    held = until(lambda: (lambda l: l if len(l.get("open", [])) == 300 else None)(ledger()))
    check(held, f"three hundred questions are held ({time.time() - began:.1f}s to send them)", len(ledger().get("open", [])))
    waits = [start(FORGE, "service", "send", "inbox", "--json", "--payload", json.dumps({"wait": {"revision": held["revision"]}})) for _ in range(20)]
    time.sleep(1.5)
    began = time.time()
    run(INBOX, "answer", held["open"][0]["id"], "--text", "one")
    answered_in = time.time() - began
    told = [result(w) for w in waits]
    check(all(len(w.get("open", [])) == 299 for w in told), f"an answer returns in {answered_in:.2f}s, and twenty waits are told in {time.time() - began:.2f}s")
    # The daemon gives a service up at its fifth crash in a row.
    readable = 0
    for round_number in range(4):
        flooding = threading.Thread(target=flood, args=(20, f"k{round_number}")); flooding.start()
        time.sleep(0.1)
        os.kill(service_pid(), signal.SIGKILL)
        readable += "revision" in json.loads(FILE.read_text())
        flooding.join(); registered()
    check(readable == 4 and ledger().get("revision"), "killed four times while questions came, the file reads and the inbox is back", readable)

    print("mailbox: send, list, take")
    described = forge("service", "describe", "mailbox").stdout
    check(all(kind in described for kind in ("send", "take", "list")), "describe shows the three payloads", described)
    said = "스키마는 v2 다\n> \"quoted\" 👍"
    sent = result(dispatch("letter.yaml", payload={"send": {"to": "atlas/review", "text": said, "name": "lane-2"}}))
    check(sent.get("output") == {"id": "l-1"}, "a workflow leaves a letter with send and gets its id", sent)
    waiting = mail()["waiting"]["atlas/review"][0]
    check(waiting["from"]["run"] and waiting["from"]["root"] and waiting["from"]["origin"]["kind"] and waiting["from"]["says"] == "lane-2", "list shows the run forge knows, what it says it is, and the origin", waiting)
    check("atlas/review" in run(MAILBOX, "list").stdout, "the terminal shows it")
    taken = result(dispatch("letter.yaml", payload={"take": {"name": "atlas/review"}})).get("output") or {}
    letters = taken.get("letters", [])
    check(len(letters) == 1 and letters[0]["text"] == said and set(letters[0]) == {"id", "from", "sent_at", "text"} and set(letters[0]["from"]) == {"run", "root", "says"}, "a workflow takes it, letter for letter, without the origin", taken)
    listed = mail()
    check(not listed["waiting"] and listed["delivered"][0]["to"] == "atlas/review" and listed["delivered"][0]["taken_from"]["run"], "it waits no more, and list says who took it", listed)
    letter("nobody", "left behind")
    emptied = run(MAILBOX, "take", "nobody")
    check(emptied.returncode == 0 and "| left behind" in emptied.stdout and not mail()["waiting"], "the terminal empties a name no one reads", emptied)
    check(mail()["delivered"][-1]["from"].keys() == {"origin"}, "a letter from outside every run names none", mail()["delivered"][-1])
    steps = re.search(r"```yaml\n(- let: kept.*?)```", CONTRACT, re.S).group(1)
    (HOME / "document/steps.yaml").write_text("uses: [Forge]\nprocedures:\n  main:\n    access: public\n    returns: Any\n    failing: anything\n    body:\n" + "".join(f"      {line}\n" for line in steps.splitlines()) + "    result: { ref: taken }\n")
    ran = result(dispatch("steps.yaml")).get("output") or {}
    check([entry["text"] for entry in ran.get("letters", [])] == ["The schema moved to v2."] and ran["remaining"] == 0, "the README's steps leave a letter and take it", ran)
    letter("async", "to no one")
    thrown = forge("service", "send", "mailbox", "--async", "--payload", json.dumps({"take": {"name": "async"}}))
    gone = until(lambda: mail()["delivered"][-1]["to"] == "async", 5)
    check(thrown.returncode == 0 and gone and "async" not in mail()["waiting"], "a take sent with --async delivers to no one", thrown)
    for binary, file, name in ((INBOX, FILE, "inbox"), (MAILBOX, LETTERS, "mailbox")):
        first = service_pid(name)
        try: second = subprocess.run([binary, "serve", "--file", str(file)], env=env, capture_output=True, stdin=subprocess.DEVNULL, text=True, timeout=10)
        except subprocess.TimeoutExpired as error: second = error
        check(getattr(second, "returncode", 0) == 1 and "kept by another process" in second.stderr and service_pid(name) == first and registered(name), f"a second {name} on the file says why and leaves, and the first goes on", second)
    refused = forge("service", "send", "mailbox", "--payload", json.dumps({"send": {"to": "a", "text": "x" * 8001}}))
    check(refused.returncode == 5 and "8001" in refused.stderr and not mail()["waiting"], "a letter of 8,001 is refused", refused)

    print("mailbox: hundreds sent and taken at once")
    sent, read, takes = [], [], []
    sending = threading.Event(); sending.set()
    def sender(number):
        for index in range(100): sent.append(letter("race", f"{number}/{index}")["id"])
    def taker():
        while True:
            last = not sending.is_set()
            answer = take("race")
            found = [entry["id"] for entry in answer["letters"]]
            takes.append(len(found)); read.extend(found)
            if last and not answer["remaining"]: return
            order.append(found == sorted(found, key=lambda ident: int(ident[2:])))
    order = []
    began = time.time()
    takers = together(taker, taker, taker)
    for thread in together(*[lambda number=number: sender(number) for number in range(4)]): thread.join()
    sending.clear()
    for thread in takers: thread.join()
    lost, twice = set(sent) - set(read), len(read) - len(set(read))
    check(len(set(sent)) == 400 and not lost and not twice and all(order), f"400 letters by four, taken by three: {len(lost)} lost, {twice} read twice", (lost, twice))
    note(f"{len(takes)} takes, {sum(1 for count in takes if not count)} of them empty, in {time.time() - began:.1f}s")

    print("mailbox: a take whose caller leaves")
    # Held still, the mailbox has the take and its cancellation both before it answers.
    mailbox, reached = service_pid("mailbox"), 0
    for number in range(HELD):
        name = f"held-{number}"
        letter(name, "x")
        # A caller killed before its call was out is tried again, and longer.
        for tried in range(1, 6):
            kept = version()
            os.kill(mailbox, signal.SIGSTOP)
            caller = taking(name)
            time.sleep(0.12 * tried)
            caller.kill(); caller.communicate()
            time.sleep(0.03)
            os.kill(mailbox, signal.SIGCONT)
            if until(lambda: version() != kept, 0.5): reached += 1; break
    returned = until(lambda: sum(name.startswith("held-") for name in mail()["waiting"]) == HELD, 5)
    check(returned and reached == HELD, f"cancelled before the answer: {reached} of {HELD} takes reached the mailbox, and all the letters wait", sum(name.startswith("held-") for name in mail()["waiting"]))
    for number in range(HELD): take(f"held-{number}")

    spent = []
    for _ in range(50):
        began = time.time(); take("empty"); spent.append(time.time() - began)
    usual = statistics.median(spent)
    note(f"a take of an empty name, `forge service send` and all: median {usual * 1000:.1f} ms, longest {max(spent) * 1000:.1f} ms")
    counted = {"read": 0, "taken and returned": 0, "never taken": 0, "delivered unread": 0, "nowhere": 0}
    for batch in range(BATCHES):
        got, touched = {}, set()
        for number in range(GONE):
            name = f"gone-{batch}-{number}"
            letter(name, "x")
            kept = version()
            caller = taking(name)
            time.sleep(random.uniform(0, usual * 1.3))
            caller.kill()
            got[name] = '"letters"' in caller.communicate()[0]
            time.sleep(0.05)
            if version() != kept: touched.add(name)
        time.sleep(1)
        now = mail()
        delivered = {entry["to"] for entry in now["delivered"]}
        for name, was_read in got.items():
            place = "read" if was_read else ("taken and returned" if name in touched else "never taken") if name in now["waiting"] else "delivered unread" if name in delivered else "nowhere"
            counted[place] += 1
            if name in now["waiting"]: take(name)
    check(not counted["nowhere"], f"killed at any moment of {BATCHES * GONE} takes: {counted}", counted)

    print("mailbox: killed, and up again")
    sent, tried, read, broken = [], [], [], []
    flooding = threading.Event(); flooding.set()
    def flood_letters(number):
        for index in range(45):
            text = f"kill {number}/{index}"
            tried.append(text)
            if letter("kill", text): sent.append(text)
            time.sleep(0.05)
    def drain():
        while flooding.is_set():
            found = take("kill")
            if found is None: broken.append(1); time.sleep(0.1)
            else: read.extend(entry["text"] for entry in found["letters"])
            time.sleep(0.05)
    flooders, drainer = together(*[lambda number=number: flood_letters(number) for number in range(4)]), together(drain)[0]
    for _ in range(4):
        time.sleep(0.5)
        victim = service_pid("mailbox")
        os.kill(victim, signal.SIGKILL)
        json.loads(LETTERS.read_text())
        until(lambda: service_pid("mailbox") not in (None, victim)); registered("mailbox")
    for thread in flooders: thread.join()
    flooding.clear(); drainer.join()
    now = mail()
    waits = [entry["text"] for entry in now["waiting"].get("kill", [])]
    delivered = [entry["text"] for entry in now["delivered"] if entry["to"] == "kill"]
    gone = set(sent) - set(waits) - set(delivered) - set(read)
    twice = len(read) - len(set(read)) + len(set(read) & set(waits))
    check(not gone and not twice, f"killed four times: {len(sent)} of {len(tried)} letters answered with an id, {len(gone)} of those gone, {twice} read twice", (gone, twice))
    note(f"{len(set(delivered) - set(read))} delivered to a take that was never answered, {len(set(waits + delivered + read) - set(sent))} kept without an answer, {len(broken)} takes failed")

    letter("after", "still here")
    before = mail()
    children = [service_pid("inbox"), service_pid("mailbox")]
    daemon.kill(); daemon.wait()
    def alive(pid):
        try: os.kill(pid, 0); return True
        except ProcessLookupError: return False
    check(until(lambda: not any(alive(pid) for pid in children)), "the daemon killed, both services leave with it", children)
    daemon, token = boot()
    env["FORGE_ACCESS_TOKEN"] = token
    registered("mailbox"); registered("inbox")
    check(mail() == before, "and with a new daemon the mailbox holds what it held", mail())
    take("after")

    print("mailbox: large")
    for number in range(100): letter("large", '"' * 8000)
    began = time.time(); letter("large", "one more"); grown = time.time() - began
    began = time.time(); large = [take("large") for _ in range(101)]; emptied = time.time() - began
    check([(len(answer["letters"]), answer["remaining"]) for answer in large] == [(1, 100 - number) for number in range(101)], f"a hundred letters of 8,000 quotes: one more takes {grown * 1000:.0f} ms, and they come one a take, {emptied * 10:.0f} ms each; the file is {LETTERS.stat().st_size // 1000} KB")

    print("a file that cannot be written")
    letter("kept", "before")
    before = mail()
    draft = pathlib.Path(f"{LETTERS}.draft"); draft.mkdir()
    refused = letter("kept", "while it cannot be")
    state = lambda name: next(s["state"] for s in json.loads(forge("service", "status", "--json").stdout)["services"] if s["name"] == name)
    given_up = until(lambda: state("mailbox") == "failed", 20)
    said = (HOME / "state/services/mailbox.log").read_text()
    check(refused is None and given_up and "cannot be written" in said, "the mailbox answers nothing, stops, and is given up after a few tries", (refused, said[-300:]))
    draft.rmdir(); forge("service", "run", "mailbox"); registered("mailbox")
    check(mail() == before, "run again, it holds what it had said it holds", mail()["waiting"])

    print("a file that does not read")
    forge("service", "shutdown", "inbox")
    broken = FILE.read_text()[:100]
    FILE.write_text(broken)
    forge("service", "run", "inbox")
    state = until(lambda: next(s for s in json.loads(forge("service", "status", "--json").stdout)["services"])["state"] == "failed", 20)
    said = (HOME / "state/services/inbox.log").read_text()
    check(state and FILE.read_text() == broken and "does not read" in said, "the inbox does not start, says why, and leaves the file", said[-400:])
finally:
    children = [pid for pid in (service_pid("inbox"), service_pid("mailbox")) if pid]
    daemon.send_signal(signal.SIGTERM)
    daemon.wait(20)
    time.sleep(0.5)
    left = subprocess.run(["pgrep", "-f", str(WORK / "bin")], capture_output=True, text=True).stdout.split()
    left += [pid for pid in children if subprocess.run(["ps", "-p", str(pid)], capture_output=True).returncode == 0]
    check(not left, "nothing is left running", left)

print(f"\n{len(failures)} failed" if failures else "\nall held")
sys.exit(1 if failures else 0)
