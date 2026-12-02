-- @description YODO Blind Compare
-- @version 1.0
-- @about Saved track FX snapshots, learned LUFS matching, and numbered blind audition.
local r = reaper
local directory = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
local core = dofile(directory .. "core.lua")
local namespace = "YodoBlindCompare"
local project, track, prefix, selected, mapping, choice, learning
local match_on, status = true, "Choose Master or a track from the Track menu."
local helper = "YODO Blind Compare Meter"

r.gmem_attach(namespace)

local function current_target()
    return project and r.EnumProjects(-1, "") == project
        and r.ValidatePtr2(project, track, "MediaTrack*")
end

local function read(key)
    local found, value = r.GetProjExtState(project, namespace, prefix .. key)
    if found > 0 then return value end
    return nil
end

local function write(key, value)
    r.SetProjExtState(project, namespace, prefix .. key, value)
end

local function chain()
    local ok, chunk = r.GetTrackStateChunk(track, "", false)
    if not ok then return nil, "REAPER could not read this track's state." end
    return chunk
end

local function meter_index()
    local found
    for i = 0, r.TrackFX_GetCount(track) - 1 do
        local _, name = r.TrackFX_GetFXName(track, i, "")
        local _, ident = r.TrackFX_GetNamedConfigParm(track, i, "fx_ident")
        if name == "JS: " .. helper or name == helper
            or (ident and ident:gsub("\\", "/"):find("YODO/BlindCompareMeter.jsfx", 1, true)) then
            if found then return nil, "Keep just one YODO meter on this track." end
            found = i
        end
    end
    return found
end

local function ensure_meter()
    local index, err = meter_index()
    if err then return nil, err end
    if not index then
        index = r.TrackFX_AddByName(track, "JS: YODO/BlindCompareMeter.jsfx", false, 1)
        if index < 0 then
            index = r.TrackFX_AddByName(track, "JS: " .. helper, false, 1)
        end
        if index < 0 then return nil, "YODO meter missing. Run the installer and restart REAPER." end
    end
    local last = r.TrackFX_GetCount(track) - 1
    if index ~= last then
        r.TrackFX_CopyToTrack(track, index, track, last + 1, true)
        index, err = meter_index()
        if err or index ~= r.TrackFX_GetCount(track) - 1 then
            return nil, "Move the YODO Blind Compare Meter to the end of the FX chain."
        end
    end
    if r.TrackFX_GetOffline(track, index) then r.TrackFX_SetOffline(track, index, false) end
    -- Route the meter only to the main pair. REAPER carries track channels
    -- outside these output pin mappings through the meter at unity.
    local right = r.GetMediaTrackInfo_Value(track, "I_NCHAN") == 1 and 0 or 2
    for direction = 0, 1 do
        if not r.TrackFX_SetPinMappings(track, index, direction, 0, 1, 0)
            or not r.TrackFX_SetPinMappings(track, index, direction, 1, right, 0) then
            return nil, "Could not route the YODO meter to the main track channels."
        end
    end
    r.TrackFX_SetEnabled(track, index, true)
    return index
end

local function write_gain()
    if not current_target() then return end
    local index = meter_index()
    if index then
        local gain = core.gain(selected, tonumber(read("lufsA")), tonumber(read("lufsB")), match_on and selected ~= nil)
        r.TrackFX_SetParam(track, index, 0, gain)
    end
end

local function hide_fx()
    if r.TrackFX_GetCount(track) > 0 then r.TrackFX_Show(track, 0, 0) end
    local function hide(index)
        r.TrackFX_Show(track, index, 2)
        local _, count = r.TrackFX_GetNamedConfigParm(track, index, "container_count")
        for child = 0, (tonumber(count) or 0) - 1 do
            local ok, id = r.TrackFX_GetNamedConfigParm(track, index, "container_item." .. child)
            if ok and tonumber(id) then hide(tonumber(id)) end
        end
    end
    for i = 0, r.TrackFX_GetCount(track) - 1 do hide(i) end
end

local function pin(candidate, target)
    if not target or not r.ValidatePtr2(candidate, target, "MediaTrack*") then
        status = "Track unavailable. Open the Track menu to pick another."
        return
    end
    project, track = candidate, target
    prefix = track == r.GetMasterTrack(project) and "MASTER:" or (r.GetTrackGUID(track) .. ":")
    local last = read("selected")
    selected = (last == "A" or last == "B") and read(last) and last or nil
    mapping, choice = nil, nil
    match_on = read("match") ~= "off"
    status = "Save two FX chains, then learn the same passage for each."
end

local function choose_track()
    local candidate = r.EnumProjects(-1, "")
    local tracks, items = {}, {}
    local master = r.GetMasterTrack(candidate)
    if master then
        tracks[1] = master
        items[1] = (candidate == project and track == master and "!" or "") .. "Master"
    end
    for i = 0, r.CountTracks(candidate) - 1 do
        local entry = r.GetTrack(candidate, i)
        if entry then
            local _, name = r.GetTrackName(entry, "")
            -- These characters are interpreted as commands by gfx.showmenu.
            name = (name or ""):gsub("[|!#<>%c]", " ")
            tracks[#tracks + 1] = entry
            items[#items + 1] = (candidate == project and entry == track and "!" or "")
                .. (i + 1) .. "  " .. name
        end
    end
    if #tracks == 0 then
        status = "No tracks in this project."
        return
    end
    gfx.x, gfx.y = 449, 64
    local entry = tracks[gfx.showmenu(table.concat(items, "|"))]
    if entry and r.EnumProjects(-1, "") == candidate then pin(candidate, entry) end
end

local function save_slot(slot)
    if not current_target() then return end
    r.Undo_BeginBlock2(project)
    local index, err = ensure_meter()
    local saved
    if index then
        local previous_gain = r.TrackFX_GetParam(track, index, 0)
        r.TrackFX_SetParam(track, index, 0, 0)
        local chunk
        chunk, err = chain()
        if chunk then saved, err = core.extract(chunk) end
        if saved then saved, err = core.store(read, write, slot, saved) end
        if not saved then r.TrackFX_SetParam(track, index, 0, previous_gain) end
    end
    if saved then
        write("lufs" .. slot, "")
        selected = slot
        write("selected", slot)
        write_gain()
        r.MarkProjectDirty(project)
    end
    r.Undo_EndBlock2(project, "YODO Blind Compare: Save " .. slot, -1)
    status = saved and ("Saved " .. slot .. ". Learn " .. slot .. " to measure it.") or err
end

local function recall(slot)
    if not current_target() then return false end
    local saved, err = core.load(read, slot)
    if not saved then status = err or ("Save " .. slot .. " first."); return false end
    local live
    live, err = chain()
    if not live then status = err; return false end
    local restored
    restored, err = core.replace(live, saved)
    if not restored then status = err; return false end
    r.Undo_BeginBlock2(project)
    local ok = r.SetTrackStateChunk(track, restored, false)
    if ok then
        local meter
        meter, err = ensure_meter()
        if meter then
            selected = slot
            write("selected", slot)
            r.TrackFX_SetParam(track, meter, 1, 0)
            write_gain()
            if mapping then hide_fx() end
        else
            r.SetTrackStateChunk(track, live, false)
            ok = false
        end
    end
    r.Undo_EndBlock2(project, mapping and "YODO Blind Compare: Audition" or ("YODO Blind Compare: Recall " .. slot), -1)
    r.TrackList_AdjustWindows(false)
    r.UpdateArrange()
    status = ok and ("Playing " .. slot .. ".") or (err or "REAPER could not restore the FX chain.")
    return ok
end

local function begin_learn(slot)
    if not current_target() then return end
    if r.GetMediaTrackInfo_Value(track, "I_FXEN") == 0 then
        status = "Enable the track FX chain before learning."
        return
    end
    if not recall(slot) then return end
    local index = meter_index()
    if not index then return end
    local token = (math.floor(r.gmem_read(3)) % 16777214) + 1
    r.gmem_write(3, token)
    r.gmem_write(0, token)
    learning = {slot = slot, token = token, cursor = 0, bins = {}, project = project,
        track = track, fx = r.TrackFX_GetFXGUID(track, index)}
    r.TrackFX_SetParam(track, index, 1, token)
    status = "Play the passage, then click Finish Learning."
end

local function meter_location(job)
    if not r.ValidatePtr2(job.project, job.track, "MediaTrack*") then return end
    for index = 0, r.TrackFX_GetCount(job.track) - 1 do
        if r.TrackFX_GetFXGUID(job.track, index) == job.fx then return index end
    end
end

local function cancel_learn()
    if not learning then return end
    local index = meter_location(learning)
    if index then r.TrackFX_SetParam(learning.track, index, 1, 0) end
    if r.gmem_read(0) == learning.token then r.gmem_write(0, 0) end
    learning = nil
end

local function collect()
    if r.gmem_read(2) ~= learning.token then return true end
    local cursor = math.floor(r.gmem_read(1))
    if cursor - learning.cursor >= 2048 then return false end
    while learning.cursor < cursor and #learning.bins < 150 do
        local energy = r.gmem_read(16 + learning.cursor % 2048)
        if core.audible(energy) then learning.bins[#learning.bins + 1] = energy end
        learning.cursor = learning.cursor + 1
    end
    return true
end

local function finish_learn()
    local measured, err
    if collect() then measured, err = core.integrated(learning.bins)
    else err = "Meter buffer overrun. Repeat the measurement." end
    local slot = learning.slot
    cancel_learn()
    if not measured then status = err; return end
    write("lufs" .. slot, string.format("%.7f", measured))
    write_gain()
    r.MarkProjectDirty(project)
    status = string.format("Measured %s at %.1f LUFS.", slot, measured)
end

local function begin_blind()
    mapping = core.mapping(math.random)
    choice = 1
    hide_fx()
    if not recall(mapping[choice]) then mapping, choice = nil, nil end
end

local function select_blind(next_choice)
    if next_choice == choice then return end
    if recall(mapping[next_choice]) then choice = next_choice
    else mapping, choice = nil, nil end
end

local cream, ink, gold, green, muted = {0.96, 0.93, 0.86}, {0.13, 0.17, 0.15},
    {0.86, 0.68, 0.38}, {0.21, 0.26, 0.23}, {0.67, 0.69, 0.62}
local function color(c) gfx.set(c[1], c[2], c[3], 1) end
local function label(s, x, y, size, c)
    gfx.setfont(1, "Arial", size)
    color(c)
    gfx.x, gfx.y = x, y
    gfx.drawstr(s)
end

local clicked, old_down, action
local function button(text, x, y, w, h, active, enabled, callback)
    local hover = gfx.mouse_x >= x and gfx.mouse_x < x + w and gfx.mouse_y >= y and gfx.mouse_y < y + h
    color(active and gold or green)
    gfx.rect(x, y, w, h, 1)
    color(hover and enabled and gold or muted)
    gfx.rect(x, y, w, h, 0)
    gfx.setfont(1, "Arial", 15)
    local tw, th = gfx.measurestr(text)
    label(text, x + (w - tw) / 2, y + (h - th) / 2, 15, active and ink or (enabled and cream or muted))
    if clicked and hover and enabled then action = callback end
end

local function draw()
    color(ink)
    gfx.rect(0, 0, gfx.w, gfx.h, 1)
    if mapping then
        local x, y = (gfx.w - 278) / 2, (gfx.h - 42) / 2
        button("1", x, y, 72, 42, choice == 1, true, function() select_blind(1) end)
        button("2", x + 84, y, 72, 42, choice == 2, true, function() select_blind(2) end)
        button("Reveal", x + 168, y, 110, 42, false, true, function()
            status = "Revealed " .. mapping[choice] .. "."
            mapping, choice = nil, nil
        end)
        return
    end
    color(cream)
    gfx.rect(0, 0, gfx.w, 91, 1)
    label("YODO AUDIO  /  REAPER", 25, 13, 12, ink)
    label("Blind Compare", 24, 33, 32, ink)
    button("Choose Track...", 449, 31, 166, 33, false, not learning, choose_track)
    local valid = current_target()
    local name = "No track selected"
    if valid then name = track == r.GetMasterTrack(project) and "Master" or select(2, r.GetTrackName(track, "")) end
    label(name:sub(1, 55), 25, 106, 19, gold)
    local a, b = valid and tonumber(read("lufsA")), valid and tonumber(read("lufsB"))
    local ready_a = valid and read("A") ~= nil
    local ready_b = valid and read("B") ~= nil
    for i, slot in ipairs({"A", "B"}) do
        local y = 145 + (i - 1) * 55
        local saved = slot == "A" and ready_a or slot == "B" and ready_b
        local measured = slot == "A" and a or slot == "B" and b
        button(slot, 25, y, 43, 35, selected == slot, saved and not learning, function() recall(slot) end)
        button("Save " .. slot, 79, y, 90, 35, false, valid and not learning, function() save_slot(slot) end)
        button("Learn " .. slot, 180, y, 100, 35, learning and learning.slot == slot,
            saved and not learning, function() begin_learn(slot) end)
        local detail = measured and string.format("%.1f LUFS   /   %+.1f dB match",
            measured, core.gain(slot, a, b, match_on)) or (saved and "LUFS not measured" or "Empty slot")
        label(detail, 297, y + 9, 15, cream)
    end
    button(match_on and "LUFS Match ON" or "LUFS Match OFF", 25, 259, 142, 36, match_on,
        valid and not learning, function()
            match_on = not match_on
            write("match", match_on and "on" or "off")
            write_gain()
            r.MarkProjectDirty(project)
        end)
    button("Blind Compare", 181, 259, 145, 36, false, ready_a and ready_b and not learning, begin_blind)
    if learning then
        button("Finish Learning", 342, 259, 135, 36, false, true, finish_learn)
        button("Cancel", 488, 259, 88, 36, false, true, function()
            cancel_learn(); status = "Learning cancelled."
        end)
    end
    if match_on and a and b and math.abs(a - b) > 24 then
        label("The 24 dB trim limit leaves a loudness difference.", 25, 312, 14, gold)
    elseif learning then
        label(string.format("Captured %.1f s. Use the same passage for both slots.", #learning.bins * .1), 25, 312, 14, gold)
    elseif match_on and (not a or not b) then
        label("Measure both slots to apply matching.", 25, 312, 14, muted)
    end
    label(status or "", 25, 346, 14, cream)
end

gfx.init("YODO Blind Compare", 640, 387)
local initial_project = r.EnumProjects(-1, "")
if r.CountSelectedTracks2(initial_project, true) == 1 then
    pin(initial_project, r.GetSelectedTrack2(initial_project, 0, true))
end
r.atexit(function() cancel_learn(); gfx.quit() end)
local function loop()
    if gfx.getchar() < 0 then return end
    if project and not current_target() then
        cancel_learn()
        project, track, selected, mapping, choice = nil, nil, nil, nil, nil
        status = "Target unavailable. Choose a track in this project from the Track menu."
    elseif learning then
        if r.gmem_read(0) ~= learning.token or not meter_location(learning) or not collect() then
            cancel_learn()
            status = "Measurement interrupted. Restore the slot and try again."
        elseif #learning.bins >= 150 then
            finish_learn()
        end
    end
    local down = (gfx.mouse_cap & 1) ~= 0
    clicked, old_down, action = down and not old_down, down, nil
    draw()
    gfx.update()
    if action then action() end
    r.defer(loop)
end
loop()
