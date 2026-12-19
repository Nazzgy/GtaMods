# Offline CI

The [Windows x64 workflow](../.github/workflows/offline.yml) runs on pull requests, pushes to `main` and manual dispatch. It checks repository hygiene and runs the Python unit tests before downloading the public [VISE 0.9.0](https://github.com/letilav0/VISE/releases/tag/v0.9.0) Developer SDK and Runner Bundle. The CLI verifies both ZIPs against its pinned SHA-256 hashes before using them.

To reproduce the checks, follow [first setup](development.md#first-setup) and run these commands from the checkout root. Stop at the first failure.

```powershell
python -I -B tools/check_tree.py
python -I -B -m unittest discover -s tools/tests -q
$checks = python -I -B tools/gtamods.py test --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Platform checks failed' }
python -I -B tools/gtamods.py package $checks.projects.'examples/Hello'.run
```

The workflow also generates [C++ and hybrid projects](native.md) in the disposable checkout, runs both in the VISE SDK host and packages the tested stages. The dedicated `test NightshiftLab` step keeps existing integration coverage for the native plugin and its Luau entry. It stays separate from the default platform suite. The job has read-only repository access, uses the runner's temporary directory for dependencies and builds, and uploads no artifacts. It never uses a live profile or starts the game.
