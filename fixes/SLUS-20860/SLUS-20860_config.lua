-- Tim Burton's The Nightmare Before Christmas: Oogie's Revenge (SLUS-20860): DawnStation's fix (2026-11-30, Lab 00.40)
-- for the black top-right and bottom-left quarters (the user: "current game have black wweird graphics"): walls,
-- floors and sky dark or black there, the characters and the HUD drawn over them as they should be.
--
-- Before its shadow volumes the game clears the frame's alpha with one triangle strip over the GS's whole 4096x4096
-- window (built at 0x13CF30: corners at 0 and 0xFFFF, colour kept, alpha 0). The edge its two triangles share runs
-- through the very middle of the 512x224 screen (the window's centre, 2048,2048, is the screen's centre at the game's
-- offset 0x7000/0x7900). Sony's core clears the top-left and bottom-right quarters, each inside one triangle, and
-- leaves the alpha uncleared in the two quarters that edge crosses; the same on core2 (Jak X), Core 71 and core1
-- (Bully). After the shadows the game darkens the screen by the alpha (colour x (1 - alpha), drawn as eight
-- 64-pixel strips), so there the world's own alpha (0x80) made it black.
--
-- The fix moves the strip's corners to the screen plus 16 pixels (window 0x6F00-0x9100 by 0x7800-0x8800, 12.4),
-- rewritten right after the game builds them: a hook at 0x13D074 (move a0,s2, which the hook also does itself), the
-- packet's GIF tag (nloop 4, triangle strip, XYZ2) checked first. That code is the game's main program, never
-- replaced. Tested on the PS4 Pro (core1, Bully): the quarters gone, about 60 rewrites a second.
apiRequest(0.1)

local eeObj = getEEObject()

local SITE, OP = 0x0013D074, 0x0240202D -- move a0, s2: s2 is just past the strip's four XYZ2 qwords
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

eeObj.AddHook(SITE, OP, on_hook)
