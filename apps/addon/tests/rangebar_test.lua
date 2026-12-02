-- Offline test of RangeBar.lua's menu window. Run with LuaJIT from apps/addon:
-- luajit tests/rangebar_test.lua

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

local ns = {}
assert(loadfile("RoadToSixty/RangeBar.lua"))("RoadToSixty", ns)
local W = ns.RangeBar.Window

-- A From or To menu lists every entry where the menu can scroll, and only
-- the newest 30 (the highest indices) where it can't.
local a, b = W(1, 37, true);   check(a == 1 and b == 37, "a scrolling menu lists them all")
a, b = W(1, 37, false);        check(a == 8 and b == 37, "without scrolling, the newest 30")
a, b = W(5, 20, false);        check(a == 5 and b == 20, "a short list is left whole")
a, b = W(1, 1, false);         check(a == 1 and b == 1, "one entry")
-- A scrolling menu stops at the newest SCROLL_CAP, for a friend's journey
-- with thousands of entries.
a, b = W(1, 3000, true);       check(a == 2001 and b == 3000, "a scrolling menu lists the newest 1000")

if failures == 0 then
    print("RangeBar tests passed.")
else
    print(failures .. " RangeBar test(s) failed.")
    os.exit(1)
end
