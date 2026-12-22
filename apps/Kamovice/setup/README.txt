Kamovice (Motion Studio) for Windows x64 | Preview 3.3 installer

Start Studio\Kamovice.exe. Keep the Studio folder together.
Run Kamovice-Setup-x64.exe to install for the current Windows user. Keep the suggested location or choose an empty folder. Use the Start menu or the optional desktop shortcut to open the app.
To update or repair, close Kamovice and select its current installation folder or its Studio subfolder. Check the target on the confirmation page. The installer makes a complete Kamovice-backup-* copy next to the installation before replacing bundled files. Projects, settings, favorites and extra files stay in place.
Use Windows Settings > Apps > Installed apps to uninstall a registered copy. Keep your backups. To return to an older portable version, close Kamovice and open the backup separately.
Use your own local 1.0.2.1 archives. Only live integration needs VODKA 0.8.1. Windows needs .NET Framework 4.8 and a graphics driver that supports the world viewer.
The app reads the VODKA launcher configuration. If prompted, select vodka.exe and packs.rpf. No game files are bundled or changed.
Allow several minutes for the initial local library build. Keep Kamovice running until the models appear. The world viewer builds its own local index. Future starts reuse these files.
In Svět, click the 3D view and use WASD. Drag to look around. Scroll over the Leonida map to zoom. Click a map location to move the camera. Press V to expand or return. Map coordinates are approximate.
Optional local .motionworld projects go under Projects beside Studio. Use Effects for static previews and Wardrobe for outfits. Ctrl+N opens another browser and Ctrl+K focuses search.
Svět > Upravit vybavení opens the prop editor. Pick an object in 3D and press Delete. Use Ctrl+Z and Ctrl+Y for undo and redo. Save the project as .motionroom. Wait for the collision scan before choosing Export VISE. Review the proposed changes. The editor reads the stock game archives without modifying them.
Each interior export includes InteriorObjRemove and runs independently of the Motion camera and pose scripts. Use the exported scripts/InteriorObjRemove.luau with its scripts/lib/interior_obj_remove.luau library. The default InteriorObjRemove package has an empty selection and would replace a configured entry.
Every interior export includes the editor's build of plugins/vise-vfs.asi for VISE 0.9.7. It is embedded in the editor and available offline. See licenses/Motion-VFS.txt for the version, SHA-256 and license. Use only one copy of vise-vfs.asi in the runner. Keep the runner's configuration files. Script-only edits can run without the module.
Re-export older projects to check nearby copies of the same model, including unselected props. When the export dialog says "Pouze tato budova", Motion writes one location-specific .zbn under mods/stream/InteriorObjRemove/addon. Leave the filename and folder intact. Use the included VFS build with enable_stream_overrides = true. Stock 0.9.7 alone cannot register these bounds.
If collision is still loading or an obstruction remains, the script withdraws the hide and checks again while nearby. Look for [InteriorObjRemove] blocked slot= and rechecked clear slot= in vise.log. Line tests sample each volume and cannot certify every path.
Blender and VISE are optional. Kamovice does not install scripts. Use Ctrl+Shift+F7 to select an NPC, Ctrl+Shift+F6 to cycle cameras, Ctrl+Shift+F10 to release, and Ctrl+Shift+F8 for pose capture. Use the matching scripts from Studio/VISE. Test the exported script, library and any matching bounds together in an isolated profile. Ctrl+Shift+I toggles script-only exports. A stock-name .zbn can affect every use of that interior. Restart after installing, switching or removing collision files. Items on top of a removed table are separate objects. Select them separately if needed. Check walkability in game.
See Licenses for component notices. The readers are GPL-3.0-only. The reader source is in apps/Kamovice. The pinned upstream reader source is linked in the Kamovice README. The Leonida artwork is supplied separately from the software licenses and is not covered by them.

https://github.com/Nazzgy/GtaMods/tree/main/apps/Kamovice
https://github.com/Nazzgy/GtaMods/tree/main/mods/Motion
https://github.com/Nazzgy/GtaMods/tree/main/mods/InteriorObjRemove
