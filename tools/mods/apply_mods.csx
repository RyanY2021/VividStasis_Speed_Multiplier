// Applies the mods in a mods folder to a GameMaker data file (data.win).
//
// Run with UndertaleModTool's command-line tool, version 0.9.2.0 (the install
// scripts do this):
//   UndertaleModCli load <data.win> -s apply_mods.csx -o <out.win> -f < /dev/null
// (stdin from /dev/null: otherwise UndertaleModCli waits for keyboard input).
//
// Environment:
//   VS_MODS_DIR   the mods folder (one sub-folder per mod, each with a mod.json)
//   VS_MODS       optional: comma-separated mod ids to apply. Without it, every
//                 mod whose mod.json says "enabled": true is applied.
//   VS_MODS_OUT   optional: a folder for the code of every entry the mods added
//                 or changed, decompiled again, as the game will run it.
//
// What a mod can do (see mods/README.md for the mod.json format):
//   * add a global script (new GML functions),
//   * add an event to an object that does not have that event yet,
//   * edit an existing code entry: each anchor text must occur exactly once.
//
// Safety: every existing code entry a mod edits is first decompiled and compiled
// again unchanged, and the result is compared with the game's own bytecode. The
// only differences accepted are the array "owner" markers (push.i N; setowner.e)
// that this compiler numbers differently and places before every array literal.
// Anything else stops the whole run, so a decompiler/compiler mistake can never
// reach a built game.
//
// The last line printed is "[mods] OK" only when everything was applied.

#r "System.Text.Json"

using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Collections.Generic;
using UndertaleModLib;
using UndertaleModLib.Models;
using UndertaleModLib.Decompiler;
using UndertaleModLib.Compiler;

EnsureDataLoaded();

void Log(string s) => Console.WriteLine("[mods] " + s);
void Fail(string s) => throw new Exception("[mods] FAILED: " + s);

string modsDir = Environment.GetEnvironmentVariable("VS_MODS_DIR");
if (string.IsNullOrEmpty(modsDir) || !Directory.Exists(modsDir))
    Fail($"VS_MODS_DIR is not a folder: '{modsDir}'");
string wanted = Environment.GetEnvironmentVariable("VS_MODS") ?? "";
var wantedIds = wanted.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToList();

GlobalDecompileContext decompileContext = new(Data);
var decompileSettings = new Underanalyzer.Decompiler.DecompileSettings();

// ---------------------------------------------------------------- helpers

string ReadText(string path)
{
    // Normalise line endings: the decompiler gives "\n".
    return File.ReadAllText(path).Replace("\r\n", "\n");
}

int CountOccurrences(string text, string find)
{
    int count = 0, at = 0;
    while ((at = text.IndexOf(find, at, StringComparison.Ordinal)) >= 0) { count++; at += Math.Max(1, find.Length); }
    return count;
}

// Decompiled text of existing code entries, decompiled once from the game's own bytecode.
var originalText = new Dictionary<string, string>();
string Decompiled(UndertaleCode code)
{
    string name = code.Name.Content;
    if (!originalText.TryGetValue(name, out var text))
    {
        text = GetDecompiledText(code, decompileContext, decompileSettings).Replace("\r\n", "\n");
        originalText[name] = text;
    }
    return text;
}

// Flags: named conditions a mod defines about the data file, used by "when" and by
// "// @if FLAG" lines in its GML files.
bool EvalFlag(JsonElement cond)
{
    if (cond.TryGetProperty("function", out var fn))
        return Data.Functions.ByName(fn.GetString()) != null;
    if (cond.TryGetProperty("code", out var cn))
    {
        var code = Data.Code.ByName(cn.GetString());
        if (code == null) return false;
        if (!cond.TryGetProperty("contains", out var needle)) return true;
        return Decompiled(code).Contains(needle.GetString(), StringComparison.Ordinal);
    }
    if (cond.TryGetProperty("object", out var on))
        return Data.GameObjects.ByName(on.GetString()) != null;
    Fail("a flag needs \"function\", \"code\" or \"object\"");
    return false;
}

bool Test(string expr, Dictionary<string, bool> flags, string where)
{
    expr = expr.Trim();
    bool negate = expr.StartsWith("!");
    string name = negate ? expr.Substring(1).Trim() : expr;
    if (!flags.TryGetValue(name, out bool value)) Fail($"{where}: unknown flag '{name}'");
    return negate ? !value : value;
}

// "// @if FLAG", "// @if !FLAG", "// @else", "// @endif" (may nest).
string Preprocess(string text, Dictionary<string, bool> flags, string where)
{
    var output = new StringBuilder();
    var stack = new Stack<(bool active, bool taken)>();
    bool Active() => stack.All(s => s.active);
    int lineNo = 0;
    foreach (var line in text.Split('\n'))
    {
        lineNo++;
        string t = line.Trim();
        if (t.StartsWith("// @if "))
        {
            bool v = Test(t.Substring(7), flags, $"{where}:{lineNo}");
            stack.Push((v, v));
            output.Append('\n');
            continue;
        }
        if (t == "// @else")
        {
            if (stack.Count == 0) Fail($"{where}:{lineNo}: @else without @if");
            var top = stack.Pop();
            stack.Push((!top.taken, true));
            output.Append('\n');
            continue;
        }
        if (t == "// @endif")
        {
            if (stack.Count == 0) Fail($"{where}:{lineNo}: @endif without @if");
            stack.Pop();
            output.Append('\n');
            continue;
        }
        // Keep line numbers stable for compiler messages: skipped lines become empty.
        output.Append(Active() ? line : "").Append('\n');
    }
    if (stack.Count != 0) Fail($"{where}: missing // @endif");
    return output.ToString();
}

(EventType type, uint subtype) ParseEvent(string name)
{
    switch (name)
    {
        case "Create": return (EventType.Create, 0);
        case "Destroy": return (EventType.Destroy, 0);
        case "CleanUp": return (EventType.CleanUp, 0);
        case "BeginStep": return (EventType.Step, (uint)EventSubtypeStep.BeginStep);
        case "Step": return (EventType.Step, (uint)EventSubtypeStep.Step);
        case "EndStep": return (EventType.Step, (uint)EventSubtypeStep.EndStep);
        case "DrawBegin": return (EventType.Draw, (uint)EventSubtypeDraw.DrawBegin);
        case "Draw": return (EventType.Draw, (uint)EventSubtypeDraw.Draw);
        case "DrawEnd": return (EventType.Draw, (uint)EventSubtypeDraw.DrawEnd);
        case "DrawGUIBegin": return (EventType.Draw, (uint)EventSubtypeDraw.DrawGUIBegin);
        case "DrawGUI": return (EventType.Draw, (uint)EventSubtypeDraw.DrawGUI);
        case "DrawGUIEnd": return (EventType.Draw, (uint)EventSubtypeDraw.DrawGUIEnd);
        case "PreDraw": return (EventType.Draw, (uint)EventSubtypeDraw.PreDraw);
        case "PostDraw": return (EventType.Draw, (uint)EventSubtypeDraw.PostDraw);
        case "GameStart": return (EventType.Other, (uint)EventSubtypeOther.GameStart);
        case "GameEnd": return (EventType.Other, (uint)EventSubtypeOther.GameEnd);
        case "RoomStart": return (EventType.Other, (uint)EventSubtypeOther.RoomStart);
        case "RoomEnd": return (EventType.Other, (uint)EventSubtypeOther.RoomEnd);
    }
    if (name.StartsWith("User") && uint.TryParse(name.Substring(4), out uint u) && u <= 15)
        return (EventType.Other, (uint)EventSubtypeOther.User0 + u);
    if (name.StartsWith("Alarm") && uint.TryParse(name.Substring(5), out uint a) && a <= 11)
        return (EventType.Alarm, a);
    Fail($"unknown event name '{name}'");
    return (EventType.Create, 0);
}

// Disassembly without the array owner markers, plus the positions of the markers.
(List<string> ops, HashSet<int> owners, int markerCount) Normalise(string asm)
{
    var lines = asm.Replace("\r\n", "\n").Split('\n');
    var ops = new List<string>();
    var owners = new HashSet<int>();
    int markers = 0;
    for (int i = 0; i < lines.Length; i++)
    {
        string l = lines[i].Trim();
        if (l.StartsWith("push.i ") && i + 1 < lines.Length && lines[i + 1].Trim() == "setowner.e")
        {
            owners.Add(ops.Count);
            markers++;
            i++;
            continue;
        }
        if (l.Length == 0) continue;
        ops.Add(l);
    }
    return (ops, owners, markers);
}

// ---------------------------------------------------------------- load the mods

var modDirs = Directory.GetDirectories(modsDir).OrderBy(d => d, StringComparer.Ordinal).ToList();
var mods = new List<(string id, string dir, JsonElement json)>();
foreach (var dir in modDirs)
{
    string jsonPath = Path.Combine(dir, "mod.json");
    if (!File.Exists(jsonPath)) continue;
    JsonDocument doc;
    try { doc = JsonDocument.Parse(File.ReadAllText(jsonPath), new JsonDocumentOptions { CommentHandling = JsonCommentHandling.Skip, AllowTrailingCommas = true }); }
    catch (Exception ex) { Fail($"{jsonPath}: {ex.Message}"); return; }
    var root = doc.RootElement;
    string id = root.GetProperty("id").GetString();
    if (id != Path.GetFileName(dir)) Fail($"{jsonPath}: id '{id}' must match its folder name");
    bool enabled = !root.TryGetProperty("enabled", out var en) || en.GetBoolean();
    bool take = wantedIds.Count > 0 ? wantedIds.Contains(id) : enabled;
    if (take) mods.Add((id, dir, root));
}
foreach (var w in wantedIds)
    if (!mods.Any(m => m.id == w)) Fail($"mod '{w}' was asked for but there is no mods/{w}/mod.json");
if (mods.Count == 0) Fail("no mods to apply");

// What will be imported. Code entries are keyed by name; new ones are created at import.
var newScripts = new List<(string mod, string codeName, string text)>();
var newEvents = new List<(string mod, UndertaleGameObject obj, EventType type, uint subtype, string text, string label)>();
var editedText = new Dictionary<string, string>();       // code name -> text after edits
var editedBy = new Dictionary<string, List<string>>();     // code name -> mods that edit it

foreach (var (id, dir, root) in mods)
{
    string version = root.TryGetProperty("version", out var v) ? v.GetString() : "?";
    var flags = new Dictionary<string, bool>();
    if (root.TryGetProperty("flags", out var flagDefs))
        foreach (var f in flagDefs.EnumerateObject())
            flags[f.Name] = EvalFlag(f.Value);
    Log($"{id} {version}: flags {(flags.Count == 0 ? "none" : string.Join(", ", flags.Select(f => f.Key + "=" + (f.Value ? "yes" : "no"))))}");

    int patchNo = 0;
    foreach (var p in root.GetProperty("patches").EnumerateArray())
    {
        patchNo++;
        string where = $"{id} patch {patchNo}";
        if (p.TryGetProperty("when", out var when) && !Test(when.GetString(), flags, where))
        {
            Log($"{where}: skipped (when {when.GetString()})");
            continue;
        }
        string Source()
        {
            string file = p.GetProperty("file").GetString();
            string path = Path.Combine(dir, file);
            if (!File.Exists(path)) Fail($"{where}: missing file {file}");
            return Preprocess(ReadText(path), flags, $"{id}/{file}");
        }

        if (p.TryGetProperty("script", out var scriptName))
        {
            string name = scriptName.GetString();
            if (!name.StartsWith("vsmod_")) Fail($"{where}: new script names must start with vsmod_ ('{name}')");
            if (Data.Scripts.ByName(name) != null || Data.Code.ByName("gml_GlobalScript_" + name) != null)
                Fail($"{where}: the game already has a script named {name}");
            newScripts.Add((id, "gml_GlobalScript_" + name, Source()));
            Log($"{where}: new script {name}");
        }
        else if (p.TryGetProperty("event", out var objName))
        {
            var obj = Data.GameObjects.ByName(objName.GetString());
            if (obj == null) Fail($"{where}: no object named {objName.GetString()}");
            string evName = p.GetProperty("type").GetString();
            var (type, subtype) = ParseEvent(evName);
            if (obj.Events[(int)type].Any(e => e.EventSubtype == subtype))
                Fail($"{where}: {obj.Name.Content} already has a {evName} event; edit its code entry instead");
            if (newEvents.Any(e => e.obj == obj && e.type == type && e.subtype == subtype))
                Fail($"{where}: two mods add {obj.Name.Content} {evName}");
            string text = Source();
            // An event on a child object replaces the same event inherited from a parent.
            for (var parent = obj.ParentId; parent != null; parent = parent.ParentId)
            {
                if (!parent.Events[(int)type].Any(e => e.EventSubtype == subtype)) continue;
                bool inherit = p.TryGetProperty("inherit", out var inh) && inh.GetBoolean();
                if (!inherit)
                    Fail($"{where}: {parent.Name.Content}, a parent of {obj.Name.Content}, has a {evName} event; add \"inherit\": true to run it first");
                text = "event_inherited();\n" + text;
                break;
            }
            newEvents.Add((id, obj, type, subtype, text, $"{obj.Name.Content} {evName}"));
            Log($"{where}: new event {obj.Name.Content} {evName} (parent {(obj.ParentId?.Name?.Content ?? "none")})");
        }
        else if (p.TryGetProperty("code", out var codeNameEl))
        {
            string codeName = codeNameEl.GetString();
            var code = Data.Code.ByName(codeName);
            if (code == null) Fail($"{where}: no code entry named {codeName}");
            if (code.ParentEntry != null) Fail($"{where}: {codeName} is a child entry; edit its parent");
            string text = editedText.TryGetValue(codeName, out var t) ? t : Decompiled(code);
            int editNo = 0;
            foreach (var e in p.GetProperty("edits").EnumerateArray())
            {
                editNo++;
                string ew = $"{where} edit {editNo} ({codeName})";
                if (e.TryGetProperty("when", out var ewhen) && !Test(ewhen.GetString(), flags, ew))
                {
                    Log($"{ew}: skipped (when {ewhen.GetString()})");
                    continue;
                }
                string find = e.GetProperty("find").GetString();
                int n = CountOccurrences(text, find);
                if (n != 1) Fail($"{ew}: the anchor occurs {n} times, it must occur exactly once: {find}");
                int at = text.IndexOf(find, StringComparison.Ordinal);
                if (e.TryGetProperty("replace", out var rep))
                {
                    text = text.Substring(0, at) + rep.GetString() + text.Substring(at + find.Length);
                }
                else if (e.TryGetProperty("insert_before", out var ib) || e.TryGetProperty("insert_after", out ib))
                {
                    bool before = e.TryGetProperty("insert_before", out _);
                    // Insert whole lines, indented like the line the anchor is on.
                    int lineStart = text.LastIndexOf('\n', Math.Max(0, at - 1)) + 1;
                    if (at == 0) lineStart = 0;
                    int lineEnd = text.IndexOf('\n', at + find.Length);
                    if (lineEnd < 0) lineEnd = text.Length;
                    string line = text.Substring(lineStart, lineEnd - lineStart);
                    string indent = line.Substring(0, line.Length - line.TrimStart().Length);
                    var add = (ib.ValueKind == JsonValueKind.Array ? ib.EnumerateArray().Select(x => x.GetString()) : new[] { ib.GetString() })
                        .Select(l => indent + l);
                    string block = string.Join("\n", add);
                    text = before
                        ? text.Substring(0, lineStart) + block + "\n" + text.Substring(lineStart)
                        : text.Substring(0, lineEnd) + "\n" + block + text.Substring(lineEnd);
                }
                else Fail($"{ew}: an edit needs \"replace\", \"insert_before\" or \"insert_after\"");
            }
            editedText[codeName] = text;
            if (!editedBy.TryGetValue(codeName, out var list)) editedBy[codeName] = list = new List<string>();
            if (!list.Contains(id)) list.Add(id);
            Log($"{where}: edit {codeName} ({editNo} change(s))");
        }
        else Fail($"{where}: a patch needs \"script\", \"event\" or \"code\"");
    }
}

// ---------------------------------------------------------------- pass 1: round-trip check

if (editedText.Count > 0)
{
    var before = new Dictionary<string, string>();
    var check = new CodeImportGroup(Data, decompileContext, decompileSettings) { MainThreadAction = MainThreadAction };
    foreach (var name in editedText.Keys)
    {
        var code = Data.Code.ByName(name);
        before[name] = GetDisassemblyText(code);
        check.QueueReplace(code, Decompiled(code));
    }
    try { check.Import(true); }
    catch (Exception ex) { Fail("round-trip compile failed: " + ex.Message); }
    foreach (var name in editedText.Keys)
    {
        var a = Normalise(before[name]);
        var b = Normalise(GetDisassemblyText(Data.Code.ByName(name)));
        if (!a.ops.SequenceEqual(b.ops))
        {
            int i = 0;
            while (i < Math.Min(a.ops.Count, b.ops.Count) && a.ops[i] == b.ops[i]) i++;
            string x = i < a.ops.Count ? a.ops[i] : "<end>", y = i < b.ops.Count ? b.ops[i] : "<end>";
            Fail($"round-trip of {name} changes the bytecode at instruction {i}: '{x}' became '{y}'");
        }
        if (!a.owners.IsSubsetOf(b.owners))
            Fail($"round-trip of {name} loses an array owner marker");
        Log($"round-trip {name}: same bytecode ({a.ops.Count} instructions; owner markers {a.markerCount} -> {b.markerCount})");
    }
}

// ---------------------------------------------------------------- pass 2: import

var group = new CodeImportGroup(Data, decompileContext, decompileSettings)
{
    MainThreadAction = MainThreadAction,
    AutoCreateAssets = true
};
foreach (var s in newScripts) group.QueueReplace(s.codeName, s.text);
foreach (var e in newEvents) group.QueueReplace(e.obj.EventHandlerFor(e.type, e.subtype, Data), e.text);
foreach (var kv in editedText) group.QueueReplace(Data.Code.ByName(kv.Key), kv.Value);
try { group.Import(true); }
catch (Exception ex) { Fail("compile failed: " + ex.Message); }

foreach (var s in newScripts)
{
    var code = Data.Code.ByName(s.codeName);
    string scriptName = s.codeName.Substring("gml_GlobalScript_".Length);
    if (code == null) Fail($"code entry {s.codeName} was not created");
    // Laid out like the game's own global scripts: a script asset named after the
    // script, its code in the game-start list (GLOB), and one script asset per function.
    if (Data.Scripts.ByName(scriptName) == null)
        Data.Scripts.Add(new UndertaleScript() { Name = Data.Strings.MakeString(scriptName), Code = code });
    if (Data.GlobalInitScripts != null && !Data.GlobalInitScripts.Any(g => g.Code == code))
        Data.GlobalInitScripts.Add(new UndertaleGlobalInit() { Code = code });
    foreach (var child in code.ChildEntries)
        if (!Data.Scripts.Any(x => x.Code == child))
            Fail($"function code {child.Name.Content} of {s.codeName} has no script asset");
    Log($"script {scriptName}: {code.ChildEntries.Count} function(s), runs at game start");
}

// The code as the game will now run it, decompiled again, for reading and comparing.
string outDir = Environment.GetEnvironmentVariable("VS_MODS_OUT");
if (!string.IsNullOrEmpty(outDir))
{
    Directory.CreateDirectory(outDir);
    foreach (var f in Directory.GetFiles(outDir, "*.gml")) File.Delete(f);
    var touched = newScripts.Select(x => x.codeName)
        .Concat(newEvents.Select(x => x.obj.EventHandlerFor(x.type, x.subtype, Data).Name.Content))
        .Concat(editedText.Keys);
    foreach (var name in touched)
    {
        var code = Data.Code.ByName(name);
        File.WriteAllText(Path.Combine(outDir, name + ".gml"), GetDecompiledText(code, new GlobalDecompileContext(Data), decompileSettings));
    }
    Log($"decompiled results written to {outDir}");
}

foreach (var (id, dir, root) in mods)
    Log($"applied {id} {(root.TryGetProperty("version", out var v2) ? v2.GetString() : "?")}");
Log($"{newScripts.Count} new script(s), {newEvents.Count} new event(s), {editedText.Count} edited code entr{(editedText.Count == 1 ? "y" : "ies")}");
Log("OK");
