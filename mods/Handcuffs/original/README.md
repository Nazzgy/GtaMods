# Original movement with HUD03 and Align01

Use this variant to reproduce the original approach behavior and local animation files. The [standard project](../README.md) uses a different approach task. Install only one variant. Both omit the radio.

**Compatibility warning.** The VISE 0.9.1 validator flags the original straight-line walking task as a potential crash hazard due to its packed by-value argument. It also reports that the arrest-in-progress query always returns false on 1.0.2.1. The patch restores those calls for comparison. The standard project's passing validation does not cover this variant.

Run the following from the checkout root in PowerShell with Python 3 and Git. It downloads the MIT-licensed VISE animation compiler, checks its SHA-256, applies the source changes in a new temporary directory and rebuilds both custom animation dictionaries. No game files are modified.

```powershell
$ErrorActionPreference='Stop'
$root=(Resolve-Path mods/Handcuffs).Path
$src=Join-Path $root original
$work=New-Item -ItemType Directory (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString()))
$writer=Join-Path $work zcd_write.py
Invoke-WebRequest 'https://raw.githubusercontent.com/letilav0/VISE/v0.9.1/scripts/stream-anim/zcd_write.py' -OutFile $writer
if((Get-FileHash $writer).Hash -ne 'E93331E3460A3DA0F24E27CE698AB135048F1853F923EF2EE1176D6A883B7C5D'){throw 'Unexpected compiler'}
$dest=New-Item -ItemType Directory (Join-Path $work Handcuffs)
Push-Location $dest
try {
    New-Item -ItemType Directory scripts | Out-Null
    foreach($name in 'Handcuffs','HandcuffsSpawn','HandcuffsLoadout','HandcuffsWindows'){
        $text=[IO.File]::ReadAllText("$root/scripts/$name.luau").Replace("`r`n","`n")
        [IO.File]::WriteAllText("$dest/scripts/$name.luau",$text)
    }
    $patch=Join-Path $work v105.patch
    [IO.File]::WriteAllText($patch,[IO.File]::ReadAllText("$src/v105.patch").Replace("`r`n","`n"))
    git -c core.autocrlf=false apply --no-index $patch
    if($LASTEXITCODE){throw 'Source patch failed'}
    $expected=@{
        hc_motion85='3FBF0D0EE24A9580D1CDA349E8458681D84BC3C90ED75C5BAFE039116D37D364'
        hc_legroom106='0011941FC7AABA548268FF79BB644BA296E4F9AC90C53CE6BB92F9E2AF0A2DED'
    }
    foreach($id in $expected.Keys){
        python -I -B $writer --spec "$src/$id.vanim.json" --out mods/stream
        if($LASTEXITCODE -or (Get-FileHash "mods/stream/addon/$id.zcd").Hash -ne $expected[$id]){throw "Animation mismatch for $id"}
    }
    Write-Output $dest.FullName
} finally { Pop-Location }
```

The printed folder contains the four scripts and both animation dictionaries. Use the same relative paths in an isolated offline VISE 0.9.1 profile with vise_helpers, body_prop, ui_kit_draw and ui_kit_font installed. The original script uses built-in clips and scripted posing. It does not explicitly request hc_sit, hc_rise or tuck. The dictionaries are included for setup parity. Rebuilding the files does not establish that the engine plays those clips.
