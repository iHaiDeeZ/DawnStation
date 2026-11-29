-- Tim Burton's The Nightmare Before Christmas: Oogie's Revenge (SLPM-65739, Japan): the black quarters' fix
-- (fixes/SLUS-20860, where the reasons are), UNTESTED on this disc (2026-11-30). On SLUS-20860 a hook rewrites the
-- corners of the game's full-window alpha-clear strip right after the game builds them. A hook's instruction has to
-- match the disc's or the core stops the game, so here the routine that builds the strip (0x13CF30 on SLUS-20860, up
-- to the hooked move a0,s2 at +0x144) is looked for by its lines first (its calls' targets left out): at that
-- address, then 512 words a vsync over 0x100000-0x3FFFFF, four passes at most. The hook is added where it is found.
-- That the core takes a hook added after the game has started isn't tested either: if it doesn't, nothing happens.
apiRequest(0.1)

local eeObj = getEEObject()
local emuObj = getEmuObject()

-- A word read as 0..0xFFFFFFFF, whether the core gives it signed or not.
local function u32(v)
	if v < 0 then
		return v + 4294967296
	end
	return v
end

local function ee(at)
	return u32(eeObj.ReadMem32(at))
end

-- How a line is matched: the whole word, or its opcode only (a jal, whose target is the build's).
local F, OP = 0, 2

local ROUTINE = {
	lines = {
		0x27BDFFC0, 0xFFBF0030, 0x7FB20020, 0x7FB10010, 0x0080902D, 0x0C04E5F4, 0x7FB00000, 0x0040802D,
		0x0240202D, 0x0C04CAEC, 0x0000282D, 0x26510010, 0x3C021000, 0x2403000E, 0x26520020, 0xFE430008,
		0x0002203C, 0x34038004, 0x2402004E, 0x00641825, 0xFE430000, 0xFE420018, 0x8E050018, 0x8E06001C,
		0x0C04E5F8, 0x8E040020, 0x9E050020, 0x0002603C, 0x3C021022, 0x240B0001, 0x34434000, 0x000C603E,
		0x34028004, 0x0003183C, 0x000B203C, 0x240A0042, 0x2409004A, 0x24080047, 0x00052E38, 0x3C070003,
		0x00AC6025, 0x24060005, 0x00432825, 0x01841025, 0x2403FFFF, 0xFE420010, 0x0220202D, 0x26520020,
		0x3402FFFF, 0xFE4A0008, 0xFE490000, 0xFE480018, 0xFE470010, 0x26520020, 0xFE4B0008, 0xFE400000,
		0xFE460018, 0xFE450010, 0x26520020, 0xAE40000C, 0xAE430008, 0xAE400004, 0xAE400000, 0xAE40001C,
		0xAE430018, 0xAE420014, 0xAE400010, 0x26520020, 0xAE40000C, 0xAE430008, 0xAE400004, 0xAE420000,
		0xAE40001C, 0xAE430018, 0xAE420014, 0xAE420010, 0x26520020, 0x02511023, 0x00021102, 0x0C04CAE4,
		0x2445FFFF, 0x0240202D,
	},
	jal = {[6] = true, [10] = true, [25] = true, [80] = true},
	known = 0x0013CF30, -- SLUS-20860
	anchor = 29,        -- lui v0, 0x1022: the strip's GIF tag (once in SLUS-20860's code)
}
local HOOK_AT, HOOK_OP = 0x144, 0x0240202D -- move a0, s2, the routine's last line above

local function routine_at(at)
	for k = 1, #ROUTINE.lines do
		local w, l = ee(at + (k - 1) * 4), ROUTINE.lines[k]
		if ROUTINE.jal[k] then
			if math.floor(w / 0x4000000) ~= math.floor(l / 0x4000000) then
				return false
			end
		elseif w ~= l then
			return false
		end
	end
	return true
end

local X0, X1, Y0, Y1 = 0x6F00, 0x9100, 0x7800, 0x8800

-- The strip's GIF tag (0x1022400000008004, register list 5), then its corners: x at +0, y at +4 of each qword.
local function rewrite()
	local v = eeObj.GetGpr(18) - 0x40
	if eeObj.ReadMem32(v - 0x10) ~= 0x00008004 or eeObj.ReadMem32(v - 0x0C) ~= 0x10224000
		or eeObj.ReadMem32(v - 0x08) ~= 5 then
		return
	end
	eeObj.WriteMem32(v + 0x00, X0); eeObj.WriteMem32(v + 0x04, Y0)
	eeObj.WriteMem32(v + 0x10, X0); eeObj.WriteMem32(v + 0x14, Y1)
	eeObj.WriteMem32(v + 0x20, X1); eeObj.WriteMem32(v + 0x24, Y0)
	eeObj.WriteMem32(v + 0x30, X1); eeObj.WriteMem32(v + 0x34, Y1)
end

-- The hooked instruction's own work (a0 = s2), whether the core runs it around the hook or not.
local function keep_a0()
	eeObj.SetGpr(4, eeObj.GetGpr(18))
end

local function on_hook()
	pcall(keep_a0)
	-- [No black quarters (DawnStation)]
	pcall(rewrite)
end

-- The search: the known place, then 512 words a vsync (each read costs the EE about 1.4 us), four passes at most;
-- it stops for good once the hook is added (or the core refuses it).
local WORDS, LO, HI = 512, 0x00100000, 0x00400000
local scan = {at = LO, left = 4, done = false}

local function hook_at(start)
	scan.done = true
	pcall(eeObj.AddHook, start + HOOK_AT, HOOK_OP, on_hook)
end

local function step()
	if scan.done or scan.left <= 0 then
		return
	end
	if routine_at(ROUTINE.known) then
		hook_at(ROUTINE.known)
		return
	end
	local stop = scan.at + WORDS * 4
	local anchor, back = ROUTINE.lines[ROUTINE.anchor], (ROUTINE.anchor - 1) * 4
	for at = scan.at, stop - 4, 4 do
		if ee(at) == anchor and at - back >= LO and routine_at(at - back) then
			hook_at(at - back)
			return
		end
	end
	scan.at = stop
	if scan.at >= HI then
		scan.at, scan.left = LO, scan.left - 1
	end
end

emuObj.AddVsyncHook(function()
	pcall(step)
end)
