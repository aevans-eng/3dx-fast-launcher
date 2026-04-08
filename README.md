# 3DX Fast Launcher

A small Windows launcher for 3DEXPERIENCE CATIA users who are tired of going through the normal shell just to get into a CAD workbench.

This tool launches straight into the workbench you want, like Part Design or Assembly, and keeps cache reset separate from normal startup.

![3DX Fast Launcher UI](assets/launcher-ui.png)

Screenshot uses demo status text so it does not expose local usernames, paths, or session logs.

## The Problem

3DEXPERIENCE startup is often slower and more fragile than it needs to be.

Common failure mode:
- you open 3DEXPERIENCE
- you hit the login flow
- the app hangs, shows a white screen, or drops into the wrong tenant or server state
- all you wanted was Part Design

That front door is the problem this launcher tries to avoid.

## What This Solves

Instead of opening the normal 3DEXPERIENCE shell and navigating from there, this launcher:
- jumps straight into a specific workbench
- keeps recovery actions explicit
- avoids cache cleanup during normal use
- gives you a simple fallback when the official startup flow breaks

It currently supports:
- Part Design
- Assembly
- Shape Design
- FreeStyle
- Status view
- Cache reset with confirmation

## What This Does Not Do

This is not a replacement for CATIA or 3DEXPERIENCE.

It does not:
- crack or bypass licensing
- bypass authentication
- replace Dassault's backend services
- touch your project files

It is just a better launcher.

## Requirements

- Windows
- 3DEXPERIENCE native apps already installed
- a working local CATIA / 3DEXPERIENCE installation
- at least one official 3DEXPERIENCE shortcut on the machine

The script tries to discover launch parameters from your existing official shortcuts.

If shortcut discovery does not work, you can provide your own config file.

## Installation

### Option 1: Download and run

1. Download this repo.
2. Put it anywhere on your machine.
3. Make sure 3DEXPERIENCE native apps are already installed.
4. Double-click `3dx-fast-launcher.ps1` using PowerShell, or create a shortcut that runs:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\3dx-fast-launcher.ps1
```

### Option 2: Use a desktop shortcut

Create a Windows shortcut with:
- Target:

```text
C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe
```

- Arguments:

```text
-NoProfile -ExecutionPolicy Bypass -File "C:\path\to\3dx-fast-launcher.ps1"
```

## If Shortcut Discovery Fails

If the script cannot find a valid official 3DEXPERIENCE shortcut, copy the example config and fill in your own values.

1. Copy:

```text
3dx-fast-launcher.config.example.json
```

2. Rename it to:

```text
3dx-fast-launcher.config.json
```

3. Update:
- `TargetPath`
- `TemplateArgs`

The `TemplateArgs` string must include `{WORKBENCH}` where the workbench ID should be inserted.

## How To Use

### Normal startup

1. Open the launcher.
2. Leave `Clean cache before launch` unchecked.
3. Click the workbench you want.

That is the normal path.

### Recovery startup

If 3DEXPERIENCE is acting up:

1. Open the launcher.
2. Either:
   - click `Reset Cache`, or
   - check `Clean cache before launch`
3. Confirm the prompt.
4. Launch the workbench again.

Cache reset is intentionally not automatic.

## How Cache Reset Works

The reset action closes 3DEXPERIENCE and moves local cache and session files into a timestamped backup folder.

It does not delete your CAD project files.

Backups are created under:

```text
%LOCALAPPDATA%\DassaultSystemes\CATTemp
```

## Workbench IDs

Current mappings in the script:
- `part` -> `PrtCfg`
- `assembly` -> `Assembly`
- `shape` -> `CATShapeDesignWorkbench`
- `freestyle` -> `FsDWorkbench`

If your environment uses different IDs, update the script or provide a local config override.

## Running From PowerShell

Examples:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\3dx-fast-launcher.ps1
```

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\3dx-fast-launcher.ps1 -Action part
```

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\3dx-fast-launcher.ps1 -Action status
```

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\3dx-fast-launcher.ps1 -Action reset-cache
```

## Why This Exists

I built this after hitting a broken 3DEXPERIENCE login flow that kept white-screening during startup.

The CAD tools themselves were installed. The issue was the shell around them.

The fix was to stop treating the normal startup path as mandatory and launch directly into the workbench instead.

## Safety Notes

- Review the script before running it.
- Keep cache reset as a recovery step, not a default habit.
- Do not publish screenshots that expose usernames, hostnames, session IDs, local file paths, or internal log text.

## License

MIT
