# Mods

Each folder here is one mod: a `mod.json` and the GML files it adds to the
game. The mod loader (`tools/mods/apply_mods.csx`) applies them to the game's
data file (`data.win`) with UndertaleModTool's command-line tool; the install
scripts do this for players and keep the game's own file as
`data.win.original`.

| Mod | What it does |
|-----|--------------|
| [`song-speed`](song-speed/README.md) | A Song Speed row (35%–175%) in the Rhythm Play song panel, for slow practice or speed trials. |

## Applying mods by hand

The install scripts are the easy way. By hand, with UndertaleModCli 0.9.2.0,
from the folder that holds `mods/` and `tools/`:

```bash
VS_MODS_DIR=mods UndertaleModCli load data.win -s tools/mods/apply_mods.csx -o data.modded.win -f < /dev/null
```

On Windows, in a command prompt:

```bat
set VS_MODS_DIR=mods
UndertaleModCli.exe load data.win -s tools\mods\apply_mods.csx -o data.modded.win -f < NUL
```

The new file is complete only when the last line the loader prints is
`[mods] OK`. `VS_MODS=song-speed` picks mods by id (without it, every mod whose
`mod.json` says `"enabled": true` is applied), and `VS_MODS_OUT=<folder>`
writes out the code of every entry a mod added or changed, decompiled again, as
the game will run it.

A modded `data.win` only fits the game version it was made from: after a game
update, apply the mods again to the new `data.win`. UndertaleModTool reads the
whole data file (about 2.8 GB): applying needs about 4 GB of free memory and
can take a minute or two.

## How a mod is written

`mod.json`:

```json
{
  "id": "my-mod",                     // must be the folder name
  "name": "My Mod",
  "version": "1.0.0",
  "enabled": true,                    // applied when VS_MODS is not given
  "description": "...",
  "flags": {                          // facts about the data file, see below
    "new_renderer": { "code": "gml_Object_obj_note_rendering_Draw_0", "contains": "* cc.song_speed" }
  },
  "patches": [
    { "script": "vsmod_my_mod", "file": "my_mod.gml" },
    { "event": "cc", "type": "DrawEnd", "file": "conductor_draw_end.gml" },
    { "code": "gml_Object_o_2023results_Create_0", "when": "new_renderer", "edits": [
      { "find": "acc_score = global.currentscore;", "replace": "acc_score = my_mod_score();" },
      { "find": "nh_results_checks();", "insert_before": "my_mod_results();" },
      { "find": "create_rating_array();", "insert_after": ["line 1", "line 2"] }
    ]}
  ]
}
```

(`mod.json` may contain `//` comments and trailing commas.)

Patches:

- **`script`**: a new global script with the GML in `file`: functions and
  top-level code that runs once at game start. Its name must start with
  `vsmod_`, and so should the names of its functions and globals, so they can
  never meet the game's own.
- **`event`**: a new event on an object that does not have that event yet
  (`Create`, `Destroy`, `CleanUp`, `BeginStep`, `Step`, `EndStep`, `Draw`,
  `DrawBegin`, `DrawEnd`, `DrawGUI`, `DrawGUIBegin`, `DrawGUIEnd`, `PreDraw`,
  `PostDraw`, `RoomStart`, `RoomEnd`, `GameStart`, `GameEnd`, `Alarm0`–`Alarm11`,
  `User0`–`User15`). If a parent object has that event, add `"inherit": true`
  to run the parent's event first.
- **`code`**: edits to one of the game's code entries, named as
  UndertaleModTool lists them (for example `gml_Object_o_2023results_Create_0`).
  Each `find` must occur exactly once in the entry's decompiled text, as
  UndertaleModTool 0.9.2.0 decompiles it, or nothing is applied. `replace`
  swaps it; `insert_before` / `insert_after` add whole lines above or below the
  line it is on, with that line's indentation. Keep the changes small: call a
  function of the mod's own script instead of pasting logic into the game's
  code.

Flags say what a data file is like, so one mod can fit several game versions:
`{"function": name}` (the data has that function), `{"code": entry}` (that code
entry exists), `{"code": entry, "contains": text}`, `{"object": name}`. A patch or
an edit with `"when": "flag"` or `"when": "!flag"` is applied only then, and the
lines `// @if flag`, `// @if !flag`, `// @else`, `// @endif` in a mod's GML
files keep or drop the lines between them.

To read the game's code, open its `data.win` in UndertaleModTool 0.9.2.0 (the
same version the loader uses: `find` texts must match its decompiler).

## Safety

The loader (`tools/mods/apply_mods.csx`):

- decompiles every entry a mod edits, compiles it again *unchanged* and
  compares the result with the game's own bytecode first. If anything differs
  (beyond array bookkeeping markers the compiler numbers differently), it stops
  and no file is written, so a decompiler mistake cannot reach a game;
- stops when an anchor is missing or not unique, a file is missing, a flag is
  unknown, two mods add the same event, or a new name is already taken;
- prints `[mods] OK` as its last line only when everything was applied. The
  install scripts keep the new data file only then.

Some of the game's code entries do not pass that first check, so they cannot
be edited: for example the song panel's Draw GUI
(`gml_Object_o_songselect_newconfirm_Draw_64`, both versions) and the offline
version's `gml_Object_obj_pressed_holds_Step_0`. Reach them another way: a new
event on the same object (Song Speed draws its note beside the panel's row in
a new `DrawGUIBegin` event), or a check at the top of a game function that the
entry calls (Song Speed stops achievements during a song inside
`unlock_achievement` instead of at each place that calls it).

## Testing a mod

Apply it to a copy of the game folder (the command above, or the install
script pointed at the copy), play the songs and screens it touches, and read
the decompiled results in `VS_MODS_OUT`.
