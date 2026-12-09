# Risico

A Risk-alike strategy game for Android phones, built in Godot 4.2. Play against five bots on a world map
of 42 territories.

* Simple to play, Landrule-style: the board is dealt one army per territory, everyone places the rest
  of their opening armies at the same time (bots place theirs at once), then you tap your territories
  to place armies, attack and fortify
* Attacks ask first: tap a target, then Attack, Blitz or Cancel
* Take a territory and you can leave an emoji on it; it stays until the start of your next turn
* Classic World Domination rules from the Parker Brothers rulebook: reinforcements, continent
  bonuses and dice combat
* Cards: take a territory and you earn an infantry, cavalry or artillery card when your turn ends.
  Sets pay a fixed amount: three infantry 4, three cavalry 6, three artillery 8, one of each 10.
  Holding five cards at the start of your turn, you must trade
* Online play with up to six friends: New Game → Online with friends gives a five-letter code,
  friends tap Join Game and type it, each picks a nickname for that game, bots fill the empty seats.
  Your games are listed on the start screen. Each player has seven days per turn; after that anyone
  at the table can let a bot play it. The phone notifies you when it is your move. Runs on Supabase
  (see below)
* Settings: opponents, bot speed, the card values
* A classic board-game look: parchment, muted continents, brass-rimmed army tokens; real
  territory shapes filling the whole screen; pan sideways and pinch to zoom
* 2-6 seats, heuristic bots, win detection

## Download

Grab `Risico-0.10.apk` from the [Releases](../../releases/latest) page and install it on your phone.
It is a debug-signed build for 64-bit ARM phones: allow "install unknown apps" for your browser or
file manager.

## Build

Requirements: Godot 4.2.2 (in `tools\godot`, not committed), JDK 17 and the Android SDK.

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

This runs the rules tests first and stops if any fail, then writes `build\Risico.exe` (Windows) and
`build\Risico.apk` (Android).

The board shapes in `game/data/board.json` are generated from the SVG by
`game/dev/import_map.gd`:

```powershell
godot --headless --path game --script res://dev/import_map.gd -- Risk_board.svg
```

## Credits

The map is adapted from ["Risk board.svg"](https://commons.wikimedia.org/wiki/File:Risk_board.svg)
by Gr0gmint, licensed [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/). Changes: the
territory outlines were flattened to polygons, cleaned up, and given army positions.
`game/data/board.json` is shared under the same licence.

Fonts: Playfair Display and Libre Franklin, both under the SIL Open Font License
(`game/fonts/OFL-*.txt`).

Not affiliated with or endorsed by Hasbro; Risk is their trademark.

## Online play

Rooms and moves live in a Supabase project. `supabase/schema.sql` creates the two tables and the
functions the app calls; paste it into the Supabase SQL editor and run it. The tables are closed to
direct access, so the publishable key in `game/net/online.gd` can only call those functions. Each
install keeps a secret player token in `user://online.cfg` that proves which seat is its own; only
the player on move (or the host, for bot seats) can send a new state.

`godot --headless --path game --script res://dev/online_check.gd` checks the server side, and
`res://dev/friend.gd -- <CODE>` joins a room as a test friend that plays its own turns.

Turn notifications are a small Android job (`android/src/com/godot/game/TurnCheck.java`) that asks
the server about every fifteen minutes whether a game is waiting on you, using the token the game
writes to `user://notify.json`. No Firebase involved. `build.ps1` installs Godot's Gradle template
into `game/android/build` and copies the files from `android/` over it.
