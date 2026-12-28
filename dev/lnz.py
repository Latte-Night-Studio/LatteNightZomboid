#!/usr/bin/env python3
"""lnz - development CLI for the LatteNightZomboid mod collection.

A small, dependency-free helper for working on the four submods in this
repository. It knows nothing machine-specific: the repository root is found
from this file's location, the game install is taken from --game-dir or the
PZ_GAME_DIR environment variable, and the user data folder defaults to
~/Zomboid (override with --zomboid-dir or PZ_USER_DIR).

Commands
  validate     Check structure, mod.info, the require graph and every
               translation JSON file. Exit non-zero if anything is broken.
  install      Symlink (default) or copy the submods into <zomboid>/mods so
               the game loads them straight from this working tree.
  uninstall    Remove those links/copies again.
  weights      Sanity-check weights.csv: counts, zero weights, outliers,
               duplicates and parse errors.
  server       Run the dedicated server headless with the submods enabled,
               then summarise the log (loaded mods, init lines, Lua errors).
  package      Assemble the Steam Workshop upload folder (and optionally a zip),
               leaving development-only files behind.

Run `lnz.py <command> --help` for per-command options.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import json
import csv
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MODS_DIR = REPO / "Contents" / "mods"

# ANSI colours, disabled when stdout is not a tty or NO_COLOR is set.
_TTY = sys.stdout.isatty() and "NO_COLOR" not in os.environ


def _c(code, text):
    return f"\033[{code}m{text}\033[0m" if _TTY else text


def ok(text):
    return _c("32", text)


def warn(text):
    return _c("33", text)


def err(text):
    return _c("31", text)


def bold(text):
    return _c("1", text)


class Tally:
    """Counts problems so commands can share one exit convention."""

    def __init__(self):
        self.errors = 0
        self.warnings = 0

    def error(self, msg):
        self.errors += 1
        print(f"  {err('ERROR')} {msg}")

    def warn(self, msg):
        self.warnings += 1
        print(f"  {warn('WARN')}  {msg}")

    def ok(self, msg):
        print(f"  {ok('OK')}    {msg}")

    def summary(self):
        print()
        if self.errors:
            print(err(f"{self.errors} error(s), {self.warnings} warning(s)"))
        elif self.warnings:
            print(warn(f"0 errors, {self.warnings} warning(s)"))
        else:
            print(ok("All good."))
        return 1 if self.errors else 0


def discover_submods():
    """Return {id: version_dir} for every submod folder in the repo."""
    result = {}
    if not MODS_DIR.is_dir():
        return result
    for mod in sorted(MODS_DIR.iterdir()):
        if not mod.is_dir():
            continue
        # A submod has exactly one version folder (e.g. 42/) holding mod.info.
        for ver in sorted(mod.iterdir()):
            if ver.is_dir() and (ver / "mod.info").is_file():
                result[mod.name] = ver
                break
    return result


def parse_mod_info(path):
    info = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        info[key.strip()] = value.strip()
    return info


# --------------------------------------------------------------------------- #
# validate
# --------------------------------------------------------------------------- #
def cmd_validate(args):
    print(bold("Validating LatteNightZomboid\n"))
    t = Tally()
    submods = discover_submods()
    if not submods:
        t.error(f"no submods found under {MODS_DIR}")
        return t.summary()

    ids = set(submods)
    for mod_id, ver in submods.items():
        info = parse_mod_info(ver / "mod.info")
        # Required keys.
        for key in ("name", "id", "modversion"):
            if not info.get(key):
                t.error(f"{mod_id}: mod.info is missing '{key}='")
        # id must match the folder name (the game keys mods by id).
        if info.get("id") and info["id"] != mod_id:
            t.error(f"{mod_id}: mod.info id='{info['id']}' != folder name")
        # require targets must resolve to a submod in this collection.
        req = info.get("require")
        if req:
            for dep in re.split(r"[;,]", req):
                dep = dep.strip()
                if dep and dep not in ids:
                    t.warn(f"{mod_id}: require='{dep}' is not a submod here "
                           f"(fine if it is an external mod)")
        # media/ must exist.
        if not (ver / "media").is_dir():
            t.warn(f"{mod_id}: no media/ folder")
        t.ok(f"{mod_id} v{info.get('modversion', '?')} "
             f"({info.get('name', '')})")

    # Lowercase-folder rule (Linux servers are case-sensitive).
    for bad in MODS_DIR.rglob("*"):
        if bad.is_dir() and bad.name in ("Common", "Media", "Lua"):
            t.warn(f"case-sensitive folder name '{bad.name}': "
                   f"{bad.relative_to(REPO)}")

    # Translation JSON files parse.
    json_files = sorted(MODS_DIR.rglob("Translate/*/*.json"))
    bad_json = 0
    for jf in json_files:
        try:
            json.loads(jf.read_text(encoding="utf-8"))
        except (ValueError, UnicodeDecodeError) as exc:
            bad_json += 1
            t.error(f"invalid JSON: {jf.relative_to(REPO)}: {exc}")
    if json_files:
        print(f"  {ok('OK')}    {len(json_files) - bad_json}/{len(json_files)} "
              f"translation JSON files parse")

    return t.summary()


# --------------------------------------------------------------------------- #
# install / uninstall
# --------------------------------------------------------------------------- #
def user_mods_dir(args):
    base = Path(args.zomboid_dir or os.environ.get("PZ_USER_DIR")
                or (Path.home() / "Zomboid")).expanduser()
    return base / "mods"


def cmd_install(args):
    submods = discover_submods()
    dest_root = user_mods_dir(args)
    dest_root.mkdir(parents=True, exist_ok=True)
    print(bold(f"Installing {len(submods)} submods into {dest_root} "
               f"({'copy' if args.copy else 'symlink'})\n"))
    for mod_id in submods:
        src = MODS_DIR / mod_id
        dest = dest_root / mod_id
        if dest.is_symlink() or dest.exists():
            if dest.is_symlink():
                dest.unlink()
            else:
                shutil.rmtree(dest)
        if args.copy:
            shutil.copytree(src, dest)
        else:
            dest.symlink_to(src, target_is_directory=True)
        print(f"  {ok('OK')}    {mod_id} -> {dest}")
    print(ok("\nDone. Enable the submods in the game's Mods menu."))
    return 0


def cmd_uninstall(args):
    submods = discover_submods()
    dest_root = user_mods_dir(args)
    print(bold(f"Removing submods from {dest_root}\n"))
    removed = 0
    for mod_id in submods:
        dest = dest_root / mod_id
        if dest.is_symlink():
            dest.unlink()
            removed += 1
            print(f"  {ok('OK')}    unlinked {mod_id}")
        elif dest.is_dir():
            shutil.rmtree(dest)
            removed += 1
            print(f"  {ok('OK')}    removed copy {mod_id}")
    print(ok(f"\nRemoved {removed}."))
    return 0


# --------------------------------------------------------------------------- #
# weights
# --------------------------------------------------------------------------- #
def cmd_weights(args):
    csv_path = REPO / "weights.csv"
    print(bold(f"Checking {csv_path.name}\n"))
    t = Tally()
    if not csv_path.is_file():
        t.error("weights.csv not found")
        return t.summary()

    rows = []
    seen = {}
    with csv_path.open(encoding="utf-8") as fh:
        reader = csv.reader(fh, delimiter=";")
        header = next(reader, None)
        for lineno, row in enumerate(reader, start=2):
            if not row or all(not c.strip() for c in row):
                continue
            if len(row) != 2:
                t.error(f"line {lineno}: expected 2 columns, got {len(row)}")
                continue
            item_id, raw = row[0].strip(), row[1].strip().replace(",", ".")
            try:
                weight = float(raw)
            except ValueError:
                t.error(f"line {lineno}: '{row[1]}' is not a number ({item_id})")
                continue
            if item_id in seen:
                t.error(f"line {lineno}: duplicate item '{item_id}' "
                        f"(first at line {seen[item_id]})")
            seen[item_id] = lineno
            rows.append((item_id, weight))

    if not rows:
        t.error("no data rows parsed")
        return t.summary()

    weights = [w for _, w in rows]
    zeros = [i for i, w in rows if w == 0]
    negatives = [(i, w) for i, w in rows if w < 0]
    heavy = sorted(((i, w) for i, w in rows if w > args.heavy),
                   key=lambda kv: -kv[1])

    print(f"  items:        {len(rows)}")
    print(f"  weight range: {min(weights):.3f} .. {max(weights):.3f} kg")
    print(f"  zero weight:  {len(zeros)}")
    for item, w in negatives:
        t.error(f"negative weight: {item} = {w}")
    if heavy:
        print(f"\n  {warn('heavy outliers')} (> {args.heavy} kg): {len(heavy)}")
        for item, w in heavy[:args.top]:
            print(f"    {w:8.2f}  {item}")
        if len(heavy) > args.top:
            print(f"    ... and {len(heavy) - args.top} more "
                  f"(use --top to show more)")
    return t.summary()


# --------------------------------------------------------------------------- #
# server
# --------------------------------------------------------------------------- #
def find_game_dir(args):
    candidate = args.game_dir or os.environ.get("PZ_GAME_DIR")
    if not candidate:
        return None
    path = Path(candidate).expanduser()
    # Accept either the folder that holds start-server.sh or its parent.
    for p in (path, path / "projectzomboid"):
        if (p / "start-server.sh").is_file():
            return p
    return None


def ensure_server_ini(game_dir, user_dir, name, admin_pw, submods):
    """Make sure <user>/Server/<name>.ini exists and lists our mods."""
    server_dir = user_dir / "Server"
    server_dir.mkdir(parents=True, exist_ok=True)
    ini = server_dir / f"{name}.ini"

    if not ini.is_file():
        # Reuse any existing server ini as a template, else let the server
        # generate a default by running briefly.
        templates = [p for p in server_dir.glob("*.ini")
                     if not p.name.endswith(".orig")]
        if templates:
            shutil.copy(templates[0], ini)
        else:
            print(f"  generating default config '{name}' (first run)...")
            subprocess.run(
                ["timeout", "-s", "INT", "60", "./start-server.sh",
                 "-servername", name, "-adminpassword", admin_pw],
                cwd=game_dir, stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )

    text = ini.read_text(encoding="utf-8") if ini.is_file() else "Mods=\nWorkshopItems=\n"
    mods_line = "Mods=" + ";".join(submods)
    if re.search(r"(?m)^Mods=.*$", text):
        text = re.sub(r"(?m)^Mods=.*$", mods_line, text)
    else:
        text += "\n" + mods_line + "\n"
    if re.search(r"(?m)^WorkshopItems=.*$", text):
        text = re.sub(r"(?m)^WorkshopItems=.*$", "WorkshopItems=", text)
    text = re.sub(r"(?m)^Public=.*$", "Public=false", text)
    ini.write_text(text, encoding="utf-8")
    return ini


def cmd_server(args):
    game_dir = find_game_dir(args)
    if not game_dir:
        print(err("Game dir not found. Pass --game-dir <ProjectZomboid folder> "
                  "or set PZ_GAME_DIR\n(the folder that contains start-server.sh)."))
        return 2
    user_dir = Path(args.zomboid_dir or os.environ.get("PZ_USER_DIR")
                    or (Path.home() / "Zomboid")).expanduser()
    submods = list(discover_submods())

    if not args.no_install:
        cmd_install(argparse.Namespace(zomboid_dir=args.zomboid_dir, copy=False))
        print()

    ensure_server_ini(game_dir, user_dir, args.name, args.adminpassword, submods)
    log_path = Path(args.log).expanduser() if args.log else (REPO / "build" / f"{args.name}-server.log")
    log_path.parent.mkdir(parents=True, exist_ok=True)

    print(bold(f"Running server '{args.name}' for up to {args.timeout}s "
               f"(log: {log_path})\n"))
    with log_path.open("w", encoding="utf-8", errors="replace") as logf:
        subprocess.run(
            ["timeout", "-s", "INT", str(args.timeout), "./start-server.sh",
             "-servername", args.name, "-adminpassword", args.adminpassword],
            cwd=game_dir, stdout=logf, stderr=subprocess.STDOUT,
        )

    return summarise_server_log(log_path, submods)


def summarise_server_log(log_path, submods):
    text = log_path.read_text(encoding="utf-8", errors="replace")
    lines = text.splitlines()
    t = Tally()

    started = any("SERVER STARTED" in ln for ln in lines)
    loaded = [m for m in submods if any(f"loading {m}" in ln for ln in lines)]
    inits = [ln.split(">", 1)[-1].strip() for ln in lines if "[LatteNight" in ln]

    # Lua errors attributable to our mods, and vanilla Lua errors separately.
    our_lua = [ln for ln in lines
               if "ERROR" in ln and "Lua" in ln and "LatteNight" in ln]
    vanilla_lua = [ln for ln in lines
                   if "ERROR" in ln and "Lua(Vanilla)" in ln]

    print(f"  server started:   {'yes' if started else bold(err('NO'))}")
    print(f"  submods loaded:   {len(loaded)}/{len(submods)} "
          f"({', '.join(loaded) or 'none'})")
    for line in inits:
        print(f"  {ok('init')}  {line}")

    for m in submods:
        if m not in loaded:
            t.error(f"{m} did not load")
    if not started:
        t.error("server never reached SERVER STARTED")
    for ln in our_lua:
        t.error("Lua error from our code: " + ln.strip()[:160])
    if vanilla_lua:
        print(f"  {warn('note')}  {len(vanilla_lua)} vanilla Lua warning(s)/error(s) "
              f"(not ours)")
    return t.summary()


# --------------------------------------------------------------------------- #
# package
# --------------------------------------------------------------------------- #
INCLUDE = ["Contents", "workshop.txt", "preview.png"]


def cmd_package(args):
    out_root = Path(args.out).expanduser() if args.out else (REPO / "build")
    staging = out_root / "LatteNightZomboid"
    print(bold(f"Packaging Workshop item into {staging}\n"))
    if staging.exists():
        shutil.rmtree(staging)
    staging.mkdir(parents=True)

    count = 0
    for name in INCLUDE:
        src = REPO / name
        if not src.exists():
            print(f"  {warn('WARN')}  missing {name}")
            continue
        dest = staging / name
        if src.is_dir():
            shutil.copytree(src, dest)
            count += sum(1 for _ in dest.rglob("*") if _.is_file())
        else:
            shutil.copy2(src, dest)
            count += 1
        print(f"  {ok('OK')}    {name}")

    total = sum(f.stat().st_size for f in staging.rglob("*") if f.is_file())
    print(f"\n  {count} files, {total / 1024:.0f} KiB")

    if args.zip:
        archive = shutil.make_archive(str(out_root / "LatteNightZomboid"),
                                      "zip", root_dir=staging.parent,
                                      base_dir="LatteNightZomboid")
        print(f"  {ok('OK')}    {archive}")
    return 0


# --------------------------------------------------------------------------- #
def build_parser():
    p = argparse.ArgumentParser(
        prog="lnz", description="Development CLI for LatteNightZomboid.")
    sub = p.add_subparsers(dest="command", required=True)

    sub.add_parser("validate", help="check structure, mod.info and translations")

    sp = sub.add_parser("install", help="link/copy submods into <zomboid>/mods")
    sp.add_argument("--zomboid-dir", help="PZ user folder (default ~/Zomboid)")
    sp.add_argument("--copy", action="store_true", help="copy instead of symlink")

    sp = sub.add_parser("uninstall", help="remove installed submods")
    sp.add_argument("--zomboid-dir", help="PZ user folder (default ~/Zomboid)")

    sp = sub.add_parser("weights", help="sanity-check weights.csv")
    sp.add_argument("--heavy", type=float, default=50.0,
                    help="flag weights above this many kg (default 50)")
    sp.add_argument("--top", type=int, default=15,
                    help="how many heavy outliers to list (default 15)")

    sp = sub.add_parser("server", help="run the dedicated server with the submods")
    sp.add_argument("--game-dir", help="ProjectZomboid folder (or set PZ_GAME_DIR)")
    sp.add_argument("--zomboid-dir", help="PZ user folder (default ~/Zomboid)")
    sp.add_argument("--name", default="lnzdev", help="server name (default lnzdev)")
    sp.add_argument("--adminpassword", default="lnzdevpass",
                    help="admin password for the test server")
    sp.add_argument("--timeout", type=int, default=180,
                    help="seconds to run before stopping (default 180)")
    sp.add_argument("--log", help="log file path")
    sp.add_argument("--no-install", action="store_true",
                    help="do not (re)link submods first")

    sp = sub.add_parser("package", help="assemble the Workshop upload folder")
    sp.add_argument("--out", help="output folder (default <repo>/build)")
    sp.add_argument("--zip", action="store_true", help="also make a zip")
    return p


def main(argv=None):
    args = build_parser().parse_args(argv)
    handlers = {
        "validate": cmd_validate,
        "install": cmd_install,
        "uninstall": cmd_uninstall,
        "weights": cmd_weights,
        "server": cmd_server,
        "package": cmd_package,
    }
    return handlers[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
