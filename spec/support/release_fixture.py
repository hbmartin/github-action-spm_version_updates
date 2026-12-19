"""Rehearse release decisions against local Git remotes without publishing anything."""
from contextlib import contextmanager
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / ".github/scripts"))
import release as gates

VERSION = "4.1.0"
TAG = "v" + VERSION
git = gates.git


@contextmanager
def refused():
    try:
        yield
    except (ValueError, RuntimeError, subprocess.CalledProcessError):
        return
    raise AssertionError("Expected a failed gate")


def fake_build(root, version):
    for path in gates.LOCKS:
        (root / path).parent.mkdir(exist_ok=True, parents=True)
        (root / path).write_text(f"PATH\n    {gates.CORE} ({version})\n"
                                 f"    {gates.PLUGIN} ({version})\n      {gates.CORE} (~> {version})\n")


def commit(message):
    git("add", ".")
    git("commit", "-qm", message)
    return git("rev-parse", "HEAD")


def publication():
    live = set()

    def versions(name):
        return {VERSION} if name in live else {"3.0.0"}

    def pending():
        return [name for name in (gates.CORE, gates.PLUGIN) if gates.pending(name, VERSION)]

    with patch.object(gates, "registry", side_effect=versions):
        assert gates.pending(gates.CORE, VERSION)
        live.add(gates.PLUGIN)
        with refused():
            gates.pending(gates.CORE, VERSION)
        live.clear()
        live.add(gates.CORE)
        assert pending() == [gates.PLUGIN]  # Retrying after the plugin job failed.
        live.add(gates.PLUGIN)
        assert pending() == []
    with patch.object(gates, "urlopen", side_effect=TimeoutError) as request, patch.object(gates.time, "sleep"):
        with refused():
            gates.pending(gates.CORE, VERSION)
        assert request.call_count == 3
    with patch.object(gates, "urlopen") as request, patch.object(gates.time, "sleep"):
        request.return_value.__enter__.return_value.read.return_value = b'{"error": "not a version list"}'
        with refused():
            gates.pending(gates.PLUGIN, VERSION)


def rehearse(strategy):
    git("init", "-q", "--bare", "../origin.git")
    git("init", "-q", "-b", "main")
    git("config", "user.name", "Release fixture")
    git("config", "user.email", "release@example.org")
    git("remote", "add", "origin", "../origin.git")
    guard = Path(".github/scripts/check_release_major.sh")
    guard.parent.mkdir(parents=True)
    guard.write_bytes((ROOT / guard).read_bytes())
    source = Path(gates.VERSION)
    source.parent.mkdir(parents=True)
    source.write_text('VERSION = "4.0.0"\n')
    fake_build(Path.cwd(), "4.0.0")
    original = commit("Initial state")
    git("switch", "-qc", "review")
    for invalid in ("4.0.0", "v4.1.0", "4.0.1.pre"):
        with refused():
            gates.prepare(invalid)
    with patch.object(gates, "build", side_effect=RuntimeError("lock refresh failed")), refused():
        gates.prepare(VERSION)
    assert not git("status", "--porcelain") and not git("tag")
    with patch.object(gates, "build", side_effect=fake_build):
        gates.prepare(VERSION)
    assert not git("tag")
    Path("README.md").write_text("review changes")
    commit("Review")
    git("switch", "-q", "main")
    if strategy == "squash":
        git("merge", "--squash", "review")
        commit("Squash")
    else:
        git("merge", "--no-ff", "-m", "Merged", "review")
    git("push", "-q", "origin", "main")
    sha = git("rev-parse", "HEAD")
    stable = dict(tag_name=TAG, draft=False, prerelease=False, published_at="2026-01-01")

    def api(endpoint):
        if endpoint.startswith("pulls/"):
            return dict(merged=True, base={"ref": "main"}, merge_commit_sha=sha)
        if endpoint.startswith("actions/"):
            return dict(workflow_runs=[dict(head_sha=sha, conclusion=conclusion)])
        return stable

    with patch.object(gates, "github", side_effect=api), patch.object(gates, "registry", return_value={VERSION}):
        conclusion = "failure"
        with refused():
            gates.tag_release(VERSION, "42")
        assert not gates.refs()
        conclusion = "success"
        gates.tag_release(VERSION, "42")
        gates.tag_release(VERSION, "42")
        assert gates.refs() == {TAG: sha}
        for key in ("draft", "prerelease"):
            stable[key] = True
            with refused():
                gates.promote(TAG)
            stable[key] = False
        with patch.object(gates, "registry", return_value=set()), patch.object(gates.time, "sleep"), refused():
            gates.promote(TAG)
        assert gates.refs() == {TAG: sha}
        gates.promote(TAG)
        gates.promote(TAG)
        assert gates.refs() == {TAG: sha, "v4": sha}
        git("fetch", "-q", "--tags", "origin")
        Path("README.md").write_text("correction")
        correction = commit("Docs only")
        gates.docs()
        Path("code.rb").write_text("change")
        newest = commit("New release")
        with refused():
            gates.docs()
        git("push", "-q", "origin", f"{newest}:refs/tags/v4.2.0",
            f"--force-with-lease=refs/tags/v4:{sha}", f"{newest}:refs/tags/v4")
        git("switch", "-q", "--detach", sha)
        with refused():
            gates.promote(TAG)
        assert gates.refs()["v4"] == newest
        assert gates.refs()[TAG] == sha and sha not in (original, correction)


publication()
for style in ("squash", "merge"):
    with tempfile.TemporaryDirectory() as directory:
        app = Path(directory) / "app"
        app.mkdir()
        os.chdir(app)
        try:
            rehearse(style)
        finally:
            os.chdir(ROOT)
print("Verified registry retries, squash and merge releases, docs and promotion.")
