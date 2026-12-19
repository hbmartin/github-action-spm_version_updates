"""Rehearse release decisions against local Git remotes without publishing anything."""
from contextlib import contextmanager
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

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


def maintenance():
    """Release a v3 patch after main has moved on, using tools outside the target tree."""
    branch = gates.V3_BRANCH
    old, patch_version = "3.1.0", "3.1.1"
    git("switch", "-qc", branch)
    Path(gates.GUARD).write_text('[[ $1 == 3.* ]]\n')
    Path(gates.VERSION).write_text(f'VERSION = "{old}"\n')
    fake_build(Path.cwd(), old)
    previous = commit("Historical v3 checkout")
    git("push", "-q", "origin", f"{previous}:refs/tags/v{old}")
    assert not Path(".github/scripts/release.py").exists()
    checked = []

    def api(endpoint):
        if endpoint.startswith("pulls/"):
            return dict(merged=True, base={"ref": base}, merge_commit_sha=sha)
        if endpoint.startswith("actions/"):
            query = parse_qs(urlsplit(endpoint).query)
            assert query == dict(branch=[branch], event=["push"], head_sha=[sha])
            checked.append(endpoint.split("/")[2])
            return dict(workflow_runs=[dict(head_sha=sha, conclusion="success")])
        tag = TAG if endpoint == "releases/latest" else endpoint.split("/")[-1]
        return dict(tag_name=tag, draft=False, prerelease=False, published_at="2026-01-01")

    with patch.object(gates, "github", side_effect=api), patch.object(gates, "registry", return_value={old, patch_version}):
        gates.promote("v" + old)
        assert gates.refs()["v3"] == previous
        git("switch", "-qc", "patch-review")
        with patch.object(gates, "build", side_effect=fake_build):
            gates.prepare(patch_version)
        git("switch", "-q", branch)
        git("merge", "--no-ff", "-m", "Maintenance release", "patch-review")
        sha = git("rev-parse", "HEAD")
        git("push", "-q", "origin", branch)
        base = "unrelated"
        with refused():
            gates.tag_release(patch_version, "43")
        base = branch
        with refused():
            gates.tag_release("4.2.0", "43")
        gates.tag_release(patch_version, "43")
        assert checked == ["lint_and_test.yml", "e2e.yml"]
        v4 = gates.refs()["v4"]
        gates.promote("v" + patch_version)
        with refused():
            gates.docs()
        git("switch", "-q", "--detach", previous)
        with refused():
            gates.promote("v" + old)
        refs = gates.refs()
        assert refs["v3"] == refs["v" + patch_version] == sha
        assert refs["v" + old] == previous and refs["v4"] == v4


def historical_major():
    """A missing guard is acceptable only for a known, already published commit."""
    Path(gates.GUARD).unlink()
    Path(gates.VERSION).write_text('VERSION = "2.0.0"\n')
    fake_build(Path.cwd(), "2.0.0")
    sha = commit("Before the guard")
    git("push", "-q", "origin", f"{sha}:refs/tags/v2.0.0")
    with refused():
        gates.verify_version("v2.0.0", sha, promotion=True)
    stable = dict(tag_name="v2.0.0", draft=False, prerelease=False, published_at="2022-01-01")
    with patch.dict(gates.PRE_GUARD, {"v2.0.0": sha}), patch.object(gates, "github", return_value=stable), \
            patch.object(gates, "registry", return_value={"2.0.0"}):
        with refused():
            gates.verify_version("v2.0.0", sha)
        gates.promote("v2.0.0")
        assert gates.refs()["v2"] == sha


def correct_example():
    recipe = Path("examples/tracking.yml")
    guide = Path("docs/cookbook.md")
    original = recipe.read_text()
    revised = "# Released example correction\n" + original
    assert original in guide.read_text()
    recipe.write_text(revised)
    guide.write_text(guide.read_text().replace(original, revised))
    commit("Correct the released recipe and generated excerpt")
    gates.docs()
    preview = Path("examples/preview.yml")
    preview.write_text(revised)
    commit("Unreleased preview")
    with refused():
        gates.docs()
    preview.unlink()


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
    for path in ("examples/tracking.yml", "docs/cookbook.md"):
        Path(path).parent.mkdir(exist_ok=True)
        shutil.copyfile(ROOT / path, path)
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
        correct_example()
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
    if strategy == "merge":
        maintenance()
        historical_major()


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
print("Verified release gates, example corrections, v3 maintenance and historical promotion.")
