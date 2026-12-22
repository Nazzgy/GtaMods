Motion Studio 1.5.1 for Windows x64 | Interior editor

Extract the entire Motion folder to a writable location. Start Studio\MotionStudio.exe.
Use your own local 1.0.2.1 archives and VODKA 0.8.1. Windows needs .NET Framework 4.8 and a graphics driver that supports the world viewer.
The app reads the VODKA launcher configuration. If prompted, select vodka.exe and packs.rpf. No game files are bundled or changed.
Allow several minutes for the initial local library build. Keep Motion running until the models appear. The world viewer builds its own local index. Future starts reuse these files.
In Svět, click the 3D view and use WASD. Drag to look around. Scroll over the Leonida map to zoom. Click a map location to move the camera. Press V to expand or return. Map coordinates are approximate.
Optional local .motionworld projects go under Projects beside Studio. The third-party cast and wardrobe metadata is not bundled. See the Motion README for optional imports.
Svět > Interiéry opens the prop editor. Pick an object in 3D and press Delete. Use Ctrl+Z and Ctrl+Y for undo and redo. Save the project as .motionroom. Wait for the collision scan before choosing Export VISE. Review the proposed changes. The editor reads the stock game archives without modifying them.
Every interior export includes the Motion build of plugins/vise-vfs.asi for VISE 0.9.7. It is embedded in the editor and available offline. See licenses/Motion-VFS.txt for the version, SHA-256 and license. Use only one copy of vise-vfs.asi in the runner. Keep the runner's configuration files. Script-only edits can run without the module.
Re-export older projects to check nearby copies of the same model, including unselected props. When the export dialog says "Pouze tato budova", Motion writes one location-specific .zbn under mods/stream/MotionInterior/addon. Leave the filename and folder intact. Use the included VFS build with enable_stream_overrides = true. Stock 0.9.7 alone cannot register these bounds.
If collision is still loading or an obstruction remains, the script withdraws the hide and checks again while nearby. Look for [MotionInterior] blocked slot= and rechecked clear slot= in vise.log. Line tests sample each volume and cannot certify every path.
Blender and VISE are optional. Motion does not install scripts. Test the exported script, library and any matching bounds together in an isolated profile. Ctrl+Shift+I toggles script-only exports. A stock-name .zbn can affect every use of that interior. Restart after installing, switching or removing collision files. Items on top of a removed table are separate objects. Select them separately if needed. Check walkability in game.
See Licenses for component notices. The readers are GPL-3.0-only. The reader source is in mods/Motion/desktop. The pinned upstream reader source is linked in the Motion README. The Leonida artwork is supplied separately from the software licenses and is not covered by them.

https://github.com/Nazzgy/GtaMods/tree/main/mods/Motion
