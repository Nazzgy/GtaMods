@echo off
setlocal
cd /d "%~dp0"
set "sdk=%~dp0..\Kerosene-0.14.2-alpha\sdk\vicehook"
if defined VICEHOOK_SDK set "sdk=%VICEHOOK_SDK%"
where cl >nul 2>nul
if errorlevel 1 (
    for /f "usebackq delims=" %%I in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do call "%%I\VC\Auxiliary\Build\vcvars64.bat" >nul
)
if not exist build mkdir build
set "TEMP=%~dp0build"
set "TMP=%~dp0build"
lib /nologo /machine:x64 /def:"%sdk%\ViceHook.def" /out:build\ViceHook.lib || exit /b 1
cl /nologo /utf-8 /std:c++17 /EHsc /MT /W4 /O2 /Brepro /I"%sdk%\inc" /Fo:build\Lucia.obj /LD Lucia.cpp build\ViceHook.lib /link /OUT:Lucia.asi /IMPLIB:build\Lucia.lib || exit /b 1
dumpbin /nologo /imports Lucia.asi >build\imports.txt || exit /b 1
if not exist PartnerTest.cpp exit /b 0
cl /nologo /utf-8 /std:c++17 /EHsc /MT /W4 /O2 /Brepro /Fo:build\PartnerTest.obj /Fe:build\PartnerTest.exe PartnerTest.cpp || exit /b 1
build\PartnerTest.exe %*
exit /b %errorlevel%
