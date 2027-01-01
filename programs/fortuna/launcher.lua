local ts = require("/programs/api/ts")
local os_type = "fortuna-basic"
local os_name = "basic"
if term.isColor() then
    os_type = "fortuna-gold"
    os_name = "gold"
end

local monitor = term.current()

local term_width, term_height = monitor.getSize()
local logo_window
local buffer_window = window.create(monitor, math.floor((term_width-5)/2), math.floor(term_height/2+1), 5, 1)
local log_window = window.create(monitor, 5, math.floor(term_height/2+3), term_width-8, math.min(5, math.floor(term_height/2 - 3)))

local function display_logo()
    local logo_file = io.open("/fortuna/logos/printable.bin", "rb")
    if not logo_file then
        return
    end
    local logo = {}
    local w = 0
    local h = 0
    for line in logo_file:lines("l") do
        logo[#logo+1] = line
        w = math.max(w, #line)
    end
    logo_file:close()
    h = #logo+1
    logo_window = window.create(term.native(), math.floor((term_width-w)/2), math.floor(term_height/2-h), w, h)
    logo_window.setBackgroundColor(colors.black)
    logo_window.setTextColor(colors.white)
    for i, line in ipairs(logo) do
        logo_window.setCursorPos(1, i)
        logo_window.write(line)
    end
    logo_window.setCursorPos(w-#os_name+1, h)
    logo_window.write(os_name)
end

local function drawBuffer(old, frame)
    local indecies = {1, 2, 3, 4, 5, 4, 3, 2}
    local states = {"\x8f", "\x8f", "\x8f", "\x8f", "\x8f"}
    if old > 0 then
        states[indecies[old]] = "\x83"
    end
    states[indecies[frame]] = "\x80"
    local buffer = table.concat(states, "")
    buffer_window.setCursorPos(1, 1)
    buffer_window.setBackgroundColour(colors.white)
    buffer_window.setTextColor(colors.black)
    buffer_window.write(buffer)
end

local function bufferLoop()
    local old_frame = 0
    local frame = 1
    while true do
        drawBuffer(old_frame, frame)
        old_frame = frame
        frame = (frame % 8) + 1
        sleep(0.5)
    end
end

local function setup_or_update()
    if ts.isInsalled(os_type) then
        display_logo()
        if ts.hasUpdate(os_type, nil, false) then
            print("Fortuna has a new update.\nWould you like to install it?")
            write("y/n > ")
            local userinput = io.stdin:read("l")
            while userinput ~= "y" and userinput ~= "n" do
                print("Please type y for yes or n for no.")
                write("y/n > ")
                userinput = io.stdin:read("l")
            end
            if userinput == "y" then
                ts.install(os_type, nil, "yf")
            end
        end
    else
        print("Setting up Fortuna...")
        ts.install(os_type, nil, "yf")
        display_logo()
        sleep(3)
    end
end

monitor.clear()
term.redirect(log_window)
parallel.waitForAny(bufferLoop, setup_or_update)

shell.run("/programs/fortuna/" .. os_name .. ".lua")
