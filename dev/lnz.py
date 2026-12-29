#!/usr/bin/env python3
"""lnz - test the LatteNightZomboid submods without clicking through the game.

  check       Seconds. Structure, translations against the game's English files,
              textures, characters the game's Lua compiler breaks.
  server      About a minute. Runs the real dedicated server with the submods
              and has it read the item weights back.
  client      About two minutes. Runs the real game on an invisible screen, puts
              the stats HUD through its states and saves screenshots.
  test        check + server + client.
  selftest    Plants defects and makes sure the tests above notice them.

  weights     Sanity-check weights.csv.
  install     Link (or copy) the submods into <zomboid>/mods to play with them.
  uninstall   Remove them again.
  package     Assemble the Steam Workshop upload folder.

Game runs use a user folder of their own under build/run, so saves, settings and
mods in ~/Zomboid are not touched. --ref tests another git revision, which is how
to see that a test fails on the version that had the bug.

The game is found through Steam; override with --game-dir or PZ_GAME_DIR.
`server` and `client` need Linux; `client` also needs kwin_wayland, Xwayland,
dbus-run-session and xdotool. Everything else needs only Python 3.
"""

import argparse
import csv
import io
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MODS = REPO / "Contents" / "mods"
BUILD = REPO / "build"
TESTMODS = REPO / "dev" / "testmods"
COPY_MARK = ".lnz-copy"

COLOUR = sys.stdout.isatty() and "NO_COLOR" not in os.environ
STYLES = {"ok": "32", "warn": "33", "known": "33", "FAIL": "31", "bold": "1"}


def paint(style, text):
    return f"\033[{STYLES[style]}m{text}\033[0m" if COLOUR else text


class Report:
    """Collects results. Only a FAIL makes the command fail."""

    def __init__(self, title):
        self.fails, self.known = [], []
        print(paint("bold", f"\n{title}"))

    def add(self, status, text):
        if status == "FAIL":
            self.fails.append(text)
        elif status == "known":
            self.known.append(text)
        print(f"  {paint(status, status.ljust(5))} {text}")

    def ok(self, text):
        self.add("ok", text)

    def warn(self, text):
        self.add("warn", text)

    def fail(self, text):
        self.add("FAIL", text)

    def finish(self):
        if self.fails:
            print(paint("FAIL", f"  {len(self.fails)} failed"))
        else:
            tail = f", {len(self.known)} known problem(s)" if self.known else ""
            print(paint("ok", "  passed") + tail)
        return 1 if self.fails else 0


# --------------------------------------------------------------------------- #
# finding things
# --------------------------------------------------------------------------- #
def find_game(args):
    """The folder that holds media/ and projectzomboid.jar, or None."""
    roots = []
    explicit = getattr(args, "game_dir", None) or os.environ.get("PZ_GAME_DIR")
    if explicit:
        roots.append(Path(explicit).expanduser())
    else:
        steams = [Path.home() / ".local/share/Steam", Path.home() / ".steam/steam",
                  Path("C:/Program Files (x86)/Steam")]
        for steam in steams:
            libraries = steam / "steamapps" / "libraryfolders.vdf"
            if libraries.is_file():
                text = libraries.read_text(encoding="utf-8", errors="replace")
                for path in re.findall(r'"path"\s+"([^"]+)"', text):
                    roots.append(Path(path.replace("\\\\", "/"))
                                 / "steamapps/common/ProjectZomboid")
    for root in roots:
        for folder in (root, root / "projectzomboid"):
            if (folder / "media" / "lua").is_dir():
                return folder
    return None


def need_game(args):
    game = find_game(args)
    if not game:
        sys.exit("Project Zomboid was not found. Pass --game-dir or set PZ_GAME_DIR.")
    return game


def submods(mods):
    """{id: version folder} for every submod."""
    found = {}
    for info in sorted(mods.glob("*/*/mod.info")):
        found.setdefault(info.parent.parent.name, info.parent)
    return found


def read_info(version_dir):
    info = {}
    for line in (version_dir / "mod.info").read_text(encoding="utf-8").splitlines():
        key, sep, value = line.partition("=")
        if sep:
            info[key.strip()] = value.strip()
    return info


def load_order(mods):
    """Submod ids with every requirement ahead of the submod that needs it."""
    needs = {mod: [d.strip().lstrip("\\") for d in read_info(folder).get("require", "").split(",")]
             for mod, folder in submods(mods).items()}
    order = []

    def visit(mod):
        if mod in needs and mod not in order:
            for dep in needs[mod]:
                if dep != mod:
                    visit(dep)
            if mod not in order:
                order.append(mod)

    for mod in needs:
        visit(mod)
    return order


def fresh_dir(path):
    """An empty folder under build/, the only place this tool wipes freely."""
    path = path.resolve()
    if BUILD.resolve() not in path.parents:
        sys.exit(f"refusing to clear {path}: it is not under {BUILD}")
    if path.exists():
        shutil.rmtree(path)
    path.mkdir(parents=True)
    return path


def mods_under_test(args):
    """The working tree's submods, or those of --ref unpacked under build/."""
    ref = getattr(args, "ref", None)
    if not ref:
        return MODS
    data = subprocess.run(["git", "-C", str(REPO), "archive", ref, "Contents/mods"],
                          check=True, stdout=subprocess.PIPE).stdout
    target = fresh_dir(BUILD / "ref")
    with tarfile.open(fileobj=io.BytesIO(data)) as tar:
        tar.extractall(target, filter="data")
    print(f"Testing revision {ref}")
    return target / "Contents" / "mods"


# --------------------------------------------------------------------------- #
# check
# --------------------------------------------------------------------------- #
def load_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def broken_format(text):
    """True when the game cannot format this text.

    The game turns %1..%9 into arguments and hands the rest to Java's formatter,
    where a literal percent sign has to be written %%. Anything else makes it
    log an exception every time the text is used.
    """
    return "%" in re.sub(r"%%|%[1-9]", "", text)


def check_structure(rep, mods):
    found = submods(mods)
    if not found:
        rep.fail(f"no submods under {mods}")
    for folder in sorted(p for p in mods.iterdir() if p.is_dir()):
        if folder.name not in found:
            rep.fail(f"{folder.name}: no <version>/mod.info")
    for mod, folder in found.items():
        info = read_info(folder)
        problems = [f"mod.info has no {key}=" for key in ("name", "id", "modversion")
                    if not info.get(key)]
        if info.get("id") != mod:
            problems.append(f"id={info.get('id')} differs from the folder name")
        for dep in info.get("require", "").split(","):
            dep = dep.strip().lstrip("\\")
            if dep and dep not in found:
                problems.append(f"requires {dep}, which is not in this collection")
        for problem in problems:
            rep.fail(f"{mod}: {problem}")
        if not problems:
            rep.ok(f"{mod} {info['modversion']}")
    for path in mods.rglob("*"):
        if path.is_dir() and path.name in ("Common", "Media", "Lua"):
            rep.fail(f"folder name must be lowercase for Linux: {path.relative_to(mods)}")


def check_lua_text(rep, mods):
    """The game's Lua compiler keeps one byte per character of a string."""
    bad = 0
    for path in sorted(mods.rglob("*.lua")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            code = re.sub(r'("(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\')|--.*',
                          lambda m: m.group(1) or "", line)
            if not code.isascii():
                bad += 1
                rep.fail(f"{path.name}:{number}: a non-ASCII character in Lua code shows "
                         f"as '?' in the game; write its UTF-8 bytes (\\194\\176)")
    if not bad:
        rep.ok("Lua strings are plain ASCII")


def check_textures(rep, mods, game):
    bad = total = 0
    for path in sorted(mods.rglob("*.lua")):
        text = path.read_text(encoding="utf-8")
        folders = dict(re.findall(r'local (\w+) = "(media/[^"]*/)"', text))
        names = re.findall(r'"(media/[^"]+\.png)"', text)
        names += [folders[var] + name for var, name in
                  re.findall(r'(\w+) \.\. "([^"]+\.png)"', text) if var in folders]
        for name in sorted(set(names)):
            total += 1
            if not (game / name).is_file() and not list(mods.glob(f"*/*/{name}")):
                bad += 1
                rep.fail(f"{path.name}: no such texture: {name}")
    if not bad:
        rep.ok(f"{total} textures exist")


def check_translations(rep, mods, game):
    english = game / "media/lua/shared/Translate/EN" if game else None
    lua = "\n".join(p.read_text(encoding="utf-8") for p in mods.rglob("*.lua"))
    for folder in sorted(mods.glob("*/*/media/lua/shared/Translate/*")):
        lang = folder.name
        before = len(rep.fails)
        texts = {}
        for path in sorted(folder.glob("*.json")):
            try:
                texts[path.name] = load_json(path)
            except ValueError as exc:
                rep.fail(f"{lang}/{path.name}: broken JSON: {exc}")
        for name, data in texts.items():
            source = {}
            if english and (english / name).is_file():
                source = load_json(english / name)
            for key, text in data.items() if isinstance(data, dict) else ():
                original = source.get(key)
                if isinstance(text, str) and broken_format(text) and not (
                        isinstance(original, str) and broken_format(original)):
                    rep.fail(f"{lang}/{name}: {key}: write a percent sign as %%")
                if isinstance(text, str) and isinstance(original, str):
                    if set(re.findall(r"%[1-9]", text)) != set(re.findall(r"%[1-9]", original)):
                        rep.fail(f"{lang}/{name}: {key}: %1-style placeholders differ from English")
            missing = [k for k in source if k not in data] if isinstance(data, dict) else []
            if missing:
                rep.fail(f"{lang}/{name}: {len(missing)} not translated: {', '.join(missing[:5])}")
        if english:
            for path in sorted(english.glob("*.json")):
                if not (folder / path.name).is_file():
                    rep.fail(f"{lang}: the game has {path.name}, the translation does not")
        # Labels of the stats HUD live in Lua, their translations here.
        labels = re.search(r"local EN = \{(.*?)\n\}", lua, re.S)
        if labels:
            wanted = {f"UI_LNS_{k}" for k in re.findall(r"^\s+(\w+) = ", labels.group(1), re.M)}
            have = {k for k in texts.get("UI.json", {}) if k.startswith("UI_LNS_")}
            for key in sorted(wanted ^ have):
                rep.fail(f"{lang}/UI.json: {key} is in only one of the HUD and the translation")
        if len(rep.fails) == before:
            count = sum(len(d) for d in texts.values() if isinstance(d, dict))
            against = "complete against the installed game" if english else "not compared with the game"
            rep.ok(f"{lang}: {len(texts)} files, {count} texts, {against}")


def run_check(mods, game):
    rep = Report("Static check")
    check_structure(rep, mods)
    check_lua_text(rep, mods)
    if game:
        check_textures(rep, mods, game)
    else:
        rep.warn("game not found: textures and English originals not compared")
    check_translations(rep, mods, game)
    return rep


# --------------------------------------------------------------------------- #
# reading a game log
# --------------------------------------------------------------------------- #
def lua_errors(text):
    """[(mod name or None, place, message)] for every Lua error in a game log.

    Each runtime error prints a "STACK TRACE" block whose frames read
    Lua((MOD:<name>)).<function>(<file>.lua:<line>) or Lua(Vanilla).<...>. The
    message follows as "...Exception: <message> at ..." on a server and as
    "Lua fail. Message: <message>" in a debug client.
    A file that does not compile prints "Error found in LUA file: <path>".
    """
    errors = {}
    lines = text.splitlines()
    for i, line in enumerate(lines):
        broken = re.search(r"Error found in LUA file: (.+)", line)
        if broken:
            path = Path(broken.group(1).strip())
            mod = path.parts[path.parts.index("mods") + 1] if "mods" in path.parts else None
            detail = re.search(r"KahluaException: (.+?) at ", "\n".join(lines[i:i + 5]))
            errors[mod, path.name] = detail.group(1) if detail else "does not compile"
        elif line.strip() == "STACK TRACE":
            frames = []
            for follow in lines[i + 2:]:
                if not follow.startswith("\t"):
                    break
                frames.append(follow)
            after = "\n".join(lines[i + 2 + len(frames):i + 5 + len(frames)])
            told = re.search(r"Lua fail\. Message: (.+)|Exception: (.+?) at ", after)
            message = (told.group(1) or told.group(2)) if told else ""
            block = "\n".join(frames)
            ours = re.search(r"Lua\(\(MOD:(.+?)\)\).*?\(([^()]+\.lua:\d+)\)", block)
            other = re.search(r"\(([^()]+\.lua:\d+)\)", block)
            if ours:
                where = ours.group(1), ours.group(2)
            else:
                where = None, other.group(1) if other else "unknown place"
            errors[where] = errors.get(where) or message
    return [(mod, place, message) for (mod, place), message in errors.items()]


def judge_log(rep, text, expected_mods, finished):
    """Turn a game log into results. Silence is a failure, never a pass."""
    loaded = set(re.findall(r"> loading (\S+)\s*$", text, re.M))
    for mod in expected_mods:
        if mod not in loaded:
            rep.fail(f"{mod} was not loaded")
    version = re.search(r"\b(42\.\d+\.\d+) [0-9a-f]{6,}", text)
    rep.ok(f"{len(loaded & set(expected_mods))} of {len(expected_mods)} mods loaded, "
           f"game {version.group(1) if version else 'version unknown'}")

    for mod, place, message in lua_errors(text):
        if mod:
            rep.fail(f"Lua error in {mod}, {place}: {message}")
        else:
            rep.warn(f"Lua error in the game's own {place}: {message}")
    for line in sorted(set(re.findall(r"\[LatteNight\w*\] (.*?[Ff]ailed.*)", text))):
        rep.fail(f"the mod reports: {line.strip()}")

    formats = re.findall(r'Message: ERROR: (?:Missing arguments for|Formatting) "([^"]+)"', text)
    for key in sorted(set(formats)):
        rep.add("FAIL" if key.startswith("UI_LNS_") else "warn",
                f"text {key} cannot be formatted ({formats.count(key)} exceptions in the log)")

    for status, message in re.findall(r"LNZTEST (ok|FAIL|KNOWN) (.*)", text):
        rep.add("known" if status == "KNOWN" else status, message.strip())
    if f"LNZTEST done {finished}" not in text:
        rep.fail(f"the {finished} test did not run to its end")


# --------------------------------------------------------------------------- #
# running the game
# --------------------------------------------------------------------------- #
def prepare(name, mods, testmod):
    """A clean PZ user folder with the submods and one test mod in it."""
    user = fresh_dir(BUILD / "run" / name)
    order = load_order(mods) + [testmod]
    for mod in order[:-1]:
        shutil.copytree(mods / mod, user / "mods" / mod)
    shutil.copytree(TESTMODS / testmod, user / "mods" / testmod)
    return user, order


def java(game, heap, main, *arguments):
    """Command line for the game's own Java, without Steam."""
    command = [str(game / "jre64/bin/java"), "-Djava.awt.headless=true",
               "--enable-native-access=ALL-UNNAMED",
               "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED",
               f"-Xmx{heap}m", "-XX:+UseSerialGC", "-XX:-OmitStackTraceInFastThrow",
               "-Dzomboid.steam=0", "-Dzomboid.znetlog=1",
               "-Djava.library.path=./:./natives/", "-cp", "./:./projectzomboid.jar", main]
    env = dict(os.environ)
    env["LD_LIBRARY_PATH"] = f"{game}/natives:{game}:{game}/jre64/lib"
    env["XMODIFIERS"] = ""
    return command + list(arguments), env


def start(command, log, **options):
    return subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=log,
                            stderr=subprocess.STDOUT, start_new_session=True, **options)


def stop(process, how=signal.SIGTERM):
    """End a process we started, with everything it started."""
    if process is None:
        return
    for sig, patience in ((how, 20), (signal.SIGKILL, 5)):
        try:
            os.killpg(process.pid, sig)
        except ProcessLookupError:
            pass
        try:
            process.wait(patience)
            return
        except subprocess.TimeoutExpired:
            continue


def wait_for(log_path, marker, process, timeout, each_second=None):
    """Follow a log until the marker shows up, the process ends or time is out.

    A debug client stops in its debugger on a Lua error and never goes on, so a
    log that has an error and has been still for a while ends the wait too.
    """
    deadline = time.monotonic() + timeout
    seen, changed = "", time.monotonic()
    while time.monotonic() < deadline:
        text = log_path.read_text(encoding="utf-8", errors="replace")
        if marker in text or process.poll() is not None:
            return
        if text != seen:
            seen, changed = text, time.monotonic()
        elif "STACK TRACE" in text and time.monotonic() - changed > 20:
            return
        if each_second:
            each_second(text)
        time.sleep(1)


def need_linux(*tools):
    if not sys.platform.startswith("linux"):
        sys.exit("This command runs on Linux only.")
    missing = [tool for tool in tools if not shutil.which(tool)]
    if missing:
        sys.exit(f"Not installed: {', '.join(missing)}")


def run_server(mods, game, timeout, plant=None):
    need_linux()
    user, order = prepare("server", mods, "LnzServerTest")
    if plant:
        plant(user / "mods")
    (user / "Server").mkdir()
    (user / "Server" / "lnz.ini").write_text(
        f"Mods={';'.join(order)}\nPublic=false\nUPnP=false\n", encoding="utf-8")
    rep = Report("Dedicated server")
    log_path = user / "log.txt"
    command, env = java(game, 2048, "zombie/network/GameServer", f"-cachedir={user}",
                        "-servername", "lnz", "-adminpassword", "lnz",
                        "-port", "26261", "-udpport", "26262")
    with log_path.open("w") as log:
        server = start(command, log, cwd=game, env=env)
        try:
            wait_for(log_path, "LNZTEST done server", server, timeout)
            time.sleep(1)
        finally:
            stop(server, signal.SIGINT)
    judge_log(rep, log_path.read_text(encoding="utf-8", errors="replace"), order, "server")
    print(f"  log: {log_path}")
    return rep


def run_client(mods, game, timeout, language, size):
    need_linux("dbus-run-session", "kwin_wayland", "Xwayland", "xdotool")
    user, order = prepare("client", mods, "LnzClientTest")
    width, height = size
    listed = "".join(f"    mod = \\{mod},\n" for mod in order)
    (user / "mods" / "default.txt").write_text(
        f"VERSION = 1,\n\nmods\n{{\n{listed}}}\n\nmaps\n{{\n}}\n", encoding="utf-8")
    # Without this file the game empties the mod list on its first start.
    (user / "mods" / "reset-mods-42_00.txt").write_text(
        "If this file does not exist, default.txt will be reset to empty (no mods active).")
    (user / "options.ini").write_text(
        f"version=8\nwidth={width}\nheight={height}\nfullScreen=false\nborderless=false\n"
        f"language={language}\nshowSurvivalGuide=false\ntermsOfServiceVersion=1\n"
        f"tutorialDone=true\nframeRate=60\n", encoding="utf-8")

    rep = Report(f"Game client, {language}, {width}x{height}")
    log_path = user / "log.txt"
    socket = f"lnz-{os.getpid()}"
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
    display = next(n for n in range(77, 200) if not Path(f"/tmp/.X11-unix/X{n}").exists())
    compositor = screen = client = None

    def appears(path):
        for _ in range(100):
            if path.exists():
                return True
            time.sleep(0.1)
        return False

    def mouse(*actions):
        subprocess.run(["xdotool", *actions], env=dict(os.environ, DISPLAY=f":{display}"),
                       stderr=subprocess.DEVNULL)

    done_actions = 0

    def use_mouse(text):
        nonlocal done_actions
        # "Click to start" polls the button once per frame, so hold it a while.
        if "game loading took" in text and "LNZTEST" not in text:
            mouse("mousemove", str(width // 2), str(height // 2),
                  "mousedown", "1", "sleep", "0.7", "mouseup", "1")
        wanted = re.findall(r"LNZTEST mouse ([a-z0-9. ]+)", text)
        for actions in wanted[done_actions:]:
            mouse(*actions.split())
        done_actions = len(wanted)

    with log_path.open("w") as log, (user / "screen.txt").open("w") as noise:
        try:
            compositor = start(
                ["dbus-run-session", "--", "kwin_wayland", "--virtual", "--width", str(width),
                 "--height", str(height), "--socket", socket, "--no-lockscreen",
                 "--no-global-shortcuts"], noise)
            if not appears(runtime / socket):
                rep.fail(f"the invisible screen did not start, see {user / 'screen.txt'}")
                return rep
            screen = start(["Xwayland", f":{display}", "-geometry", f"{width}x{height}", "-noreset"],
                           noise, env=dict(os.environ, WAYLAND_DISPLAY=socket))
            if not appears(Path(f"/tmp/.X11-unix/X{display}")):
                rep.fail(f"Xwayland did not start, see {user / 'screen.txt'}")
                return rep
            command, env = java(game, 2048, "zombie/gameStates/MainScreenState", "-nosteam",
                                "-nosound", "-debug", f"-cachedir={user}")
            env.pop("WAYLAND_DISPLAY", None)
            env.update(DISPLAY=f":{display}", XDG_SESSION_TYPE="x11")
            client = start(command, log, cwd=game, env=env)
            wait_for(log_path, "LNZTEST done client", client, timeout, use_mouse)
            time.sleep(2)
        finally:
            for process in (client, screen, compositor):
                stop(process)
    judge_log(rep, log_path.read_text(encoding="utf-8", errors="replace"), order, "client")
    shots = sorted(user.rglob("Screenshots/lnz-*.png"))
    print(f"  {len(shots)} screenshots: {shots[0].parent if shots else 'none'}")
    print(f"  log: {log_path}")
    return rep


# --------------------------------------------------------------------------- #
# selftest
# --------------------------------------------------------------------------- #
def cmd_selftest(args):
    """Every planted defect has to be reported; a clean copy must not be."""
    game = need_game(args)
    results = []

    def caught(name, rep, *needles):
        hit = all(any(n in f for f in rep.fails) for n in needles)
        results.append((hit, name))

    def planted_copy():
        root = fresh_dir(BUILD / "selftest")
        shutil.copytree(MODS, root / "mods")
        return root / "mods"

    def edit(path, old, new):
        text = path.read_text(encoding="utf-8")
        if old not in text:
            sys.exit(f"selftest is out of date: {old!r} is not in {path.name}")
        path.write_text(text.replace(old, new, 1), encoding="utf-8")

    ua = "LatteNightZomboidUA/42/media/lua/shared/Translate/UA/"
    hud = "LatteNightZomboidStats/42/media/lua/client/"
    static = [
        ("bare percent sign", "write a percent sign", lambda m: edit(m / ua / "UI.json", "30%%", "30%")),
        ("lost placeholder", "placeholders differ", lambda m: edit(m / ua / "UI.json", "%1", "")),
        ("broken JSON", "broken JSON", lambda m: edit(m / ua / "UI.json", "{", "{,")),
        ("untranslated item", "not translated", lambda m: edit(m / ua / "ItemName.json", "Base.Axe\"", "Base.Axf\"")),
        ("non-ASCII in Lua", "non-ASCII", lambda m: edit(m / hud / "LatteNightStatsProviders.lua", "\\194\\176", "\u00b0")),
        ("missing texture", "no such texture", lambda m: edit(m / hud / "LatteNightStatsProviders.lua", "Status_Wet.png", "Status_Wett.png")),
        ("wrong mod id", "differs from the folder", lambda m: edit(m / "LatteNightZomboidUA/42/mod.info", "id=LatteNightZomboidUA", "id=Other")),
    ]
    rep = run_check(planted_copy(), game)
    results.append((not rep.fails, "clean copy passes the static check"))
    for name, needle, plant in static:
        mods = planted_copy()
        plant(mods)
        caught(name, run_check(mods, game), needle)

    rep = Report("Log of a server that loaded only one submod")
    judge_log(rep, "LOG  : Mod f:0> loading LatteNightZomboidUA\nLNZTEST done server\n",
              ["LatteNightZomboid", "LatteNightZomboidUA"], "server")
    caught("submod missing beside one with a longer name", rep, "LatteNightZomboid was not loaded")
    rep = Report("Log that ends too early")
    judge_log(rep, "", [], "server")
    caught("test that never finished", rep, "did not run to its end")

    rep = Report("Log of a debug client stopped by a Lua error")
    judge_log(rep, "ERROR: General f:498 at KahluaThread.flushErrorMessage > dumping Lua stack trace\n"
              "-----\nSTACK TRACE\n-----\n\tLua(Vanilla).render(ISPanel.lua:9)\n"
              "\tLua((MOD:Unnamed Mod)).draw(Hud.lua:138)\nLua fail. Message: Object tried to call nil in draw\n",
              [], "client")
    caught("Lua error in the client's own format", rep, "Hud.lua:138: Object tried to call nil")

    if not args.fast:
        def plant(mods):
            lua = mods / "LatteNightZomboid/42/media/lua/server"
            (lua / "PlantRuntime.lua").write_text("local x = nil\nprint(x.field)\n")
            (lua / "PlantSyntax.lua").write_text('local function broken( print("x")\n')
            (lua / "PlantEvent.lua").write_text(
                "Events.OnServerStarted.Add(function()\n    local y = nil\n    y:boom()\nend)\n")
            edit(mods / "LatteNightZomboidWeights/42/media/lua/shared/LatteNightWeights.lua",
                 "scriptItem:setActualWeight(weight)",
                 'scriptItem:setActualWeight(fullType == "Base.Axe" and 77 or weight)')
            edit(mods / "LatteNightZomboidWeights/42/media/lua/shared/LatteNightWeights.lua",
                 "LatteNightWeights.weights = {", 'LatteNightWeights.weights = {\n    ["Base.Mov_Toaster"] = 1.65,')
        rep = run_server(MODS, game, args.timeout, plant)
        caught("Lua runtime error", rep, "PlantRuntime.lua:2")
        caught("Lua syntax error", rep, "PlantSyntax.lua")
        caught("Lua error inside an event", rep, "PlantEvent.lua:3")
        caught("wrong item weight", rep, "Base.Axe want")
        caught("weight that furniture ignores", rep, "Base.Mov_Toaster want")

    print(paint("bold", "\nSelftest"))
    for hit, name in results:
        print(f"  {paint('ok', 'ok   ') if hit else paint('FAIL', 'FAIL ')} {name}")
    missed = sum(not hit for hit, _ in results)
    print(f"  {len(results) - missed} of {len(results)}")
    return 1 if missed else 0


# --------------------------------------------------------------------------- #
# install / uninstall / weights / package
# --------------------------------------------------------------------------- #
def user_mods_dir(args):
    base = args.zomboid_dir or os.environ.get("PZ_USER_DIR") or Path.home() / "Zomboid"
    return Path(base).expanduser() / "mods"


def is_ours(path):
    """A link into this repository, or a copy this tool made."""
    if path.is_symlink():
        return MODS.resolve() in path.resolve().parents
    return (path / COPY_MARK).is_file()


def remove_ours(path):
    if path.is_symlink():
        path.unlink()
    else:
        shutil.rmtree(path)


def cmd_install(args):
    target = user_mods_dir(args)
    target.mkdir(parents=True, exist_ok=True)
    foreign = [m for m in submods(MODS) if os.path.lexists(target / m) and not is_ours(target / m)]
    if foreign:
        print(f"Not touched: {target} already has its own {', '.join(foreign)}.\n"
              f"Move or remove them yourself, then run this again.")
        return 1
    for mod in submods(MODS):
        dest = target / mod
        if os.path.lexists(dest):
            remove_ours(dest)
        if args.copy:
            shutil.copytree(MODS / mod, dest)
            (dest / COPY_MARK).touch()
        else:
            dest.symlink_to(MODS / mod, target_is_directory=True)
        print(f"  {'copied' if args.copy else 'linked'} {dest}")
    return 0


def cmd_uninstall(args):
    target = user_mods_dir(args)
    for mod in submods(MODS):
        dest = target / mod
        if not os.path.lexists(dest):
            continue
        if is_ours(dest):
            remove_ours(dest)
            print(f"  removed {dest}")
        else:
            print(f"  left alone, not installed by this tool: {dest}")
    return 0


def cmd_weights(args):
    rep = Report("weights.csv")
    rows = {}
    with (REPO / "weights.csv").open(encoding="utf-8-sig", newline="") as fh:
        reader = csv.reader(fh, delimiter=";")
        next(reader)
        for number, row in enumerate(reader, 2):
            try:
                item, weight = row[0], float(row[1].replace(",", "."))
            except (IndexError, ValueError):
                rep.fail(f"line {number}: cannot read {row}")
                continue
            if item in rows:
                rep.fail(f"line {number}: {item} is listed twice")
            if weight < 0:
                rep.fail(f"line {number}: {item} weighs {weight}")
            rows[item] = weight
    lua = next(MODS.glob("LatteNightZomboidWeights/*/media/lua/shared/LatteNightWeights.lua"))
    table = {k: float(v) for k, v in
             re.findall(r'\["([^"]+)"\] = ([\d.]+),', lua.read_text(encoding="utf-8"))}
    differ = [k for k in rows.keys() | table.keys() if rows.get(k) != table.get(k)]
    if differ:
        rep.fail(f"{len(differ)} items differ between weights.csv and {lua.name}: "
                 f"{', '.join(sorted(differ)[:5])}")
    else:
        rep.ok(f"{len(rows)} items, the same in weights.csv and {lua.name}")
    heavy = sorted((k for k in rows if rows[k] > args.heavy), key=rows.get, reverse=True)
    rep.ok(f"{len(heavy)} items above {args.heavy:g} kg"
           + (f", heaviest {heavy[0]} {rows[heavy[0]]:g}" if heavy else ""))
    return rep.finish()


def cmd_package(args):
    staging = fresh_dir(BUILD / "workshop" / "LatteNightZomboid")
    shutil.copytree(REPO / "Contents", staging / "Contents")
    for name in ("workshop.txt", "preview.png"):
        shutil.copy2(REPO / name, staging / name)
    rep = Report("Workshop item")
    # The game's uploader accepts only a square PNG of 256 or 512 px, up to 1000 KiB.
    preview = (staging / "preview.png").read_bytes()
    size = (int.from_bytes(preview[16:20], "big"), int.from_bytes(preview[20:24], "big"))
    if size not in ((256, 256), (512, 512)) or len(preview) > 1024000:
        rep.fail(f"preview.png is {size[0]}x{size[1]}, {len(preview)} bytes: "
                 f"the uploader wants 256x256 or 512x512, up to 1024000 bytes")
    files = [p for p in (staging / "Contents").rglob("*") if p.is_file()]
    rep.ok(f"{len(files)} files, {sum(p.stat().st_size for p in files)} bytes in Contents")
    print(f"  {staging}\n  Copy it to <Zomboid>/Workshop and upload it from the game's Workshop screen.")
    if args.zip:
        print("  " + shutil.make_archive(str(BUILD / "LatteNightZomboid"), "zip",
                                         staging.parent, staging.name))
    return rep.finish()


# --------------------------------------------------------------------------- #
def cmd_check(args):
    return run_check(mods_under_test(args), find_game(args)).finish()


def cmd_server(args):
    return run_server(mods_under_test(args), need_game(args), args.timeout).finish()


def cmd_client(args):
    return run_client(mods_under_test(args), need_game(args), args.timeout,
                      args.language, args.size).finish()


def cmd_test(args):
    mods, game = mods_under_test(args), need_game(args)
    codes = [run_check(mods, game).finish(),
             run_server(mods, game, args.timeout).finish(),
             run_client(mods, game, args.timeout, args.language, args.size).finish()]
    return max(codes)


def screen_size(text):
    width, _, height = text.partition("x")
    return int(width), int(height)


def main():
    parser = argparse.ArgumentParser(prog="lnz", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True, metavar="command")

    def command(name, handler, *groups):
        p = sub.add_parser(name)
        p.set_defaults(handler=handler)
        if "game" in groups:
            p.add_argument("--game-dir", help="Project Zomboid folder (default: found through Steam)")
        if "ref" in groups:
            p.add_argument("--ref", help="test this git revision instead of the working tree")
        if "run" in groups:
            p.add_argument("--timeout", type=int, default=300, help="seconds per game run (default 300)")
        if "screen" in groups:
            p.add_argument("--language", default="UA", help="game language (default UA)")
            p.add_argument("--size", type=screen_size, default=(1600, 900), help="default 1600x900")
        if "user" in groups:
            p.add_argument("--zomboid-dir", help="PZ user folder (default ~/Zomboid)")
        return p

    command("check", cmd_check, "game", "ref")
    command("server", cmd_server, "game", "ref", "run")
    command("client", cmd_client, "game", "ref", "run", "screen")
    command("test", cmd_test, "game", "ref", "run", "screen")
    command("selftest", cmd_selftest, "game", "run").add_argument(
        "--fast", action="store_true", help="skip the planted defects that need a server run")
    command("weights", cmd_weights).add_argument(
        "--heavy", type=float, default=50, help="count items above this many kg (default 50)")
    command("install", cmd_install, "user").add_argument(
        "--copy", action="store_true", help="copy instead of linking")
    command("uninstall", cmd_uninstall, "user")
    command("package", cmd_package).add_argument("--zip", action="store_true", help="also make a zip")

    args = parser.parse_args()
    return args.handler(args)


if __name__ == "__main__":
    sys.exit(main())
