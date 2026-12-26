"""An isolated Forge daemon with the workflows of `resource/workflow/`, declared as Mailbox.md and Ember.md declare it."""
import json, os, pathlib, re, shutil, signal, subprocess, sys, time

HERE = pathlib.Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
CONTRACT = (PROJECT / "document/Mailbox.md").read_text()
CORRESPOND = json.loads(re.search(r"\[permission\.correspond\]\nclaude-cli = (.*)", CONTRACT)[1])
EMBER = re.search(r"\[permission\.ember\]\nclaude-cli = .*\n", (PROJECT / "document/Ember.md").read_text())[0]


def until(ready, seconds=30, every=0.05):
    end = time.time() + seconds
    while time.time() < end:
        found = ready()
        if found: return found
        time.sleep(every)
    return None


class Instance:
    """Everything it writes is under `root`. Each file of `agents` is an agent beside the examples, with the names in `fill` replaced."""
    def __init__(self, forge, root, services, agents=HERE / "agent", claude=None, permission=CORRESPOND, fill={}):
        self.forge_path = os.path.abspath(forge)
        self.root = pathlib.Path(root).resolve()
        shutil.rmtree(self.root, ignore_errors=True)
        self.home, self.room = self.root / "forge/x", self.root / "room"
        for folder in (self.home / "policy", self.home / "state", self.room): folder.mkdir(parents=True)
        shutil.copytree(PROJECT / "resource/workflow", self.home / "document")
        for file in pathlib.Path(agents).iterdir():
            text = file.read_text()
            for word, value in ({"__ROOM__": self.room, "__PATH__": f"{self.room}/bin:{os.path.dirname(self.forge_path)}:{os.environ['PATH']}"} | fill).items(): text = text.replace(word, str(value))
            (self.home / "document/agent" / file.name).write_text(text)
        # The path of a socket holds 103 characters, and the one through this folder is longer. A volume's file number names the folder in fewer.
        status = os.stat(self.root); short = f"/.vol/{status.st_dev}/{status.st_ino}"
        self.env = {k: v for k, v in os.environ.items() if not k.startswith(("CLAUDE", "FORGE_", "ANTHROPIC_"))} | {"XDG_CONFIG_HOME": short, "FORGE_INSTANCE": "x"}
        if claude:
            stand_in = self.root / "claude"
            stand_in.write_text(f'#!/bin/sh\nFAKE_ROOM="{self.room}" exec python3 -B "{claude}" "$@"\n'); stand_in.chmod(0o755)
        provider = f'executable = "{self.root}/claude"\n' if claude else ""
        services = {name: [os.path.abspath(binary), "serve", "--file", f"{name}.json"] for name, binary in services.items()}
        self.config = f'[provider.claude]\nkind = "claude-cli"\n{provider}[permission.correspond]\nclaude-cli = {json.dumps(permission)}\n{EMBER}' + "".join(
            f'[service.{name}]\ncommand = {json.dumps(command)}\nworking_directory = "state"\nrestart_backoff_initial_milliseconds = 100\nrestart_backoff_maximum_milliseconds = 200\n' for name, command in services.items())
        (self.home / "config.toml").write_text(self.config)
        self.services = list(services)

    def policy(self, rules): (self.home / "policy/all.yaml").write_text("".join(f"{json.dumps(who)}: {json.dumps(what)}\n" for who, what in rules.items()))

    def boot(self):
        reader, writer = os.pipe()
        self.log = open(self.root / "daemon.log", "w")
        self.daemon = subprocess.Popen([self.forge_path, "serve", "--instance", "x"], env=self.env | {"FORGE_BOOTSTRAP_FD": str(writer)}, pass_fds=[writer], stdout=self.log, stderr=self.log, stdin=subprocess.DEVNULL)
        os.close(writer)
        token = os.read(reader, 4096).decode().strip()
        if not token: sys.exit("the daemon did not start:\n" + (self.root / "daemon.log").read_text())
        self.env |= {"FORGE_ACCESS_TOKEN": token, "FORGE_BIN": self.forge_path}
        if not until(lambda: set(self.services) <= self.registered()): self.stop(); sys.exit("a service did not register:\n" + (self.root / "daemon.log").read_text())

    def stop(self):
        self.daemon.send_signal(signal.SIGTERM)
        try: self.daemon.wait(40)
        except subprocess.TimeoutExpired: self.daemon.kill()

    def forge(self, *arguments): return subprocess.run([self.forge_path, *arguments], env=self.env, capture_output=True, text=True, stdin=subprocess.DEVNULL)
    def registered(self): return {s["service"] for s in json.loads(self.forge("service", "list", "--json").stdout or '{"services": []}')["services"]}
    def start(self, path, **inputs): return subprocess.Popen([self.forge_path, "workflow", "dispatch", path, "--json", "--inputs", json.dumps(inputs)], env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, text=True)
    def end(self, process, seconds=120):
        out, err = process.communicate(timeout=seconds)
        try: return json.loads(out)
        except ValueError: return {"status": "refused", "error": err.strip() or out.strip()}
    def run(self, path, **inputs): return self.end(self.start(path, **inputs))
    def tell(self, to, text, **more): return self.run("mailbox/tell.yaml", to=to, text=text, **more)
    def send(self, service, payload): return json.loads(self.forge("service", "send", service, "--json", "--payload", json.dumps(payload)).stdout or "{}")
    def letters(self): return self.send("mailbox", {"list": {}})
    def active(self): return json.loads(self.forge("workflow", "active", "--json").stdout or "{}").get("runs", ["?"])
    def quiet(self, seconds=120): return until(lambda: not self.active() and (time.sleep(0.4) or not self.active()), seconds, 0.2)
    def turns(self):
        file = self.room / "turns.jsonl"
        return [json.loads(line) for line in file.read_text().split("\n") if line] if file.exists() else []
    def events(self):
        file = self.home / "log/forge.log.jsonl"
        return [json.loads(line) for line in file.read_text().split("\n") if line] if file.exists() else []
