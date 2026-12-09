// Song Speed mod: core functions (global script "vsmod_song_speed").
//
// Plain GML compiled into data.win, so the patched game behaves the same
// wherever it runs. "// @if FLAG" lines are handled by the mod loader
// (tools/mods/apply_mods.csx); the flags are defined in mod.json.
//
// How a modded play works:
//   * The Rhythm Play song panel gets a "Song Speed" row (35%..175%, 5% steps).
//     It starts at 100% every time the panel opens: the choice is never saved.
//   * Pressing BEGIN SONG arms the choice for that song. The first LoadSong of
//     that start applies it; a retry from the pause menu or the quick-restart
//     key (room_restart) keeps it; any other way of starting a song drops it.
//   * The music and the whole chart timeline (notes, scroll-speed changes,
//     gimmick and scene events) run at the chosen speed, so everything stays in
//     sync with the music. The notes scroll at the same on-screen speed as at
//     100% (the player's Scroll Speed setting means the same thing), and the
//     timing windows stay the same in real milliseconds.
//   * Results: below 100% the score, EX score, Points and Battery are multiplied
//     by the speed; above 100% they stay as at 100% (nothing is added).
//   * At any speed other than 100% the play is not recorded anywhere: no saved
//     score, lamp or combo, no rating, achievements or titles, no story, secret
//     or gate progress, no daily-boost clear (nor its x2), nothing uploaded
//     online. Points and Battery are still earned. The song panel says so while
//     its cursor is on the Song Speed row and the row is not at 100%.

global.vsmod_song_speed_percents = [];
for (var _p = 35; _p <= 175; _p += 5)
{
    array_push(global.vsmod_song_speed_percents, _p);
}
global.vsmod_song_speed_labels = [];
for (var _i = 0; _i < array_length(global.vsmod_song_speed_percents); _i++)
{
    array_push(global.vsmod_song_speed_labels, string(global.vsmod_song_speed_percents[_i]) + "%");
}
global.vsmod_song_speed_default_index = array_get_index(global.vsmod_song_speed_percents, 100);
global.vsmod_song_speed_index = global.vsmod_song_speed_default_index;  // the panel row (not saved)
global.vsmod_song_speed_armed = undefined;  // choice waiting for its song: { percent, song_id, after_song }
global.vsmod_song_speed_active = 1;         // speed of the song loaded last (1 = normal)
global.vsmod_song_speed_offsets = undefined; // saved offsets while they are scaled (offline build)
global.vsmod_song_speed_stats_fixed = false;

function vsmod_song_speed_rate()
{
    return global.vsmod_song_speed_active;
}

function vsmod_song_speed_percent_text(_rate)
{
    return string(round(_rate * 100)) + "%";
}

// The text of the labels during the song and on the results screen.
function vsmod_song_speed_label(_rate)
{
    return "SPEED " + vsmod_song_speed_percent_text(_rate);
}

// ------------------------------------------------------------------ panel

// True when this song panel (o_songselect_newconfirm) belongs to Rhythm Play.
function vsmod_song_speed_panel_is_rhythm_play()
{
    if (room != scene_songselect_old)
    {
        return false;
    }
    if (!variable_instance_exists(id, "songselect") || !instance_exists(songselect))
    {
        return false;
    }
    if (songselect.object_index != o_songselect_main)
    {
        return false;
    }
    if (variable_instance_exists(songselect, "bossbar_max") && songselect.bossbar_max > 0)
    {
        return false;
    }
    // Songs played for a Nexus boss bar (results add boss progress).
    if (variable_global_exists("bossindex") && global.bossindex > -1)
    {
        return false;
    }
    if (variable_global_exists("multiplayerLobby") && global.multiplayerLobby)
    {
        return false;
    }
    if (betweenspace_mode)
    {
        return false;
    }
    return true;
}

// Begin Step of the song panel, first frame only.
function vsmod_song_speed_panel_setup()
{
    global.vsmod_song_speed_index = global.vsmod_song_speed_default_index;
    if (!vsmod_song_speed_panel_is_rhythm_play())
    {
        return;
    }
    var _at = array_length(options);
    for (var _i = 0; _i < array_length(options); _i++)
    {
        if (options[_i].name == "Scroll Speed")
        {
            _at = _i + 1;
            break;
        }
    }
    var _row =
    {
        name: "Song Speed",
        type: 0,
        choices: global.vsmod_song_speed_labels,
        prop: [global, "vsmod_song_speed_index"],
        description: "Changes how fast the song plays. Away from 100% nothing is recorded or uploaded; below 100% the score, Points and Battery are reduced to match."
    };
    array_insert(options, _at, _row);
    vsmod_song_speed_row = _row;  // the row itself: rows can be added above it later
    if (loaded_options)
    {
        // The panel has already read its rows' values: add ours at the same place.
        array_insert(option_values, _at, global.vsmod_song_speed_index);
        if (options_cursor >= _at)
        {
            options_cursor++;
        }
    }
    // The rows are drawn on a surface sized for their number: let the panel make a new one.
    if (options_panel_surf != undefined && surface_exists(options_panel_surf))
    {
        surface_free(options_panel_surf);
    }
    options_panel_surf = undefined;
    // BEGIN SONG arms the chosen speed for this song.
    var _confirm = on_confirm;
    on_confirm = method({ vsmod_panel: id, vsmod_confirm: _confirm }, function()
    {
        vsmod_song_speed_arm(vsmod_panel);
        vsmod_confirm();
    });
}

function vsmod_song_speed_arm(_panel)
{
    var _percent = global.vsmod_song_speed_percents[clamp(global.vsmod_song_speed_index, 0, array_length(global.vsmod_song_speed_percents) - 1)];
    if (_percent == 100)
    {
        global.vsmod_song_speed_armed = undefined;
    }
    else
    {
        global.vsmod_song_speed_armed = { percent: _percent, song_id: _panel.song.song_id, after_song: undefined };
    }
    global.vsmod_song_speed_index = global.vsmod_song_speed_default_index;
}

// The Song Speed row's place among the panel's rows now, or -1. (The panel
// adds its Difficulty row at the top after the mod has added this row.)
function vsmod_song_speed_row_index()
{
    if (!variable_instance_exists(id, "vsmod_song_speed_row"))
    {
        return -1;
    }
    for (var _i = 0; _i < array_length(options); _i++)
    {
        if (options[_i] == vsmod_song_speed_row)
        {
            return _i;
        }
    }
    return -1;
}

// Draw GUI Begin of the song panel. While the cursor is on the Song Speed row
// and the row is not at 100%, a note beside the row (where the game shows its
// Scroll Speed preview) says that nothing will be recorded. Drawn like the
// panel's own box: white, a black frame, black text. It moves and fades with
// the panel, and whatever the game draws over the panel later in the frame
// (the song transition) covers it too. (The panel's own Draw GUI cannot be
// recompiled without changing it.)
function vsmod_song_speed_draw_panel_notice()
{
    if (!loaded_options || image_alpha * options_panel_alpha <= 0)
    {
        return;
    }
    var _row = vsmod_song_speed_row_index();
    if (_row < 0 || options_cursor != _row || _row >= array_length(option_values) || option_values[_row] == global.vsmod_song_speed_default_index)
    {
        return;
    }
    draw_set_default();
    var _w = 92;  // up to the right-hand column of the song select
    var _x = round(options_panel_x) + 110;
    var _lines = vsmod_song_speed_wrap("Nothing is recorded at this speed.", _w - 6);
    var _h = 3 + (11 * array_length(_lines));
    // Level with the row's value bar, within the height of the panel.
    var _top = round(options_panel_y);
    var _bar = (_top + 1 + (22 * _row) + 16) - options_panel_cam_y;
    var _y = clamp(round(_bar - (_h / 2)), _top, (_top + options_panel_height) - _h);
    draw_set_alpha(image_alpha * options_panel_alpha);
    draw_set_color(c_black);
    draw_rectangle(_x, _y, (_x + _w) - 1, (_y + _h) - 1, false);
    draw_set_color(c_white);
    draw_rectangle(_x + 1, _y + 1, (_x + _w) - 2, (_y + _h) - 2, false);
    draw_set_color(c_black);
    draw_set_halign(fa_center);
    for (var _i = 0; _i < array_length(_lines); _i++)
    {
        draw_text(_x + (_w / 2), _y + 2 + (11 * _i), _lines[_i]);
    }
    draw_set_default();
}

// Splits a text into lines no wider than _width pixels in the current font.
function vsmod_song_speed_wrap(_text, _width)
{
    var _lines = [];
    var _line = "";
    var _rest = _text;
    while (_rest != "")
    {
        var _sp = string_pos(" ", _rest);
        var _word = (_sp > 0) ? string_copy(_rest, 1, _sp - 1) : _rest;
        _rest = (_sp > 0) ? string_delete(_rest, 1, _sp) : "";
        var _try = (_line == "") ? _word : (_line + " " + _word);
        if (_line != "" && string_width(_try) > _width)
        {
            array_push(_lines, _line);
            _line = _word;
        }
        else
        {
            _line = _try;
        }
    }
    if (_line != "")
    {
        array_push(_lines, _line);
    }
    return _lines;
}

// ------------------------------------------------------------------ gameplay

// The speed in percent of the song being started or played: the choice armed
// by BEGIN SONG when it belongs to this start, otherwise 100. With _bind (at
// LoadSong) the first start after BEGIN SONG takes the choice, so that a retry
// keeps it, and a choice that does not belong to the start is dropped.
function vsmod_song_speed_choose(_bind)
{
    var _armed = global.vsmod_song_speed_armed;
    if (!is_struct(_armed))
    {
        return 100;
    }
    var _ok = _armed.song_id == global.song_id_last
        && !global.in_soundscan && !global.course_mode && !global.in_betweenspace && !global.song_shatter
        && !(variable_global_exists("multiplayerLobby") && global.multiplayerLobby)
        && !(variable_global_exists("bossindex") && global.bossindex > -1)
        && is_struct(global.room_after_song) && global.room_after_song.clear == scene_songselect_old;
    if (_ok && (_armed.after_song == undefined || _armed.after_song == global.room_after_song))
    {
        if (_bind)
        {
            // Bind to this start_song call.
            _armed.after_song = global.room_after_song;
        }
        return _armed.percent;
    }
    if (_bind)
    {
        global.vsmod_song_speed_armed = undefined;
    }
    return 100;
}

// Top of LoadSong, before it makes the conductor: this play's speed, so that
// everything the song sets up sees it.
function vsmod_song_speed_before_load()
{
    vsmod_song_speed_restore_offsets();
    global.vsmod_song_speed_active = vsmod_song_speed_choose(true) / 100;
    global.vsmod_song_speed_stats_fixed = false;
}

// End of LoadSong, right after it makes the conductor (cc).
function vsmod_song_speed_on_song_loaded()
{
    if (global.vsmod_song_speed_active != 1 && instance_exists(cc))
    {
        with (cc)
        {
            vsmod_song_speed_apply_to_conductor(global.vsmod_song_speed_active);
        }
    }
}

// True when the play may be recorded: only at 100%. Away from 100% the game's
// code that keeps anything of a play (saved scores, lamps and combos, rating,
// achievements, titles, story, secret and gate progress, daily-boost clears,
// online uploads) is skipped. Valid from the top of LoadSong until the next
// song, results screen included.
function vsmod_song_speed_records()
{
    return global.vsmod_song_speed_active == 1;
}

// The same for the song being started, before LoadSong has run (the song
// transition, objects of the gameplay room).
function vsmod_song_speed_start_records()
{
    return vsmod_song_speed_choose(false) == 100;
}

// At the top of the game's achievement and title unlock functions: during a
// song (while the conductor exists) away from 100%, nothing is unlocked, from
// whatever part of the song asks (a failed hold, a failed gauge, the music
// volume at 0, a boss scene). The results screen has its own checks.
function vsmod_song_speed_blocks_unlocks()
{
    return instance_exists(cc) && global.vsmod_song_speed_active != 1;
}

// Runs as the conductor (cc), after its Create event.
function vsmod_song_speed_apply_to_conductor(_rate)
{
    var _old = song_speed;
    song_speed = _old * _rate;
    // cc Create placed the start "countin" seconds of song time early, at the old
    // speed; keep the count-in the same length in real time.
    cpos -= countin * (song_speed - _old);
    currentms = cpos * 1000;
    ppos = cpos;
    // Timing windows are in song milliseconds: keep them the same in real time.
    var _t = [];
    for (var _i = 0; _i < array_length(timings); _i++)
    {
        _t[_i] = timings[_i] * _rate;
    }
    timings = _t;
// @if precise_audio
    if (!global.op_use_gamemaker_audio)
    {
        precise_audio_set_time(cpos);
    }
// @endif
// @if !offsets_scaled_by_game
    // This build adds the player's offsets (real milliseconds) to song
    // milliseconds without scaling them; scale them for this song.
    vsmod_song_speed_scale_offsets(_rate);
// @endif
}

function vsmod_song_speed_scale_offsets(_rate)
{
    if (!is_array(global.vsmod_song_speed_offsets))
    {
        global.vsmod_song_speed_offsets = [global.op_timing_offset, global.op_visual_offset, global.op_gimmick_offset];
    }
    var _o = global.vsmod_song_speed_offsets;
    global.op_timing_offset = _o[0] * _rate;
    global.op_visual_offset = _o[1] * _rate;
    global.op_gimmick_offset = _o[2] * _rate;
}

function vsmod_song_speed_restore_offsets()
{
    var _o = global.vsmod_song_speed_offsets;
    if (is_array(_o))
    {
        global.op_timing_offset = _o[0];
        global.op_visual_offset = _o[1];
        global.op_gimmick_offset = _o[2];
        global.vsmod_song_speed_offsets = undefined;
    }
}

// Draw End of the conductor: a small label above the level badge.
function vsmod_song_speed_draw_hud()
{
    var _rate = global.vsmod_song_speed_active;
    if (_rate == 1 || mod_uialpha <= 0)
    {
        return;
    }
    draw_set_font(global.default_font);
    draw_set_valign(fa_top);
    draw_set_halign(fa_right);
    draw_set_alpha(mod_uialpha);
    draw_set_color((_rate < 1) ? make_color_rgb(0, 255, 255) : make_color_rgb(255, 153, 0));
    draw_text_o(317, 157, vsmod_song_speed_label(_rate));
    draw_set_alpha(1);
    draw_set_color(c_white);
    draw_set_halign(fa_left);
}

// ------------------------------------------------------------------ results

// Below 100% the score is multiplied by the speed; above 100% it is not raised.
function vsmod_song_speed_scale_score(_value)
{
    var _rate = global.vsmod_song_speed_active;
    if (_rate >= 1)
    {
        return _value;
    }
    return round(_value * _rate);
}

// Factor for Points and Battery, after every other multiplier.
function vsmod_song_speed_penalty()
{
    return min(global.vsmod_song_speed_active, 1);
}

// Called at the top of the results screen's Create event.
function vsmod_song_speed_on_results()
{
    vsmod_song_speed_restore_offsets();
    var _rate = global.vsmod_song_speed_active;
    if (_rate != 1 && !global.vsmod_song_speed_stats_fixed && variable_global_exists("std_dev") && is_struct(global.std_dev))
    {
        // The hit-offset statistics were collected in song milliseconds.
        var _s = global.std_dev;
        _s.mean.sum /= _rate;
        _s.mean.value /= _rate;
        _s.sum_of_squares /= _rate * _rate;
        _s.value /= _rate;
        global.vsmod_song_speed_stats_fixed = true;
    }
}

// Draw GUI of the results song window, right after it draws the jacket:
// a caption strip along the bottom of the jacket. (The top title row can be
// filled by long titles, and the score window has no free space.)
function vsmod_song_speed_draw_results()
{
    var _rate = global.vsmod_song_speed_active;
    if (_rate == 1)
    {
        return;
    }
    draw_set_font(global.default_font);
    // An 11-pixel strip: the capitals are 7 pixels tall, 9 with the outline.
    // (string_height gives the font's whole line height, which is taller.)
    var _top = y + 91;
    draw_sprite_stretched_ext(sp_pixel, 0, x + 2, _top, 100, 11, c_black, 0.75);
    draw_set_valign(fa_top);
    draw_set_halign(fa_center);
    draw_set_alpha(1);
    draw_set_color((_rate < 1) ? make_color_rgb(0, 255, 255) : make_color_rgb(255, 153, 0));
    draw_text_o(x + 52, _top + 2, vsmod_song_speed_label(_rate));
    draw_set_default();
}
