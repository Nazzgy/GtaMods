# Lucia

Offline story-mode ViceHook script for game build 1.0.2.1, x64 Windows. Requires ViceHook and a saved Kerosene body preset. Use stock Kerosene without any integrated partner logic.

The script reads Kerosene/bodyshape.ini relative to Lucia.asi. It applies the saved lucia.body.* controls relative to lucia.base.* to the already active story partner when Jason is the controlled character. It neither summons a character nor limits activation to phone calls. It does not update pose, bounce, height, face, outfits or save files. It checks every two seconds and applies only differing controls that have matching saved baselines. Unsupported builds are disabled. ViceHook.log records startup and the first applied change.

Place Lucia.asi alongside Kerosene.asi with the game closed. Keep LICENSE.Kerosene, LICENSE.ViceHook and NOTICE.md with the plugin. Remove only Lucia.asi to disable it on next launch.

## Build and verification

Copy this source folder to a separate writable build directory outside the checkout. Set VICEHOOK_SDK to the directory containing ViceHook.def and inc from the matching Kerosene source SDK. Run build.cmd with the Visual Studio x64 C++ tools. The default SDK location is the sibling Kerosene-0.14.2-alpha/sdk/vicehook. Set VICEHOOK_SDK to override it. The build runs a synthetic parser test. An optional single argument gives a read-only path to the specific local nine-slider fixture. This test assumes the fixture values used when this plugin was built. It never loads the game.

## Credits

The body control definitions and functions in Partner.h and Lucia.cpp are adapted from ACDevkit Kerosene v0.14.2-alpha under the MIT license. This standalone version removes menu and pose features and uses the existing partner in a read-only-preset workflow. ViceHook SDK wrappers include generated names from ScriptHook VI NativeDB under CC BY 4.0. See the accompanying notices.
