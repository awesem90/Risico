# Risico

A Risk-alike strategy game for Android phones, built in Godot 4.2. Play against five bots on a world map
of 42 territories.

* Classic World Domination rules from the Parker Brothers rulebook: claim the board in turn,
  deploy, attack (you choose 1-3 dice) and fortify, with Risk cards traded in sets
* 2-6 seats, heuristic bots, continent bonuses, win detection
* Pan and pinch-zoom board over the player map

## Download

Grab `Risico-0.3.apk` from the [Releases](../../releases/latest) page and install it on your phone.
It is a debug-signed build for 64-bit ARM phones: allow "install unknown apps" for your browser or
file manager.

The repo is private, so you need to be signed in to GitHub to download it.

## Build

Requirements: Godot 4.2.2 (in `tools\godot`, not committed), JDK 17 and the Android SDK.

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

This runs the rules tests first and stops if any fail, then writes `build\Risico.exe` (Windows) and
`build\Risico.apk` (Android).
