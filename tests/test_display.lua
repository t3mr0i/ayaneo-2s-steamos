-- Checks src/display.lua the way gamescope uses it.   luajit tests/test_display.lua
gamescope = { config = { known_displays = {} } }
local file, open, bad = (arg[0]:match("^(.*)/") or ".") .. "/../src/display.lua", io.open, 0
io.open = function() return { close = function() end } end
dofile(file)
local left_out = gamescope.config.known_displays.ayaneo_2s_wuxga == nil
io.open = function(path) if path ~= "/run/ayaneo-2s.paused" then return open(path) end end
dofile(file)
io.open = open
local d = gamescope.config.known_displays.ayaneo_2s_wuxga
local function ok(what, got, want)
    if got ~= want then bad = bad + 1 end
    print((got == want and "ok    " or "FAIL  ") .. what .. (got == want and "" or (": got " .. tostring(got) .. ", wanted " .. tostring(want))))
end
ok("does nothing after a start that went wrong", left_out, true)
ok("knows the panel of the 2S", d.matches({ vendor = "MLI", model = "WUXGA" }), 5000)
ok("leaves other panels alone", d.matches({ vendor = "XYZ", model = "WUXGA" }), -1)
ok("leaves a television alone", d.matches({ vendor = "GSM", model = "LG TV" }), -1)
ok("lowest rate", d.dynamic_refresh_rates[1], 48)
ok("highest rate", d.dynamic_refresh_rates[#d.dynamic_refresh_rates], 60)
for _, hz in ipairs(d.dynamic_refresh_rates) do
    -- the panel's own 60 Hz mode
    local base = { clock = 159980, hdisplay = 1200, hsync_start = 1264, hsync_end = 1288, htotal = 1320, vdisplay = 1920, vsync_start = 1980, vsync_end = 1988, vtotal = 2020, vrefresh = 60 }
    local m = d.dynamic_modegen(base, hz)
    ok(hz .. " Hz: right rate", math.abs(m.clock * 1000 / (m.htotal * m.vtotal) - hz) < 0.01 and m.vrefresh == hz, true)
    ok(hz .. " Hz: same picture timings, never faster than the panel's own clock", m.htotal == 1320 and m.vtotal == 2020 and m.vsync_start == 1980 and m.clock <= 160000, true)
end
print(bad == 0 and "ALL OK" or bad .. " FAILED")
os.exit(bad == 0 and 0 or 1)
