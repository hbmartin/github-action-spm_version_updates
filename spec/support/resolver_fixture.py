"""Exercise the exact Python step from the preview workflow in disposable repos."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

REPO = Path(__file__).resolve().parents[2]
STEP = subprocess.check_output([
    "ruby", "-ryaml", "-e",
    'puts YAML.load_file("examples/bump.yml")["jobs"]["bump"]["steps"].find { |s| s["id"] == "resolve" }.fetch("run")'
], cwd=REPO, text=True)
OP = dict(manifest="Modules/Package.swift", lockfile="Modules/Package.resolved", package_identity="fixture")


def git(root, *args):
    return subprocess.check_output(["git", *args], cwd=root, text=True).strip()


def commit(root, message):
    git(root, "add", ".")
    git(root, "-c", "user.name=Fixture", "-c", "user.email=test@example.org", "commit", "-qm", message)


def resolve(root, operations, success=True, **extra):
    output = root.parent / "output"
    output.write_text("")
    env = dict(os.environ, OPERATIONS=json.dumps(operations), GITHUB_OUTPUT=str(output),
               RUNNER_TEMP=str(root.parent), **extra)
    result = subprocess.run([sys.executable, "-c", STEP], cwd=root, env=env, capture_output=True, text=True)
    assert (result.returncode == 0) == success, result.stderr
    return output.read_text().strip()


def fake(root):
    for key in ("manifest", "lockfile"):
        (root / OP[key]).touch()
    commit(root, "Initial files")
    swift = root.parent / "swift"
    swift.write_text("""#!/bin/sh
[ "$1" = package ] && [ "$2" = --scratch-path ] && [ -d "$3" ] && [ "$(dirname "$3")" = "$RUNNER_TEMP" ] || exit 1
shift 3
printf '%s %s\\n' "$PWD" "$*" >> ../../calls
case "$MODE" in
  update) echo changed >> Package.resolved ;;
  extra) touch surprise ;;
  fail) exit 1 ;;
esac
""")
    swift.chmod(0o755)
    paths = str(root.parent) + os.pathsep + os.environ["PATH"]
    calls = root.parent / "calls"
    for invalid in ({}, [OP, {}], [dict(OP, manifest="../Package.swift")],
                    [dict(OP, lockfile="/tmp/output")], [dict(OP, package_identity="--help")]):
        resolve(root, invalid, False, PATH=paths)
    assert not resolve(root, [], PATH=paths) and not calls.exists()
    assert not resolve(root, [OP], PATH=paths)
    resolve(root, [OP], False, PATH=paths, MODE="fail")
    resolve(root, [OP], False, PATH=paths, MODE="extra")
    (root / "Modules/surprise").unlink()
    calls.write_text("")
    assert resolve(root, [OP, OP, dict(OP, package_identity="second")], PATH=paths, MODE="update") == "ready=true"
    assert calls.read_text().splitlines() == [
        f"{root}/Modules update -- {identity}" for identity in ("fixture", "second")
    ]


def real(root):
    remote = root.parent / "fixture"
    remote.mkdir()
    git(remote, "init", "-q", "-b", "main")
    header = "// swift-tools-version: 5.9\nimport PackageDescription\n"
    (remote / "Package.swift").write_text(header + 'let package = Package(name: "fixture")\n')
    commit(remote, "Initial package")
    git(remote, "tag", "1.0.0")
    manifest, lock = (root / OP[key] for key in ("manifest", "lockfile"))
    for kind in ("exact", "branch"):
        requirement = 'exact: "1.0.0"' if kind == "exact" else 'branch: "main"'
        manifest.write_text(header + 'let package = Package(name: "App", dependencies: ['
                            f'.package(url: "{remote.as_uri()}", {requirement})])\n')
        subprocess.run(["swift", "package", "--scratch-path", root.parent / "initial", "resolve"],
                       cwd=manifest.parent, check=True)
        commit(root, "Pinned " + kind)
        (remote / "change").write_text(kind)
        commit(remote, kind)
        if kind == "exact":
            git(remote, "tag", "2.0.0")
            subprocess.run(["bundle", "exec", "ruby", "-rspm_version_updates/manifest_updater", "-e",
                            'ManifestUpdater.update_file(ARGV[0], [{type: "version", normalized_url: '
                            'GitOperations.trim_repo_url(ARGV[1]), requirement_kind: "exactVersion", '
                            'available_version: "2.0.0"}])', str(manifest), remote.as_uri()], cwd=REPO, check=True)
            assert 'exact: "2.0.0"' in manifest.read_text()
        assert resolve(root, [OP]) == "ready=true"
        assert json.loads(lock.read_text())["pins"][0]["state"]["revision"] == git(remote, "rev-parse", "HEAD")
        if kind == "branch":
            assert git(root, "diff", "--name-only") == OP["lockfile"]
        commit(root, "Updated " + kind)
        assert not resolve(root, [OP]) and not git(root, "status", "--porcelain")


with tempfile.TemporaryDirectory() as directory:
    workspace = Path(directory).resolve() / "app with spaces"
    (workspace / "Modules").mkdir(parents=True)
    git(workspace, "init", "-q")
    (workspace / ".gitignore").touch()
    (real if "--swift" in sys.argv else fake)(workspace)
