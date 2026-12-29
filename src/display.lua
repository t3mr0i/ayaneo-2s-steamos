-- AYANEO 2S (ayaneo-2s-steamos): the panel also runs slower than 60 Hz. Same picture timings, only a slower pixel clock.
-- Below 48 Hz owners report dark or flickering panels, so this stops there. It never goes above 60 Hz.
-- After a start that went wrong this leaves everything as SteamOS has it (start-guard.sh).
local paused = io.open("/run/ayaneo-2s.paused")
if paused then
    paused:close()
    return
end
gamescope.config.known_displays.ayaneo_2s_wuxga = {
    pretty_name = "AYANEO 2S",
    dynamic_refresh_rates = { 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60 },
    dynamic_modegen = function(base_mode, refresh)
        local mode = base_mode
        mode.clock = math.floor(mode.htotal * mode.vtotal * refresh / 1000 + 0.5)
        mode.vrefresh = refresh
        return mode
    end,
    matches = function(display)
        if display.vendor == "MLI" and display.model == "WUXGA" then
            return 5000
        end
        return -1
    end
}
