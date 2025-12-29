# OpenGamepadUI USB Cartridge Plugin – Plan

## Goal
Expose detected USB cartridges inside OpenGamepadUI with a controller-friendly picker and launch actions that call `cartridge-launcher` using our existing daemon’s detection/mounting.

## Milestones
1) **IPC bridge**  
   - Choose channel: DBus signal, Unix domain socket, or local HTTP.  
   - Define payload: list of cartridges `{name, path, mount, default, platform, artwork?}` plus insert/remove events.  
   - Provide a tiny client in Godot (GDScript) or via a small GDExtension if we use DBus bindings.

2) **Plugin scaffold**  
   - Create `plugin.json` (id/name/version/min-api-version/entrypoint).  
   - Implement `plugin.gd` extending `Plugin`, owning cartridge state and subscribing to IPC events.  
   - Add settings menu for: auto-launch when single/default, show overlay vs. list, toggle notifications.

3) **UI/UX**  
   - Build a “Cartridges” panel/overlay with controller navigation; show name/platform/artwork.  
   - Default behavior: if only one cartridge or one marked `default: true`, auto-launch; otherwise present the list.  
   - Provide a retry/error state if IPC fails.

4) **Launcher wiring**  
   - For each entry, run `cartridge-launcher <cartridge.yaml> --mount-point <mount>`; inherit session env (Steam/Gamescope).  
   - Optional: tag entries with platform icons and quick actions (launch, view details).

5) **Packaging & install**  
   - Package as zip with `plugin.json` + compiled assets; test drop-in to `user://plugins`.  
   - Document install/update/removal; optionally add to the plugin store manifest.

6) **Testing**  
   - Simulate insert/remove via mock IPC payloads; verify UI updates and launch commands.  
   - Exercise default vs. list flows; ensure cleanup on removal.
