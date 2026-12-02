local core = dofile("src/core.lua")
local fx = "<FXCHAIN\nSHOW 0\n<CONTAINER nested\n<VST dummy\nopaque-data\n>\n>\n>\n"
local input = "<FXCHAIN_REC\n<JS input\n>\n>\n"
local function track_chunk(sound)
    return '<TRACK {GUID}\nNAME "Test Track"\nVOLPAN 0.8 0\n' .. (sound or "") .. input .. ">\n"
end
assert(core.extract(track_chunk(fx)) == fx)
assert(core.extract(track_chunk()) == "")
assert(core.replace(track_chunk(fx), "") == track_chunk())
assert(core.replace(track_chunk(), fx) == track_chunk(fx))
assert(not core.replace(track_chunk(), fx .. input))
assert(not core.extract("<TRACK\n<FXCHAIN\n>\n"))
local bins = {}
for i = 1, 100 do bins[i] = i <= 50 and 1 or 0.001 end
assert(math.abs(core.integrated(bins) + .691) < 1e-10)
assert(not core.integrated({0, 0, 0}))
assert(not core.audible(0/0) and not core.audible(math.huge))
assert(core.gain("A", -13, -17, true) == -4)
assert(core.gain("B", -13, -17, true) == 0)
assert(core.gain("B", -33, -5, true) == -24)
assert(core.gain("A", -13, nil, true) == 0)
assert(core.mapping(function() return 1 end)[2] == "B")
assert(core.mapping(function() return 2 end)[2] == "A")

local values = {}
local function put(k, v) values[k] = v ~= "" and v or nil end
local function get(k) return values[k] end
local long = ("X\n\0\r\255"):rep(3500)
core.store(get, put, "A", long)
assert(core.load(get, "A") == long)
core.store(get, put, "A", fx)
assert(core.load(get, "A") == fx and not values["A1:1"])
core.store(get, put, "B", "")
assert(core.load(get, "B") == "")
values["A0:1"] = "xx"
assert(not core.load(get, "A"))

-- Exercise the action end to end using the same API shape as REAPER.
values = {}
local target = {fx = "my-plugin-v1", gain = 0, token = 0, meter = false, trim = 0.8}
local deferred, cleanup, menu_text, menu_choice
local gmem, drawn, undo_labels, fx_hidden = {}, {}, {}, 0
local project = {}
local other, master = {}, {}
local four_channel = {}
local meter_pins = {}
local selected_count, selected_track = 1, target
reaper = {
    EnumProjects = function() return project end,
    ValidatePtr2 = function(p, t) return p == project and (t == target or t == other or t == master or t == four_channel) end,
    CountSelectedTracks2 = function(_, include_master) assert(include_master); return selected_count end,
    GetSelectedTrack2 = function(_, _, include_master) assert(include_master); return selected_track end,
    GetMasterTrack = function() return master end,
    CountTracks = function() return 3 end,
    GetTrack = function(_, i) return ({target, four_channel, other})[i + 1] end,
    GetMediaTrackInfo_Value = function(t, id) return id == "I_NCHAN" and (t == four_channel and 4 or (t == other and 1 or 2)) or 1 end,
    GetTrackGUID = function(t) return t == other and "{OTHER}" or (t == four_channel and "{FOUR}" or "{GUID}") end,
    GetTrackName = function(t) return true, t == other and "Other|Track" or (t == four_channel and "Four-channel track" or "Test Track") end,
    GetProjExtState = function(_, _, key) return values[key] and 1 or 0, values[key] end,
    SetProjExtState = function(_, _, key, value) put(key, value) end,
    GetTrackStateChunk = function()
        local chain = "<FXCHAIN\n<JS " .. target.fx .. "\n>\n"
        if target.meter then chain = chain .. "<JS YODO/BlindCompareMeter.jsfx\n" .. target.gain .. " " .. target.token .. "\n>\n" end
        return true, track_chunk(chain .. ">\n"):gsub("VOLPAN 0.8", "VOLPAN " .. target.trim)
    end,
    SetTrackStateChunk = function(_, s)
        assert(s:find(input, 1, true))
        target.trim = tonumber(s:match("VOLPAN (%S+)"))
        target.fx = s:match("<JS (my%-plugin%-v%d)")
        local gain, token = s:match("<JS YODO/BlindCompareMeter%.jsfx\n([^ ]+) ([^\n]+)")
        target.meter, target.gain, target.token = gain ~= nil, tonumber(gain), tonumber(token)
        return true
    end,
    TrackFX_GetCount = function() return target.meter and 2 or 1 end,
    TrackFX_GetFXName = function(_, i) return true, i == 1 and "JS: YODO Blind Compare Meter" or "Main FX" end,
    TrackFX_GetNamedConfigParm = function() return false, "" end,
    TrackFX_AddByName = function() target.meter = true; return 1 end,
    TrackFX_GetOffline = function() return false end,
    TrackFX_SetEnabled = function() end,
    TrackFX_SetPinMappings = function(t, index, direction, pin, low, high)
        assert(index == 1 and high == 0)
        meter_pins[t] = meter_pins[t] or {}
        meter_pins[t][direction * 2 + pin + 1] = low
        return true
    end,
    TrackFX_GetParam = function(_, _, n) return n == 0 and target.gain or target.token end,
    TrackFX_SetParam = function(_, i, n, value)
        assert(i == 1)
        if n == 0 then target.gain = value else target.token = value end
    end,
    TrackFX_GetFXGUID = function(_, i) return i == 1 and "{METER}" or "{MAIN}" end,
    TrackFX_Show = function() fx_hidden = fx_hidden + 1 end,
    Undo_BeginBlock2 = function() end,
    Undo_EndBlock2 = function(_, label) undo_labels[#undo_labels + 1] = label end,
    TrackList_AdjustWindows = function() end,
    UpdateArrange = function() end,
    MarkProjectDirty = function() end,
    gmem_attach = function(name) assert(name == "YodoBlindCompare") end,
    gmem_write = function(i, v) gmem[i] = v end,
    gmem_read = function(i) return gmem[i] or 0 end,
    defer = function(callback) deferred = callback end,
    atexit = function(callback) cleanup = callback end,
}
gfx = {
    w = 640, h = 387, mouse_cap = 0, mouse_x = 0, mouse_y = 0,
    init = function() end, quit = function() end, getchar = function() return 0 end,
    set = function() end, rect = function() end, setfont = function() end, update = function() end,
    showmenu = function(s) menu_text = s; return menu_choice end,
    measurestr = function(s) return #s * 8, 15 end,
    drawstr = function(s) drawn[#drawn + 1] = s end,
}
-- REAPER's Lua rejects a zero-argument tonumber call. LuaTeX's runtime
-- accepts it, so enforce REAPER's behavior in this mock as well.
local original_tonumber = tonumber
tonumber = function(...)
    assert(select("#", ...) > 0, "tonumber called without a value")
    return original_tonumber(...)
end
dofile("src/YODO Blind Compare.lua")
assert(table.concat(drawn, ","):find("Empty slot", 1, true))
local function click(x, y)
    gfx.mouse_x, gfx.mouse_y, gfx.mouse_cap = x, y, 1
    deferred()
    gfx.mouse_cap, drawn = 0, {}
    deferred()
end

click(110, 150) -- Save A.
target.fx = "my-plugin-v2"
click(110, 215) -- Save B.
local function learn(y, energy)
    click(225, y)
    assert(target.token > 0)
    local token = target.token
    gmem[2], gmem[1] = token, 40
    for i = 16, 55 do gmem[i] = energy end
    deferred()
    click(395, 270)
    assert(target.token == 0 and gmem[0] == 0)
end
learn(150, .1)
learn(215, .025)
assert(target.fx == "my-plugin-v2" and target.gain == 0)
target.trim = .6
click(37, 150)
assert(target.fx == "my-plugin-v1" and math.abs(target.gain + 6.0206) < .001 and target.trim == .6)
click(210, 270)
assert(fx_hidden > 0 and table.concat(drawn, ",") == "1,2,Reveal")
local first = target.fx
click(285, 185)
assert(target.fx ~= first and table.concat(drawn, ",") == "1,2,Reveal")
assert(undo_labels[#undo_labels] == "YODO Blind Compare: Audition")
click(205, 185)
assert(target.fx == first)
click(375, 185)
assert(target.fx == first and table.concat(drawn, ","):find("Blind Compare", 1, true))
cleanup()
dofile("src/YODO Blind Compare.lua")
click(40, 211)
assert(target.fx == "my-plugin-v2" and target.gain == 0 and target.trim == .6)
click(40, 150)
assert(target.fx == "my-plugin-v1" and math.abs(target.gain + 6.0206) < .001)
cleanup()
selected_count = 2
dofile("src/YODO Blind Compare.lua")
menu_choice = 4
click(500, 48)
assert(menu_text == "Master|1  Test Track|2  Four-channel track|3  Other Track")
assert(table.concat(drawn, ","):find("Other|Track", 1, true))
assert(not table.concat(drawn, ","):find("Measured", 1, true))
menu_choice = 2
click(500, 48)
click(40, 211)
assert(target.fx == "my-plugin-v2")
cleanup()
selected_count, selected_track = 1, four_channel
dofile("src/YODO Blind Compare.lua")
assert(table.concat(drawn, ","):find("Four-channel track", 1, true))
click(110, 150)
assert(core.load(get, "{FOUR}:A"):find("my-plugin-v2", 1, true))
assert(table.concat(meter_pins[four_channel], ",") == "1,2,1,2")
target.fx = "my-plugin-v1"
click(40, 150)
assert(target.fx == "my-plugin-v2")
assert(table.concat(meter_pins[four_channel], ",") == "1,2,1,2")
cleanup()
selected_track = master
dofile("src/YODO Blind Compare.lua")
target.fx = "my-plugin-v2"
click(110, 150)
assert(core.load(get, "MASTER:A"):find("my-plugin-v2", 1, true))
click(40, 150)
assert(target.fx == "my-plugin-v2")
menu_choice = 2
click(500, 48)
click(40, 150)
assert(target.fx == "my-plugin-v1")
assert(core.extract("<MASTERTRACK\n<MASTERFXCHAIN\n>\n>\n") == "<MASTERFXCHAIN\n>\n")
cleanup()
print("Track FX isolation, slot storage, LUFS gating and live action workflow passed")
