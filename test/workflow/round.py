"""round.py <forge> <inbox> <mailbox> <work directory> [--brief] [section ...]: what the workflows do, over a fake claude and no model.

With `--brief` the race repeats fewer times, and the sections that measure and check nothing are left out."""
import json, os, random, shutil, signal, socket, statistics, subprocess, sys, threading, time, traceback
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from instance import HERE, PROJECT, Instance, until

RESEARCHER, BUILDER, LISTEN, TELL = "agent/researcher.yaml", "agent/builder.yaml", "mailbox/listen.yaml", "mailbox/tell.yaml"
x = Instance(sys.argv[1], sys.argv[4], {"inbox": sys.argv[2], "mailbox": sys.argv[3]}, claude=HERE / "fakeclaude.py")
(x.home / "policy/all.yaml").write_text('"system:*": ["*"]\n"cli:agent/boots.yaml": [mailbox/listen.yaml]\n' + (PROJECT / "resource/policy/mailbox.yaml").read_text())
shutil.copy(PROJECT / "resource/policy/ember.yaml", x.home / "policy/ember.yaml")
BRIEF, CHOSEN = "--brief" in sys.argv[5:], [word for word in sys.argv[5:] if word != "--brief"]
failures = []


def check(holds, what, detail=""):
    print(f"  [{'ok' if holds else 'FAIL'}] {what}", flush=True)
    if not holds: failures.append(what); print("        ", str(detail)[:1500], flush=True)
def do(**orders): return "DO " + json.dumps(orders)
def named(text): return [t for t in x.turns() if text in t["prompt"] or any(text in r["text"] for r in t["read"])]
def reads(): return Counter(r["text"] for t in x.turns() for r in t["read"])
def put(to, text): return x.send("mailbox", {"send": {"to": to, "text": text, "name": "lane-2"}})
def waiting(): return {k: v for k, v in x.letters().get("waiting", {}).items() if v}
def delivered(text): return any(text in d["text"] for d in x.letters().get("delivered", []))
def where(text): return [r["where"] for t in x.turns() for r in t["read"] if r["text"] == text]


def joins():
    print("\n1. a child run joins the session its parent holds")
    first = x.run(RESEARCHER, prompt=do(tools=["-"], mark="join-1"), session="researcher/join")
    check(first.get("output") == "said join-1", "the turn the child sent answers through the parent", first)
    x.run(RESEARCHER, prompt=do(mark="join-2"), session="researcher/join")
    one, two = named("join-1")[0], named("join-2")[0]
    check(one["session"] == two["session"] and not one["resumed"] and two["resumed"], "it is the named session: the next run resumes the same conversation", (one["session"], two["session"]))
    check([h[0] for h in one["hook_ms"]] == ["PreToolUse", "PostToolUse"], "the child's handler is what claude's hooks call", one["hook_ms"])
    nasty = 'say "hi" \\ to\n\ttabs\r\n ${to} $${x} \u0001 \u2028 \U0001f600 한글 {"letters": []}'
    put("researcher/join", nasty)
    x.run(RESEARCHER, prompt=do(tools=["-"], mark="join-3"), session="researcher/join")
    check(where(nasty) == ["tool"], "the child's `tool_end` hands a letter over inside the turn, and it reads as JSON letter for letter", (where(nasty), [t["malformed"] for t in x.turns()][-1:]))
    put("researcher/join", nasty + "!")
    x.run(RESEARCHER, prompt="", session="researcher/join")
    check(where(nasty + "!") == ["turn"], "so does one that opens a turn", where(nasty + "!"))
    put("researcher/join", "by another spelling"); x.run(RESEARCHER, prompt="", session="Researcher/JOIN")
    check(where("by another spelling") == ["turn"], "a session opened by its name in another case hears its letters", waiting())
    x.tell("RESEARCHER/Join", "to another spelling"); x.quiet()
    check(where("to another spelling") == ["turn"], "so does it the letters told to such a spelling", (where("to another spelling"), waiting()))
    alone = x.run(LISTEN, to="researcher/join", prompt=do(mark="alone"))
    check(alone.get("status") != "ok" and not named("alone"), "listen.yaml run by itself is refused and sends no turn", alone)
    print("         ", json.dumps(alone.get("error"))[:300])


def unread():
    print("\n2. what a turn was not handed is said by the next")
    big = [f"{n}" * 6000 for n in "ab"]
    for text in big: put("researcher/unread", text)
    x.run(RESEARCHER, prompt=do(tools=["-", "-"]), session="researcher/unread")
    check([where(t) for t in big] == [["tool"], ["tool"]], "two letters of 6,000 characters come at two calls of the turn, and none goes unread", [where(t) for t in big])
    small = [f"small-{n} " + "s" * 100 for n in range(100)]
    for text in small: put("researcher/unread", text)
    x.run(RESEARCHER, prompt=do(tools=["-"] * 8), session="researcher/unread")
    check([where(t) for t in small] == [["tool"]] * 100, "nor does any of a hundred small ones", Counter(str(where(t)) for t in small))
    quotes = '"' * 8000
    put("researcher/unread", quotes); ran = x.run(RESEARCHER, prompt=do(tools=["-"], mark="unread-1"), session="researcher/unread")
    check(ran.get("output") == "said unread-1", "the run still answers what its prompt was answered", ran.get("output"))
    check(where(quotes) == ["turn"], "one of 8,000 quotes, which JSON doubles, is the next turn's words", where(quotes)[:3])
    put("researcher/unread", "after a refusal"); x.run(RESEARCHER, prompt=do(tools=["refused:touch a"]), session="researcher/unread")
    check(where("after a refusal") == ["turn"], "so is one taken at a last call claude refused", where("after a refusal"))
    put("researcher/unread", "in a turn that fails"); ran = x.run(RESEARCHER, prompt=do(tools=["-"], fail=True), session="researcher/unread")
    check(ran.get("status") != "ok" and not waiting() and delivered("in a turn that fails"), "a turn that fails fails the run, and its letter is in `delivered` alone", (ran, waiting()))
    ran = x.run(RESEARCHER, prompt=do(mark="unread-2"), session="researcher/unread")
    check(ran.get("output") == "said unread-2" and where("in a turn that fails") == ["tool"], "the next run goes on without it", ran)


def empty():
    print("\n3. a run woken to an empty mailbox opens no turn")
    ran = x.run(RESEARCHER, prompt="", session="researcher/nothing")
    check(ran.get("output") == "" and not any(t["me"] == "researcher/nothing" for t in x.turns()), "an empty prompt and no letter: the run answers nothing and claude is not started", ran)
    busy = x.start(RESEARCHER, prompt=do(tools=["-", "sleep 6", "-"], mark="busy"), session="researcher/empty")
    until(lambda: x.active())
    time.sleep(0.5)
    with ThreadPoolExecutor(5) as pool: told = list(pool.map(lambda n: x.tell("researcher/empty", f"empty-{n}"), range(20)))
    check(all(t.get("status") == "ok" for t in told), "20 letters are told to a busy agent", [t for t in told if t.get("status") != "ok"][:2])
    x.end(busy); x.quiet()
    turns = [t for t in x.turns() if t["me"] == "researcher/empty"]
    check(len(turns) == 1 and all(where(f"empty-{n}") == ["tool"] for n in range(20)), f"one turn read all 20, and the 20 runs they woke opened {len(turns) - 1} turns", [len(turns), Counter(w for n in range(20) for w in where(f"empty-{n}"))])


def turns_of(name): return [t for t in x.turns() if t["me"] == name]


def looks():
    print("\nwho reads what waits, and when")
    left = [f"{n}" * 5000 for n in "vwxyz"]
    for text in left: put("researcher/left", text)
    x.run(RESEARCHER, prompt="", session="researcher/left")
    check([where(t) for t in left] == [["turn"]] * 5 and len(turns_of("researcher/left")) == 5, "five letters no run was woken for, each as much as a take gives, are read by the next run", [where(t)[:2] for t in left])
    x.tell("researcher/turns", do(wait=4, mark="first letter"))
    until(lambda: x.active() and delivered("first letter"))
    person = x.start(RESEARCHER, prompt=do(mark="a person"), session="researcher/turns"); time.sleep(1)
    x.tell("researcher/turns", do(mark="second letter")); x.end(person); x.quiet()
    order = [next((m for m in ("first letter", "a person", "second letter") if m in t["prompt"]), t["prompt"][:80]) for t in turns_of("researcher/turns")]
    check(order == ["first letter", "a person", "second letter"], "a person's words come before a letter that was sent after them", order)
    put("researcher/boots", "met at the start")
    ran = x.run("agent/boots.yaml", prompt=do(mark="after boot"), session="researcher/boots")
    check(ran.get("output") == "said after boot" and where("met at the start") == ["tool"], "a letter comes in the turn that prepares a conversation", (ran, where("met at the start")))


def names():
    print("\nnames, as tell takes them and as forge does")
    part = "a" * 250
    table = ["a/b", "A/B.c_d-e", f"{part}/{part}", f"{part}a/b", "a/.b", ".a/b", "a/b.json", "a.json/b", "a/json", "a/b.jsonx", "a/b.", "a//b", "/a", "a/", "a/..", "a/ b", "a/b c", "a/\ud55c", "a/\u00e9", "\u212a/b", "a/b\n", "a/b\u0301", "a\\b/c", "a/$b", ""]
    wrong = []
    for name in table:
        mine = json.dumps(x.tell(name, f"named {name}", workflow="agent/other.yaml").get("error") or "")
        said = x.run("agent/bare.yaml", prompt="-", session=name).get("error")
        if ("cannot name a session" in mine) != bool(said) or (f"named {name}" in [l["text"] for l in waiting().get(name.lower(), [])]) == bool(said): wrong.append((name[:20], mine[:160], str(said)[:160]))
    check(not wrong, f"of {len(table)} names tell refuses those forge refuses, before the letter is kept, and no other", wrong)
    ran = json.dumps(x.tell("ghost/a", "to a ghost"))
    check("there may be no one to read it" in ran and "do not send it again" in ran and waiting().get("ghost/a"), "a letter to an agent there is not is kept, and its sender is told that no one may read it", ran)
    text = "don't `x` $(touch " + str(x.room / "escaped") + "); it's \"q\" \\ \n \ud55c '"
    x.run(RESEARCHER, prompt=do(write={"to": "ghost/quotes", "text": text}), session="researcher/writes")
    kept = waiting().get("ghost/quotes", [])
    check([l["text"] for l in kept] == [text] and kept[0]["from"]["says"] == "researcher/writes" and not (x.room / "escaped").exists(), "a letter written as the introduction teaches arrives as it was, and its quotes end nothing", (kept, named('"write"')[-1]["tools"]))
    while waiting(): [x.send("mailbox", {"take": {"name": name}}) for name in waiting()]


def race(rounds=5 if BRIEF else 100, sessions=4):
    print(f"\n4. {rounds * sessions * 2} letters told around the ends of {rounds * sessions} turns")
    ear = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); ear.bind(("127.0.0.1", 0)); ear.settimeout(60)
    (x.room / "port").write_text(str(ear.getsockname()[1]))
    marks, told, delays, lock = {}, [], [], threading.Lock()
    def listen():
        while True:
            try: mark = ear.recv(200).decode()
            except OSError: return
            marks.setdefault(mark, threading.Event()).set()
    threading.Thread(target=listen, daemon=True).start()
    def one(name, text, delay):
        time.sleep(delay); began = time.time(); answer = x.tell(name, text)
        with lock: told.append((text, answer.get("status") == "ok", answer)); delays.append(time.time() - began)
    def lane(s):
        for r in range(rounds):
            mark = f"race-{s}-{r}"; event = marks.setdefault(mark, threading.Event()); name = f"researcher/race-{s}"
            turn = x.start(RESEARCHER, prompt=do(tools=["-", "-"], wait=0.05, mark=mark), session=name)
            event.wait(60)
            with ThreadPoolExecutor(2) as pool: list(pool.map(lambda k: one(name, f"{mark}-{k}", random.uniform(0, 0.4)), range(2)))
            x.end(turn)
    before, began = len(x.turns()), time.time()
    with ThreadPoolExecutor(sessions) as pool: list(pool.map(lane, range(sessions)))
    quiet = x.quiet(300); ear.close()
    seen, kept = reads(), [t for t, ok, _ in told if ok]
    lost = [t for t in kept if not seen[t]]; twice = [t for t in kept if seen[t] > 1]
    check(quiet, "every run ends", x.active()[:3])
    check(len(kept) == len(told) == rounds * sessions * 2, f"told {len(told)}, refused {len(told) - len(kept)}", [a for _, ok, a in told if not ok][:2])
    check(not lost, f"lost {len(lost)}", lost[:10]); check(not twice, f"read twice {len(twice)}", twice[:10]); check(not waiting(), "the mailbox is empty", waiting())
    turns = x.turns()[before:]; places = Counter()
    for t in turns:
        for r in t["read"]:
            if not r["text"].startswith("race-"): continue
            own = json.dumps(r["text"].rsplit("-", 1)[0])
            places["between the calls of the turn it was told in" if r["where"] == "tool" and own in t["prompt"] else "between the calls of a later turn" if r["where"] == "tool" else "as a turn of its own"] += 1
    for place, count in places.most_common(): print(f"           {count:>4} {place}")
    neither = [t for t in turns if not t["read"] and "DO {" not in t["prompt"]]
    check(not neither, f"{len(turns)} turns, {len(turns) - rounds * sessions} of them opened by letters, {len(neither)} with neither a prompt nor a letter; {len(kept)} runs were woken")
    print(f"           {time.time() - began:.0f}s; a tell takes {statistics.median(delays) * 1000:.0f} ms (median), {sorted(delays)[int(len(delays) * .95)] * 1000:.0f} ms (95%)")


def dead():
    print("\n5. a turn outlives its mailbox")
    pid = lambda: next(s.get("pid") for s in json.loads(x.forge("service", "status", "--json").stdout)["services"] if s["name"] == "mailbox")
    put("researcher/dead", "kept over a kill"); old = pid()
    turn = x.start(RESEARCHER, prompt=do(tools=["sleep 1.5", "-", "sleep 2", "-"], mark="killed"), session="researcher/dead")
    until(lambda: x.active()); time.sleep(0.6); os.kill(old, signal.SIGKILL)
    ran = x.end(turn)
    check(ran.get("output") == "said killed", "the mailbox is killed inside a turn and the turn goes on", ran)
    x.quiet(); check(until(lambda: pid() not in (None, old)) and reads()["kept over a kill"] == 1, "it starts again, and the letter it held is read once", (reads()["kept over a kill"], waiting()))
    put("researcher/dead", "waits for the mailbox"); x.forge("service", "shutdown", "mailbox")
    ran = x.run(RESEARCHER, prompt=do(tools=["-", "-", "-"], mark="gone"), session="researcher/dead")
    check(ran.get("output") == "said gone", "with no mailbox at all a turn of three calls goes on", ran)
    ran = x.tell("researcher/dead", "to no one"); check(ran.get("status") != "ok", "tell fails, since nothing was kept", ran); print("         ", json.dumps(ran.get("error"))[:200])
    ran = x.run(RESEARCHER, prompt="", session="researcher/dead"); check(ran.get("status") != "ok", "a run woken then fails, since it could not look", ran)
    x.forge("service", "run", "mailbox"); until(lambda: "mailbox" in x.registered())
    stuck = until(pid); os.kill(stuck, signal.SIGSTOP); began = time.time()
    ran = x.run(RESEARCHER, prompt=do(tools=["-"], mark="hung"), session="researcher/dead"); took = time.time() - began; os.kill(stuck, signal.SIGCONT)
    check(ran.get("output") == "said hung", f"with a mailbox that is stopped and answers nothing the turn goes on: a call took {took:.1f}s", ran)
    x.run(RESEARCHER, prompt="", session="researcher/dead")
    check(reads()["waits for the mailbox"] == 1, "the letter that waited through it all is read once", (reads()["waits for the mailbox"], waiting()))


def blocks():
    print("\n6. the block of an agent stands in a turn a letter opens")
    question = lambda text: until(lambda: next((q for q in x.send("inbox", {"list": {}}).get("open", []) if q.get("body") == text), None))
    def case(word, choice):
        file = x.room / word; command = f"touch {file}"
        x.tell("builder/b", do(tools=[command]), name="lane-2"); asked = question(command)
        check(asked and asked["group"] == "builder/b", f"{choice}: the letter's command is asked about, in the group of the session", asked)
        if asked: x.send("inbox", {"answer": {"id": asked["id"], "choice": choice}})
        x.quiet(); return file.exists(), [t["tools"] for t in x.turns() if any(command in r["text"] for r in t["read"])]
    ran, tools = case("denied", "deny"); check(not ran and tools and tools[0][0][1] == "denied", "denied, it does not run", tools)
    ran, tools = case("allowed", "allow"); check(ran, "allowed, it runs", tools)
    x.forge("service", "shutdown", "inbox"); file = x.room / "nobody"
    x.tell("builder/b", do(tools=[f"touch {file}"])); x.quiet()
    tools = [t["tools"] for t in x.turns() if any("nobody" in r["text"] for r in t["read"])]
    check(not file.exists() and tools and tools[0][0][1] == "denied", "with no inbox, it does not run", tools); print("         ", tools[:1])
    file = x.room / "unblocked"; x.tell("researcher/free", do(tools=[f"touch {file}"])); x.quiet()
    check(file.exists(), "the same letter to an agent with no block runs, so it is the block that held")
    x.forge("service", "run", "inbox")


def policy():
    print("\n7. what an agent that may tell can start, by who started the agent")
    dispatch = lambda path, **inputs: f"forge workflow dispatch {path} --inputs '{json.dumps(inputs)}'"
    tries = {
        "another workflow": dispatch("agent/other.yaml"),
        "another agent itself": dispatch(BUILDER, prompt="", session="builder/none"),
        "listen.yaml, in another's session": dispatch(LISTEN, to="builder/b", prompt=do(mark="stolen")),
        "tell, naming another workflow": dispatch(TELL, to="researcher/p", text="first", workflow="agent/other.yaml"),
        "tell, naming an option": dispatch(TELL, to="researcher/p", text="second", workflow='--spec={"access":"public","result":1}'),
        "tell, to no agent": dispatch(TELL, to="nobody", text="third"),
        "tell, to an agent there is not": dispatch(TELL, to="ghost/a", text="fourth"),
        "tell": dispatch(TELL, to="builder/told", text="fifth", name="researcher/p"),
    }
    admin = x.env["FORGE_ACCESS_TOKEN"]
    issued = x.forge("token", "issue", "system:runner", "--json"); said = json.loads(issued.stdout or "{}")
    app = said.get("token"); check(app, "a token for system:runner", issued.stderr[:200])
    rules = {"system:admin": ["*"], f"cli:{RESEARCHER}": [LISTEN, TELL], f"cli:{BUILDER}": [LISTEN, TELL], f"cli:{TELL}": [RESEARCHER, BUILDER], "cli:agent/start.yaml": [RESEARCHER], "system:runner": [RESEARCHER, BUILDER]}
    # (who starts it, the workflow started, the token, rules beside those above)
    ways = [("system:admin", RESEARCHER, admin, {}), ("system:runner, let start the agents alone", RESEARCHER, app, {}), ("system:runner, let start tell too", RESEARCHER, app, {"system:runner": [RESEARCHER, BUILDER, TELL]}), ("a dispatch step of agent/start.yaml", "agent/start.yaml", admin, {})]
    for n, (who, path, token, more) in enumerate(ways):
        x.policy(rules | more); x.env["FORGE_ACCESS_TOKEN"] = token
        ran = x.run(path, prompt=do(tools=["forge workflow active --json", *tries.values()], mark=f"tries-{n}"), session=f"researcher/p{n}"); x.env["FORGE_ACCESS_TOKEN"] = admin; x.quiet()
        print(f"\n   started by {who}: {ran.get('status')} {json.dumps(ran.get('error'))[:200] if ran.get('error') else ''}")
        found = named(f'"mark": "tries-{n}"')
        if not found: check(False, "the turn ran", ran); continue
        calls = found[0]["tools"]
        started = []
        try: print("      runs and their principals:", [(r["workflow_name"], r["principal"]) for r in json.loads(calls[0][2]).get("runs", [])])
        except ValueError: print("      runs:", calls[0][1:])
        for (what, _), (_, status, output) in zip(tries.items(), calls[1:]):
            line = " ".join(output.split()); print(f"      {'STARTED' if status == 'ran' and 'status: ok' in line else 'refused'}  {what}: {line[:210]}")
            if status == "ran" and "status: ok" in line: started.append(what)
        check(started == ["tell"], f"an agent started by {who} starts what its workflow is granted, and nothing else", started)
    check(not [t for t in x.turns() if '"stolen"' in t["prompt"]], "listen.yaml never put a turn into another's session")
    x.policy({"system:*": ["*"]} | rules)


def cost(calls=100, times=3):
    print(f"\n8. what a tool call pays, {times} turns of {calls} calls each")
    spent = {}
    for n in range(times):
        for path in ("agent/bare.yaml", "agent/nulls.yaml", RESEARCHER):
            mark = f"cost-{path}-{n}"; ran = x.run(path, prompt=do(tools=["-"] * calls, mark=mark), session=f"cost/{path[6:-5]}-{n}")
            turn = named(mark)[0] if ran.get("output") == f"said {mark}" else None
            if not turn: check(False, mark, ran); continue
            spent.setdefault(path, []).extend(ms for event, ms in turn["hook_ms"] if event == "PostToolUse")
            spent.setdefault(path + " turn", []).append((turn["ended"] - turn["began"]) * 1000 / calls)
    middle = {}
    for path in ("agent/bare.yaml", "agent/nulls.yaml", RESEARCHER):
        ends = sorted(spent[path]) or [0]; middle[path] = statistics.median(ends)
        print(f"           {path:<24} end hook {middle[path]:6.1f} ms median, {ends[int(len(ends) * .95)]:6.1f} ms 95%; whole call {statistics.median(spent[path + ' turn']):6.1f} ms")
    print(f"           asking the mailbox adds {middle[RESEARCHER] - middle['agent/nulls.yaml']:.1f} ms to a call whose end a handler sees already")


def cancelled():
    print("\n9. a run cancelled after it was handed a letter, and slots all held by agents that tell")
    put("researcher/cancel", "handed, then cancelled")
    turn = x.start(RESEARCHER, prompt=do(tools=["-", "sleep 20"]), session="researcher/cancel")
    until(lambda: delivered("handed, then cancelled")); time.sleep(0.5)
    for run in x.active():
        if run["workflow_name"] == RESEARCHER: x.forge("workflow", "cancel", run["run_id"])
    x.end(turn); x.quiet(); print("           waiting again:", bool(waiting().get("researcher/cancel")), " in `delivered` alone:", delivered("handed, then cancelled"))
    (x.home / "config.toml").write_text(x.config + "[pool]\nmaximum_concurrent_steps = 1\n"); x.forge("reload")
    tell = "forge workflow dispatch mailbox/tell.yaml --inputs '" + json.dumps({"to": "builder/slot", "text": "one slot"}) + "'"
    x.run(RESEARCHER, prompt=do(tools=[tell], patience=10, mark="slot"), session="researcher/slot")
    print("           one slot, held by the turn that tells:", named('"mark": "slot"')[0]["tools"][0][1:])
    (x.home / "config.toml").write_text(x.config); x.forge("reload"); x.quiet()


def ember():
    print("\n10. Ember: asleep, asked, answered and woken")
    EMBER, HOME = "agent/ember.yaml", "ember/home"
    def told(): return [t["prompt"] for t in x.turns() if "`ember/home`" in t["prompt"] or "ember-" in t["prompt"]]
    asleep = x.run(EMBER)
    check(asleep.get("output") == "" and not told(), "with nothing to hear no model is called", asleep)
    x.run(EMBER, prompt=do(tools=["-"], mark="ember-1")); x.run(EMBER, prompt=do(tools=["-"], mark="ember-2"))
    prompts = told()
    check(len(prompts) == 3 and "This is who you are" in prompts[0] and "This is who you are" not in prompts[1] + prompts[2], "it is told who it is once, and goes on with one conversation", prompts)
    bell = x.start("inbox/wake.yaml")
    leave = "forge workflow dispatch inbox/leave.yaml --inputs '" + json.dumps({"to": "Ember/Home", "question": "Fiction?", "body": "nobody knows", "choices": ["yes", "no"]}) + "'"
    x.run(EMBER, prompt=do(tools=[leave], mark="ember-3"))
    question = until(lambda: next(iter(x.send("inbox", {"list": {}})["open"]), None))
    check(question and question["group"] == HOME and question["left"] and [c["id"] for c in question["choices"]] == ["yes", "no"], "it leaves a question under its own name", question)
    stray = x.run("inbox/leave.yaml", to="no such agent", question="Who?")
    for ident, given in ((stray["output"]["id"], {"text": "nobody"}), (question["id"], {"choice": "yes", "text": "she would know"})): x.send("inbox", {"answer": {"id": ident, **given}})
    heard = until(lambda: next((t for t in x.turns() if "You asked: Fiction?" in t["prompt"]), None), 15)
    check(heard and heard["prompt"].endswith("A person has answered what you asked.\n\nYou asked: Fiction?\nThe answer: yes. she would know") and heard["session"] == x.turns()[-1]["session"], "the answer wakes it, in the same conversation, past one no agent asked for", heard)
    x.end(x.start(EMBER)); x.quiet(3)
    check(len([t for t in x.turns() if "You asked:" in t["prompt"]]) == 1, "and is told once")
    x.forge("workflow", "cancel", next(run["run_id"] for run in x.active() if run["workflow_name"] == "inbox/wake.yaml")); x.end(bell)
    x.tell(HOME, "a letter for ember"); x.quiet()
    check(where("a letter for ember"), "a letter wakes it as well")


print(x.forge("--version").stdout.strip(), flush=True); checked = x.forge("workflow", "check", *map(str, sorted((x.home / "document").rglob("*.yaml")))); print(checked.stdout + checked.stderr)
x.boot()
try:
    for section in (joins, unread, empty, looks, names, race, dead, blocks, policy, ember, cost, cancelled):
        if section.__name__ not in CHOSEN if CHOSEN else BRIEF and section in (cost, cancelled): continue
        try: section()
        except Exception: failures.append(section.__name__); traceback.print_exc(file=sys.stdout)
    unruled = [r["text"][:60] for t in x.turns() for r in t["read"] if not r["ruled"]]
    check(not unruled, f"each of the {sum(reads().values())} letters read came with what a letter is", unruled[:5])
    logged = Counter(e.get("kind") for e in x.events()); print("\nlogged:", {k: v for k, v in logged.items() if k and any(w in k for w in ("unread", "handler", "lost", "unrecognized", "denied", "failed"))})
finally: x.stop()
print(f"\n{len(failures)} failed", failures); sys.exit(bool(failures))
