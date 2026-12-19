"""Release gates. Run from the repository root. Only tag and promote write remote refs."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlencode
from urllib.request import urlopen

CORE = "spm_version_updates"
PLUGIN = "danger-spm_version_updates"
VERSION = f"gems/{CORE}/lib/{CORE}/version.rb"
LOCKS = ["Gemfile.lock", "action/Gemfile.lock"]
GUARD = ".github/scripts/check_release_major.sh"
V3_BRANCH = "maintenance/v3"
# Only the original v2 release predates the major guard. Never exempt new tags.
PRE_GUARD = {"v2.0.0": "77ecdd3798d102e93b3b5ab78130e6a740d35ed3"}
RELEASED_EXAMPLES = {"examples/basic.yml", "examples/xcode.yml", "examples/pull-request.yml",
                     "examples/tracking.yml", "examples/danger.yml", "examples/bump-v3.yml", "examples/bump.yml"}
STABLE = r"(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)"


def run(*args, cwd=None):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def git(*args):
    return run("git", *args)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def numbers(version):
    require(re.fullmatch(STABLE, version), "Expected a stable X.Y.Z version")
    return tuple(map(int, version.split(".")))


def source_version(commit):
    source = git("show", f"{commit}:{VERSION}")
    return re.search(r'VERSION = "([^"]+)"', source)[1]


def verify_version(tag, commit, *, promotion=False):
    version = tag.removeprefix("v")
    numbers(version)
    require(tag == "v" + source_version(commit), "Tag and checked-in version disagree")
    if not git("ls-tree", commit, "--", GUARD):
        require(promotion and PRE_GUARD.get(tag) == commit, "Missing release guard")
    else:
        require(git("show", f"{commit}:{GUARD}") == Path(GUARD).read_text().strip(),
                "Run from the matching release line")
        run("bash", GUARD, version)
    for path in LOCKS:
        require(f"    {CORE} ({version})" in git("show", f"{commit}:{path}").splitlines(),
                f"{path} is out of date")
    root_lock = git("show", f"{commit}:Gemfile.lock")
    require(f"{PLUGIN} ({version})" in root_lock and f"{CORE} (~> {version})" in root_lock,
            "Plugin or core requirement differs from the release version")
    return version


def build(root, version):
    for directory in (root, root / "action", root / "gems" / CORE, root / "gems" / PLUGIN):
        run("bundle", "lock", cwd=directory)
    for name in (CORE, PLUGIN):
        directory = root / "gems" / name
        run("bundle", "install", cwd=directory)
        run("bundle", "exec", "rake", "build", cwd=directory)
        require((directory / "pkg" / f"{name}-{version}.gem").exists(), f"Missing {name} {version}")
    subprocess.run(["bundle", "install"], cwd=root / "action", check=True, env=dict(os.environ, BUNDLE_FROZEN="true"))


def prepare(version):
    require(not git("status", "--porcelain"), "Commit or stash changes before preparing a release")
    branch = git("symbolic-ref", "--short", "HEAD")
    require(branch not in ("main", "master", V3_BRANCH), "Switch to a release branch first")
    base = git("rev-parse", "HEAD")
    current = source_version(base)
    require(numbers(version) > numbers(current), "Release version must increase")
    run("bash", GUARD, version)
    # Install and build in a disposable checkout. A failed lock refresh never
    # touches the maintainer's working tree, index or ignored lockfiles.
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        git("clone", "--quiet", "--no-tags", "--no-hardlinks", ".", temp)
        source = root / VERSION
        source.write_text(source.read_text().replace(f'VERSION = "{current}"', f'VERSION = "{version}"'))
        build(root, version)
        require(git("rev-parse", "HEAD") == base and not git("status", "--porcelain"),
                "Checkout changed during preparation")
        paths = [VERSION, *LOCKS]
        for path in paths:
            Path(path).write_bytes((root / path).read_bytes())
        git("commit", "--only", "-m", f"Prepare v{version}", "--", *paths)
    base_branch = f"main or {V3_BRANCH} for maintenance" if numbers(version)[0] == 3 else "main"
    print(f"Review v{version} from {branch}. Push the branch without tags and open a release PR against {base_branch}.")
    print(f"After merge and green CI run bundle exec rake 'release:tag[{version},PR_NUMBER]'")


def refs():
    lines = git("ls-remote", "--tags", "origin").splitlines()
    return {ref.removeprefix("refs/tags/"): sha for sha, ref in (line.split() for line in lines)}


def target(tags, tag):
    return tags.get(tag + "^{}", tags.get(tag))


def github(endpoint):
    return json.loads(run("gh", "api", "repos/{owner}/{repo}/" + endpoint))


def tag_release(version, pr):
    major = numbers(version)[0]
    require(pr.isdecimal(), "Supply a merged release PR number")
    info = github(f"pulls/{pr}")
    branch = info["base"]["ref"]
    require(info["merged"] and (branch == "main" or (branch == V3_BRANCH and major == 3)),
            "Expected a merged release PR on main or a v3 release on maintenance/v3")
    sha = info["merge_commit_sha"]
    require(re.fullmatch("[0-9a-f]{40}", sha), "Missing merged commit")
    git("fetch", "--no-tags", "origin", branch)
    git("merge-base", "--is-ancestor", sha, "FETCH_HEAD")
    tag = f"v{version}"
    verify_version(tag, sha)
    remote = target(refs(), tag)
    if remote:
        require(remote == sha, "Exact tag already points elsewhere")
        return
    query = urlencode(dict(head_sha=sha, event="push", branch=branch))
    for workflow in ("lint_and_test.yml", "e2e.yml"):
        runs = github(f"actions/workflows/{workflow}/runs?{query}")["workflow_runs"]
        require(runs and runs[0]["head_sha"] == sha and runs[0]["conclusion"] == "success",
                f"Wait for successful {workflow} on {sha}")
    git("push", "--no-follow-tags", "origin", f"{sha}:refs/tags/{tag}")


def registry(name):
    with urlopen(f"https://rubygems.org/api/v1/versions/{name}.json", timeout=15) as response:
        entries = json.load(response)
    require(isinstance(entries, list) and entries, f"Missing registry history for {name}")
    require(all(isinstance(row, dict) and isinstance(row.get("number"), str) and row["number"] for row in entries),
            f"Invalid registry response for {name}")
    return {row["number"] for row in entries}


def available(name, version, wait=False):
    attempts = 10 if wait else 3
    for attempt in range(attempts):
        try:
            if version in registry(name):
                return True
            if not wait:
                return False
        except (OSError, ValueError) as error:
            if attempt + 1 == attempts:
                raise RuntimeError(f"RubyGems lookup failed for {name}") from error
        if attempt + 1 < attempts:
            time.sleep(10)
    raise RuntimeError(f"{name} {version} is still unavailable. Retry the publication job.")


def pending(name, version):
    require(name in (CORE, PLUGIN), "Unknown gem")
    core = available(CORE, version, wait=name == PLUGIN)
    plugin = available(PLUGIN, version)
    require(core or not plugin, "Plugin exists without core. Inspect the registry before retrying.")
    return not (core if name == CORE else plugin)


def published(tag):
    release = github("releases/tags/" + tag)
    require(release["tag_name"] == tag and not release["draft"] and not release["prerelease"]
            and release["published_at"], "Expected a published stable release")


def promote(tag):
    sha = git("rev-parse", "HEAD")
    version = verify_version(tag, sha, promotion=True)
    published(tag)
    for name in (CORE, PLUGIN):
        available(name, version, wait=True)
    major = tag.split(".")[0]
    for _ in range(3):
        tags = refs()
        require(target(tags, tag) == sha, "Checkout differs from remote exact tag")
        old = target(tags, major)
        if old == sha:
            return
        if old:
            previous = [numbers(key[1:]) for key in tags if key.startswith(major + ".")
                        and re.fullmatch("v" + STABLE, key) and target(tags, key) == old]
            require(previous and max(previous) < numbers(version), "Stale release or unknown floating tag")
        ref = "refs/tags/" + major
        try:
            git("push", "--no-follow-tags", f"--force-with-lease={ref}:{tags.get(major, '')}",
                "origin", f"{sha}:{ref}")
            return
        except subprocess.CalledProcessError:
            if refs().get(major) == tags.get(major):
                raise
    raise RuntimeError("Concurrent promotions. Retry the newest published release.")


def docs():
    latest = github("releases/latest")["tag_name"]
    version = verify_version(latest, "HEAD")
    published(latest)
    git("merge-base", "--is-ancestor", latest, "HEAD")
    changed = git("diff", "--no-renames", "--name-only", latest, "HEAD").splitlines()
    for path in changed:
        require(path.startswith(("docs/", "templates/")) or path in RELEASED_EXAMPLES
                or path in ("README.md", "MAINTENANCE.md", ".yardopts", "examples/README.md",
                            f"gems/{CORE}/README.md", f"gems/{PLUGIN}/README.md"),
                f"Non-documentation change since {latest} in {path}. Use a docs branch from the release.")
    print(f"Building documentation for {version}")


def main(command, *args):
    if command == "prepare":
        prepare(*args)
    elif command == "tag":
        tag_release(*args)
    elif command == "promote":
        promote(*args)
    elif command == "docs":
        docs()
    elif command in ("pending", "confirm"):
        tag, name = args
        version = verify_version(tag, "HEAD")
        if command == "pending":
            print("publish=" + str(pending(name, version)).lower())
        else:
            available(name, version, wait=True)
    else:
        raise ValueError("Unknown release operation")


if __name__ == "__main__":
    main(*sys.argv[1:])
