local M = {}

-- A track chunk is a tree of line-delimited blocks. Preserve the byte ranges
-- outside the top-level normal FX chain, including the input FX chain.
function M.locate(chunk)
    local depth, first, last, root_end, start = 0, nil, nil, nil, 1
    local chain_depth, record_chain
    while start <= #chunk do
        local nl = chunk:find("\n", start, true) or (#chunk + 1)
        local line = chunk:sub(start, nl - 1):match("^%s*(.-)%s*$")
        if line:match("^<[%w_]") then
            local tag = line:match("^<([%w_]+)")
            if depth == 0 and tag ~= "TRACK" and tag ~= "MASTERTRACK" then return nil, "Invalid REAPER track state" end
            if depth == 1 and (tag == "FXCHAIN" or tag == "MASTERFXCHAIN") then
                if first then return nil, "Multiple normal FX chains in track state" end
                first, chain_depth = start, depth + 1
            end
            if depth == 1 and tag == "FXCHAIN_REC" then record_chain = start end
            depth = depth + 1
        elseif line == ">" then
            if depth == chain_depth then last, chain_depth = math.min(nl, #chunk), nil end
            if depth == 1 then root_end = start end
            depth = depth - 1
            if depth < 0 then return nil, "Unbalanced REAPER track state" end
        end
        start = nl + 1
    end
    if depth ~= 0 or not root_end or (first and not last) then
        return nil, "Incomplete REAPER track state"
    end
    return {first = first, last = last, root_end = root_end, record_chain = record_chain}
end

function M.extract(chunk)
    local range, err = M.locate(chunk)
    if not range then return nil, err end
    return range.first and chunk:sub(range.first, range.last) or ""
end

function M.replace(chunk, chain)
    local range, err = M.locate(chunk)
    if not range then return nil, err end
    if chain ~= "" then
        local verified = M.extract("<TRACK\n" .. chain .. ">\n")
        if verified ~= chain then return nil, "Invalid saved FX chain" end
    end
    local first = range.first or range.record_chain or range.root_end
    local last = range.last or (first - 1)
    return chunk:sub(1, first - 1) .. chain .. chunk:sub(last + 1)
end

local function lufs(energy)
    return -0.691 + 10 * math.log(energy, 10)
end

local absolute = 10 ^ ((-70 + 0.691) / 10)
function M.audible(energy)
    return energy >= absolute and energy < math.huge
end

function M.integrated(bins)
    local total, count = 0, 0
    for _, energy in ipairs(bins) do
        if M.audible(energy) then
            total, count = total + energy, count + 1
        end
    end
    if count < 30 then return nil, "Play at least 3 seconds of measurable audio." end
    local threshold = math.max(absolute, total / count / 10)
    total, count = 0, 0
    for _, energy in ipairs(bins) do
        if energy >= threshold and energy < math.huge then
            total, count = total + energy, count + 1
        end
    end
    return lufs(total / count)
end

function M.gain(slot, a, b, enabled)
    if not enabled or not a or not b then return 0 end
    return math.max(-24, math.min(a, b) - (slot == "A" and a or b))
end

function M.mapping(random)
    if random(2) == 1 then return {"A", "B"} end
    return {"B", "A"}
end

-- ExtState strings are kept on one line. Chunking the encoded data also keeps
-- individual RPP lines bounded. Switch the manifest only after writing pieces.
local piece, max_pieces = 8000, 1024
local function hex(s)
    return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end
local function unhex(s)
    return (s:gsub("%x%x", function(c) return string.char(tonumber(c, 16)) end))
end
function M.store(read, write, key, chain)
    if #chain > piece * max_pieces then return nil, "This FX chain is too large to save." end
    local old = read(key)
    local previous, old_count
    if old then previous, old_count = old:match("^([01]):(%d+)$") end
    local generation = previous == "1" and "0" or "1"
    local count = 0
    for i = 1, #chain, piece do
        count = count + 1
        write(key .. generation .. ":" .. count, hex(chain:sub(i, i + piece - 1)))
    end
    write(key, generation .. ":" .. count)
    if previous and tonumber(old_count) <= max_pieces then
        for i = 1, tonumber(old_count) do write(key .. previous .. ":" .. i, "") end
    end
    return true
end

function M.load(read, key)
    local manifest = read(key)
    if not manifest then return nil end
    local generation, count = manifest:match("^([01]):(%d+)$")
    if not count or tonumber(count) > max_pieces then return nil, "Saved slot metadata is invalid" end
    local parts = {}
    for i = 1, tonumber(count) do
        local part = read(key .. generation .. ":" .. i)
        if not part or #part % 2 ~= 0 or not part:match("^%x+$") then
            return nil, "Saved slot data is incomplete"
        end
        parts[i] = unhex(part)
    end
    return table.concat(parts)
end

return M
