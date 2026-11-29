-- Shox (SLES-51144, Europe): SLUS-20533's fix, UNTESTED on this disc (2026-11-29). The VIF1 wait below is looked for
-- by its code, also at 0x200000-0x300000, so another disc's place should be found too. SLUS-20533's notes:
-- Shox (SLUS-20533): DawnStation's fix (2026-11-29, tested on the PS4 Pro: the game plays; a folder of your own in
-- /data/dawn/fixes/SLUS-20533 replaces it). On the Jak X core (recommended), four parts:
--
-- 1. The EA intro's IPU wait: the ipu_csc_mbc0 file in this folder has DawnStation's in-game module make an IPU CSC
--    with an MBC of 0 convert nothing and finish at once, as on a PS2. The Jak X core takes it as 2048 macroblocks
--    and waits for input that never comes, so the game waits for IPU_CTRL.BUSY for ever. Not in this script.
-- 2. Right after, a read-back from the GS (0x22D010-0x22D1C0: VIF1_STAT.FDR and BUSDIR set, VIF1's DMA towards
--    memory, then a wait for VIF1 idle with an empty FIFO at 0x22D150) waits for ever: the Jak X core still counts
--    read-back data in VIF1_STAT.FQC after the transfer (as in fixes/SLUS-21672, the same core fault). Here that
--    wait's bnez (0x22D164) becomes a nop: the FIFO is empty there, and BUSDIR going back to 0 right after drops
--    what the core still holds. The wait before the read-back (0x22D070) stays.
-- 3. Crashes (an invalid opcode, a jump to address 0) and garbage written over low memory after a few seconds:
--    Shox keeps its display list pointer in k1, and the Jak X core's injection kernel (native code for the BIOS's
--    thread switch, on by default) reloads k1 from the thread frame's LO slot. SLUS-20533_cli.conf turns it off
--    (--ee-injection-kernel=0): the BIOS's own code switches threads and leaves k1 alone. Not in this script.
-- 4. Shimmering mountains: the terrain's small tiling textures have mip levels, which the core only draws in its
--    mipmap mode: the recommended options turn Mipmaps on. Not in this script.
--
-- The 28 lines from 0x22D11C are looked for, this disc's place first, then 0x200000-0x300000, 512 words a vsync
-- for 8 passes; a place already patched (a save state made with the fix) is taken as it is.

apiRequest(0.1)

local eeObj = getEEObject()
local emuObj = getEmuObject()

local LINES = {0x3C021000, 0x3C041F00, 0x34423C00, 0x34840003, 0x8C430000, 0x00641824, 0x1060000D, 0x3C060035,
	0x3C041000, 0x3C031F00, 0x34843C00, 0x34630003, 0x00000000, 0x8C820000, 0x00431024, 0x00000000, 0x00000000,
	0x00000000, 0x1440FFFA, 0x00000000, 0x3C021000, 0x34423C00, 0xAC400000, 0x0000040F, 0x0000000F, 0x3C021200,
	0x34421040, 0xFC400000}
local KNOWN, BNEZ = 0x0022D11C, 18 * 4 -- the wait's bnez, 0x22D164 on this disc
local FROM, TO, WORDS, PASSES = 0x00200000, 0x00300000, 512, 8

local function rd(a)
	local v = eeObj.ReadMem32(a)
	if v < 0 then
		v = v + 4294967296
	end
	return v
end

-- 0: not the routine; 1: as the game has it; 2: already patched
local function form_at(at)
	if rd(at) ~= LINES[1] then
		return 0
	end
	local patched = false
	for k = 1, #LINES do
		local off = (k - 1) * 4
		local w = rd(at + off)
		if w ~= LINES[k] then
			if off == BNEZ and w == 0 then
				patched = true
			else
				return 0
			end
		end
	end
	if patched then
		return 2
	end
	return 1
end

local site, scanAt, passes = nil, FROM, 0

local function step()
	if site then
		local f = form_at(site)
		if f == 1 then
			eeObj.WriteMem32(site + BNEZ, 0) -- the code was put back (a reload): patch it again
		end
		if f ~= 0 then
			return
		end
		site = nil -- the routine moved or went: look again
	end
	if form_at(KNOWN) ~= 0 then
		site = KNOWN
	elseif passes < PASSES then
		local stop = scanAt + WORDS * 4
		for at = scanAt, stop - 4, 4 do
			if rd(at) == LINES[1] and form_at(at) ~= 0 then
				site = at
				break
			end
		end
		scanAt = stop
		if scanAt >= TO then
			scanAt, passes = FROM, passes + 1
		end
	end
	if site and form_at(site) == 1 then
		eeObj.WriteMem32(site + BNEZ, 0)
	end
end

local patcher = function()
	-- [VIF1 wait after the GS read-back (DawnStation)]
	pcall(step)
end

emuObj.AddVsyncHook(patcher)
