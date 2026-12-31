"""Validate the proposed release against the actual PR base, without network access."""
import json
import os
from pathlib import Path
import re
import subprocess


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path, ref=None):
    if ref is None:
        return Path(path).read_text(encoding="utf-8")
    return subprocess.check_output(["git", "show", f"{ref}:{path}"], text=True)


def version(value):
    require(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", value),
            "Expected X.Y.Z without leading zeroes")
    return tuple(map(int, value.split(".")))


def metadata(ref=None):
    notes = read("CHANGELOG.md", ref)
    sections = re.split(r"^## ", notes, flags=re.M)[1:]
    if sections and sections[0].splitlines()[0] == "Unreleased":
        sections.pop(0)
    require(sections, "Missing versioned changelog entry")
    heading, _, body = sections[0].partition("\n")
    script = read("build.sh", ref)
    numbers = re.findall(r"<key>CFBundleShortVersionString</key><string>([0-9.]+)</string>", script)
    builds = re.findall(r"<key>CFBundleVersion</key><string>([1-9][0-9]*)</string>", script)
    require(len(numbers) == len(builds) == 1, "Expected one bundle version and build")
    number, build = numbers[0], int(builds[0])
    require(heading.split()[0] == number, "Changelog must match build.sh")
    require(type(build) is int and build >= 0 and (build > 0 or number == "0.0.0"),
            "Invalid build number")
    require(body.strip(), "Missing release notes")
    return version(number), build


def check(previous, current, promotion):
    if previous == current:
        require(not promotion, "Prepare a new release before promotion")
        return
    (x, y, z), build = previous
    number, candidate = current
    require(number in {(x+1, 0, 0), (x, y+1, 0), (x, y, z+1)},
            "Bump exactly one major, minor or patch level")
    require(candidate > build, "Increase the build number")


def route(base, head, same_repo):
    require(base in {"develop", "main"}, "Target develop or main")
    if base == "main":
        require(same_repo and head == "develop", "Only this repository's develop may promote")
        return True
    require(head not in {"main", "develop"} or not same_repo, "Use a task branch")
    return False


def main():
    current = metadata()
    if os.getenv("GITHUB_EVENT_NAME") == "pull_request":
        pr = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())["pull_request"]
        base, head = pr["base"], pr["head"]
        promotion = route(base["ref"], head["ref"],
                          head["repo"]["full_name"] == base["repo"]["full_name"])
        if promotion:
            subprocess.run(["git", "merge-base", "--is-ancestor", base["sha"], head["sha"]],
                           check=True)
        previous = metadata(base["sha"])
        check(previous, current, promotion)
    print("Release metadata OK", current)


if __name__ == "__main__":
    main()
