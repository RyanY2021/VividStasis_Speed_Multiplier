// Song Speed mod: Begin Step of the song panel (o_songselect_newconfirm).
// On the panel's first frame, adds the "Song Speed" row when the panel belongs
// to Rhythm Play (see vsmod_song_speed_panel_setup).
if (!variable_instance_exists(id, "vsmod_song_speed_checked"))
{
    vsmod_song_speed_checked = true;
    vsmod_song_speed_panel_setup();
}
