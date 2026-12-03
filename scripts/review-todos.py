"""Report repository TODOs whose review condition has been reached."""

import json
import re
import subprocess
import sys
from datetime import date
from functools import cache
from pathlib import Path
from urllib.request import urlopen


def annotations():
    # Git supplies tracked working-tree content and skips binary files.
    result = subprocess.run(
        ["git", "grep", "-nIzF", "TODO(", "--", ".", ":(exclude)secrets/**"],
        stdout=subprocess.PIPE,
    )
    if result.returncode not in (0, 1):  # git grep returns 1 for no matches
        result.check_returncode()
    for path, number, line in re.findall(rb"([^\0]+)\0(\d+)\0([^\n]*)\n", result.stdout):
        comment = re.search(
            r"(?:#|//|--|/\*|<!--)\s*(TODO\(.*)", line.decode(errors="replace")
        )
        if comment:
            location = f"{path.decode(errors='replace')}:{number.decode()}"
            yield location, comment[1].strip().removesuffix("-->").removesuffix("*/").strip()


def locked_input(name):
    lock = json.loads(Path("flake.lock").read_text())
    nodes = lock["nodes"]

    def resolve(path):
        node = nodes[lock["root"]]
        for component in path:
            ref = node["inputs"][component]
            node = nodes[ref] if isinstance(ref, str) else resolve(ref)
        return node

    return resolve([name])["locked"]


def github(endpoint):
    with urlopen(f"https://api.github.com/repos/{endpoint}", timeout=15) as response:
        return json.load(response)


@cache
def review_reason(tag):
    if re.fullmatch(r"date:\d{4}-\d{2}-\d{2}", tag):
        deadline = date.fromisoformat(tag.removeprefix("date:"))
        return f"review date {deadline}" if date.today() >= deadline else None

    if issue := re.fullmatch(r"([\w.-]+/[\w.-]+)#([1-9]\d*)", tag):
        repo, number = issue.groups()
        item = github(f"{repo}/issues/{number}")
        if item["state"] != "closed":
            return None
        if "pull_request" in item:
            pull = github(f"{repo}/pulls/{number}")
            return "PR merged" if pull["merged_at"] else "PR closed without merging"
        return f"issue closed ({item.get('state_reason') or 'unspecified reason'})"

    if commit := re.fullmatch(r"([\w-]+)#([0-9a-fA-F]{7,40})", tag):
        name, sha = commit.groups()
        pin = locked_input(name)
        if pin["type"] != "github":
            raise ValueError(f"{name} must be a GitHub flake input for a commit comparison")
        rev = pin["rev"]
        if sha.lower() != rev.lower():
            comparison = github(f"{pin['owner']}/{pin['repo']}/compare/{sha}...{rev}?per_page=1")
            if comparison["status"] not in ("ahead", "identical"):
                return None
        return f"{name} at {rev[:12]} contains {sha}"

    if package := re.fullmatch(r"([\w-]+(?:\.[\w-]+)*)@([^\s@()]+)", tag):
        attr, expected = package.groups()
        result = subprocess.run(
            ["nix", "eval", "--raw", "--no-update-lock-file",
             "--inputs-from", ".", f"nixpkgs#{attr}.version"],
            text=True,
            capture_output=True,
        )
        if result.returncode:
            raise ValueError(result.stderr.strip() or f"could not evaluate {attr}.version")
        current = result.stdout
        return f"{attr} changed from {expected} to {current}" if current != expected else None

    raise ValueError(f"unrecognized review condition {tag!r}")


def main():
    checked = due = errors = 0
    for location, annotation in annotations():
        checked += 1
        try:
            tag, separator, task = annotation.removeprefix("TODO(").partition("):")
            if not separator or not task.strip():
                raise ValueError("expected a parenthesized trigger followed by a colon and a task")
            reason = review_reason(tag)
        except (ValueError, KeyError, OSError) as exc:
            print(f"{location}: could not check {annotation} ({exc})", file=sys.stderr)
            errors += 1
            continue
        if reason:
            print(f"{location}: {tag} — {reason}\n  {task.strip()}")
            due += 1
    print(f"{checked} tagged, {due} due, {errors} errors")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
