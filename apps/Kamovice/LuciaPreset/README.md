# Kamovice Lucie

Use the separate [Lucia companion plugin](Lucia/README.md) to apply the saved body settings to the active partner while playing as Jason. It requires ViceHook and is built separately from this preset tool.

[Download Kamovice-Lucie.exe](https://github.com/Nazzgy/GtaMods/releases/download/kamovice-lucie-v1.0.0/Kamovice-Lucie.exe) for Windows with .NET Framework 4.8, VODKA and Kerosene. The program runs independently of Motion Studio and VISE. It uses the Body Shape settings format observed in Kerosene 0.14.2-alpha.

1. Close the game and runner. Start the EXE from a writable folder.
2. Check the detected folder. Use **Vybrat…** to select the correct `vodka.exe` if needed.
3. Choose **Použít preset Lucie** and confirm the target. Start the game after the tool reports success.

The tool updates nine body and two bounce settings in `mods/Kerosene/bodyshape.ini`. It preserves Jason's settings, Lucia's original baseline and size, and other keys. Each change saves the previous file in `mods/Kerosene/Backups-Lucie`. An empty backup represents a first installation with no previous file. No backup is created when the settings already match.

To undo a change, close the game, choose **Obnovit ze zálohy** and select the desired backup from that installation. Only the eleven managed keys are restored, so later changes to Jason remain intact. Missing keys are removed. A restore also creates a backup.

## Build and check

Run in this directory with PowerShell on Windows. The release includes an optional custom icon. To use your own, add `/win32icon:your.ico` to the first compiler command.

```powershell
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$out = New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString()))
& $compiler /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 /r:System.Web.Extensions.dll "/out:$out/Kamovice-Lucie.exe" LuciaPreset.cs
if ($LASTEXITCODE) { throw 'Build failed' }
& $compiler /nologo /codepage:65001 "/reference:$out/Kamovice-Lucie.exe" "/out:$out/Test.exe" Test.cs
if ($LASTEXITCODE) { throw 'Test build failed' }
& "$out/Test.exe"
if ($LASTEXITCODE) { throw 'Checks failed' }
```

The checks use synthetic files in a unique temporary directory and require the game and runner to be closed. They cover applying and restoring a preset, preserving unrelated values, missing files, duplicate keys and invalid inputs. Gameplay remains unverified.
