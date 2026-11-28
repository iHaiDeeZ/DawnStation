-- Ultimate Spider-Man Limited Edition (SLES-53672, Europe): Ultimate Spider-Man's fix (fixes/SLUS-20870), UNTESTED on this disc (2026-11-28). It
-- looks for the flag by its name and the tables around it, so the US disc's addresses below are
-- only where it looks first; on a disc where it finds nothing it stops after a few passes.
--
-- Ultimate Spider-Man (SLUS-20870): DawnStation's fix (2026-11-28; a folder of your own in
-- /data/dawn/fixes/SLUS-20870 replaces it).
--
-- The city's stencil shadows (shadow volumes drawn into a screen mask that then darkens the frame,
-- as in Spider-Man 2, the same Treyarch engine) come out wrong on Sony's core: dark shapes in the
-- wrong places. psdevwiki's list: "Broken drop/hires/stencil shadows are fixed by disabling shadow
-- rendering". The game's own developer options have DISABLE_STENCIL_SHADOWS (flag 81 of 150 on this
-- disc; names at 0x698FC0, defaults right after them, the options object 0x7EE630 through the
-- pointer at 0x699740, flag n at +4 + 4n, read by get_flag 0x31223C). Setting it took the broken
-- shadows away live on a PS4 Pro (the user: "they're gone"); Spider-Man's drop shadow is a
-- separate switch and stays.
--
-- The same script is in the other discs' folders, so no address is taken on trust: the flag's
-- name, its place in the name table, the defaults and the object are all looked for, the US
-- disc's places first, then outward from them, 512 words a vsync for a few passes, then the
-- script stops. Once found it costs three reads and a write a vsync.

apiRequest(0.1)

local eeObj = getEEObject()
local emuObj = getEmuObject()

local NAME = {0x41534944, 0x5F454C42, 0x4E455453, 0x5F4C4943, 0x44414853, 0x0053574F} -- "DISABLE_STENCIL_SHADOWS"
local HIRES = {0x41534944, 0x5F454C42, 0x45524948, 0x48535F53} -- "DISABLE_HIRES_S", the flag before it
local US_NAME, US_ENTRY, US_POINTER = 0x006FA008, 0x00699104, 0x00699740
local WORDS, PASSES = 512, 8
local NAME_RANGE, ENTRY_RANGE, POINTER_RANGE = 0x00080000, 0x00080000, 0x00001000

local function rd(a)
	local v = eeObj.ReadMem32(a)
	if v < 0 then
		v = v + 4294967296
	end
	return v
end

local function words_at(a, t)
	for k = 1, #t do
		if rd(a + (k - 1) * 4) ~= t[k] then
			return false
		end
	end
	return true
end

local function is_ptr(p)
	return p >= 0x00100000 and p < 0x02000000 and p % 4 == 0
end

-- a name in the flag table: a pointer to an upper-case letter
local function is_name(p)
	if p < 0x00100000 or p >= 0x02000000 then
		return false
	end
	local b = math.floor(rd(p - p % 4) / 256 ^ (p % 4)) % 256
	return b >= 0x41 and b <= 0x5A
end

-- addresses outward from a centre: c, c + 4, c - 4, c + 8, ... (k from 0), nil past the range
local function around(c, range, k)
	local d = 4 * math.floor((k + 1) / 2)
	if d > range then
		return nil
	end
	if k % 2 == 1 then
		return c + d
	end
	return c - d
end

local stage, k, passes = "name", 0, 0
local name, entry, first, count, pointer, object, flag, cand = nil, nil, nil, nil, nil, nil, nil, nil

local function restart()
	stage, k = "name", 0
	passes = passes + 1
	name, entry, first, count, pointer, object, flag, cand = nil, nil, nil, nil, nil, nil, nil, nil
end

-- the options object behind pointer p: a vtable, and the flags as the defaults have them (a few may differ)
local function object_at(p)
	local o = rd(p)
	if not is_ptr(o) or not is_ptr(rd(o)) then
		return nil
	end
	local defaults, same = first + count * 4, 0
	for i = 0, count - 1 do
		if rd(o + 4 + 4 * i) == rd(defaults + 4 * i) then
			same = same + 1
		end
	end
	if same >= count - 4 then
		return o
	end
	return nil
end

local function step()
	local budget = WORDS
	if stage == "name" and passes < PASSES and rd(US_NAME) == NAME[1] and words_at(US_NAME, NAME) then
		name, stage, k = US_NAME, "entry", 0 -- the US disc, as soon as the game is loaded
	end
	while budget > 0 and passes < PASSES do
		if stage == "name" then
			local a = around(US_NAME, NAME_RANGE, k)
			if not a then
				restart()
				return
			end
			k, budget = k + 1, budget - 1
			if rd(a) == NAME[1] and words_at(a, NAME) then
				name, stage, k = a, "entry", 0
			end
		elseif stage == "entry" then
			local a = around(US_ENTRY + (name - US_NAME), ENTRY_RANGE, k)
			if not a then
				restart()
				return
			end
			k, budget = k + 1, budget - 1
			if rd(a) == name and is_name(rd(a - 4)) and words_at(rd(a - 4), HIRES) then
				entry, stage = a, "table"
			end
		elseif stage == "table" then
			-- the table's ends: names on both sides of the entry, 400 at most
			first = entry
			while first > entry - 1600 and is_name(rd(first - 4)) do
				first = first - 4
			end
			local last = entry
			while last < entry + 1600 and is_name(rd(last + 4)) do
				last = last + 4
			end
			count, flag = math.floor((last - first) / 4) + 1, math.floor((entry - first) / 4) -- whole numbers (Lua 5.3's / gives floats)
			stage, k, budget = "pointer", 0, budget - 2 * (count + 2)
		elseif stage == "pointer" then
			if cand then
				local o = object_at(cand)
				budget = budget - 2 * count
				if o then
					pointer, object, stage = cand, o, "found"
					return
				end
				cand = nil
			else
				local a = around(US_POINTER + (first - 0x00698FC0), POINTER_RANGE, k)
				if not a then
					restart()
					return
				end
				k, budget = k + 1, budget - 2
				local p = rd(a)
				if is_ptr(p) and is_ptr(rd(p)) then
					cand = a
					return -- checked on the next vsync
				end
			end
		else
			return
		end
	end
end

local function set_flag()
	if stage == "found" then
		if rd(entry) == name and rd(pointer) == object and is_ptr(rd(object)) then
			eeObj.WriteMem32(object + 4 + 4 * flag, 1)
			return
		end
		restart() -- another game, or the game's memory moved: look again
	end
	step()
end

-- The core runs hooks without a pcall (--lua-use-pcall=0): an error would end the script for good, so the
-- work is done under one. The copy first tried without it never set the flag on the console; the same
-- code under a pcall (with a trace) found it and set it, after a fresh start and after a state load.
local patcher = function()
	-- [Stencil shadows off (DawnStation)]
	pcall(set_flag)
end

emuObj.AddVsyncHook(patcher)
