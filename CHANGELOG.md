# Changelog

## 1.0.1 (2026-12-14)

Only the installers changed: Song Speed itself is still 1.0.0, so there is no
need to install again if you only use Song Speed.

- The installers no longer remove another mod without a word. If another mod
  (for example [Break Skip](https://github.com/RyanY2021/VividStasis_Break_Skip))
  is installed, they say so, explain how to keep both, and ask before
  replacing it. The uninstaller asks before it removes a mod it does not
  know.
- "Already installed" now goes by the mods that are in the game, not by the
  release number, so a mod folder you add to `mods` is installed the next
  time you run the installer.

## 1.0.0 (2026-12-09)

First release.

- **Song Speed 1.0.0**: a Song Speed row (35%–175%, in steps of 5%) in the
  Rhythm Play song panel. The song and its whole chart play at that speed
  while the notes keep their on-screen scroll speed. Only plays at 100% are
  recorded or uploaded; below 100% the score, Points and Battery are
  multiplied by the speed.
- Installers for Windows (`install-windows.bat`, `uninstall-windows.bat`) and
  for Linux and Steam Deck (`install.sh`). They keep the game's own `data.win`
  as `data.win.original`, and download UndertaleModTool's command-line tool
  0.9.2.0, checked by its SHA-256.
- Made for vivid/stasis 6.2.2.2 (Steam) and 1.0.0 (offline release).
