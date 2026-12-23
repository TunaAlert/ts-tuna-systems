local relay = peripheral.find("redstone_relay")
local speedometer = peripheral.find("Create_Speedometer")
local stressometer = peripheral.find("Create_Stressometer")
local speaker = peripheral.find("speaker")
local velocity_sensor = peripheral.find("velocity_sensor")
local altitude_sensor = peripheral.find("altitude_sensor")
local gimbal = peripheral.find("gimbal_sensor")
local ground_sensors = {peripheral.find("optical_sensor")}

local engines = {peripheral.find("simulated:portable_engine")}
local cannons = {peripheral.find("aeronautics:mounted_potato_cannon")}
local containers = {peripheral.find("quark:variant_chest")}

local monitors = {peripheral.wrap("left"), peripheral.wrap("right"), peripheral.find("monitor", function(name, mon) return name:match("monitor") end)}
local typewriter = peripheral.find("linked_typewriter")

local dfpwm = require("cc.audio.dfpwm")
local audio_queue = {}

local rpm = math.abs(speedometer.getSpeed())
local stress_capacity = stressometer.getStressCapacity()
local sails = 20
local stall_speed = 15
local bank_limit = 45

local target_speed = 0
local speed = 0
local top_out = 1
local bot_out = 1

local grounded = true
local close_to_ground = true

local bottom_factors = {1}
local top_factors = {1}

local warning_data = {
    last_epoch = os.epoch("local"),
    last_altitude = altitude_sensor.getHeight(),
    last_fuel = 0
}

local front_display = {
    [1] = {text = "       ", fg="0000000", bg="fffffff"},
    [2] = {text = "       ", fg="0000000", bg="fffffff"},
    [3] = {text = "       ", fg="0000000", bg="fffffff"},
    [4] = {text = "       ", fg="0000000", bg="fffffff"},
    [5] = {text = "       ", fg="0000000", bg="fffffff"},
    ["warnings"] = {
        {
            id = "altitude",
            active = false,
            text = "  alt  "
        },
        {
            id = "bank_angle",
            active = false,
            text = " bank  "
        },
        {
            id = "engine_failure",
            active = false,
            text = "engine "
        },
        {
            id = "fuel_low",
            active = false,
            text = " fuel  "
        }
    }
}
local selected_display_line = 1
local last_warning = 1
local cycle_warning = true
local block_front_display_cycle = false

for i = 1, 14 do
    bottom_factors[i+1] = (15-i) / 16
    top_factors[i+1] = 16 / (15-i)
end

bottom_factors[16] = 0
top_factors[16] = 0

local function get_speed(t, b, m)
    if m == nil then
        m = 256
    end
    local s = rpm * top_factors[t] * bottom_factors[b]
    if s > m then
        return 0
    else
        return s
    end
end

local function apply_speed(max_speed)
    if max_speed == nil then
        max_speed = 256
    end
    local lowest_error = math.abs(64-speed)
    local best_values = {1, 1}
    
    local t = 1
    local b = 1
    
    while t < 16 and b < 16 do
        local v_t = get_speed(t+1, b, max_speed)
        local v_b = get_speed(t, b+1, max_speed)
        local e_t = math.abs(speed - v_t)
        local e_b = math.abs(speed - v_b)
        local e
        if e_t < e_b then
            t = t + 1
            e = e_t
        else
            b = b + 1
            e = e_b
        end
        if lowest_error > e then
            lowest_error = e
            best_values = {t, b}
        end
    end
    
    top_out = best_values[1] - 1
    bot_out = best_values[2] - 1
    
    relay.setAnalogOutput("back", top_out)
    relay.setAnalogOutput("top", bot_out)
end

local function queue_audio(file)
    local queue_new = true
    for i, audio in pairs(audio_queue) do
        if audio == file then
            queue_new = false
        end
    end
    if queue_new then
        audio_queue[#audio_queue+1] = file
        os.queueEvent("audio_queued")
    end
end

local function find_item(item, count)
    if count == nil then
        count = math.huge
    end

    local slots = {}
    local found = 0

    for i, container in pairs(containers) do
        local list = container.list()
        for slot, stack in pairs(list) do
            if stack.name == item then
                local name = peripheral.getName(container)
                if stack.count >= count then
                    return {{container = name, slot = slot, count = stack.count}}, stack.count
                else
                    slots[#slots+1] = {container = name, slot = slot, count = stack.count}
                    found = found + stack.count
                    if found >= count then
                        return slots, found
                    end
                end
            end
        end
    end
    return slots, found
end

local function move_items()
    local _, ammo = find_item("minecraft:potato")
    local _, fuel = find_item("minecraft:charcoal")

    if target_speed > 0 then
        if fuel > 0 then
            for i, engine in pairs(engines) do
                if #engine.list() == 0 then
                    local slots = find_item("minecraft:charcoal", 1)
                    if #slots > 0 then
                        engine.pullItems(slots[1].container, slots[1].slot, 1)
                    else
                        queue_audio("land-now")
                    end
                end
            end
        end
    else
        for i, engine in pairs(engines) do
            local container = 1
            while #engine.list() > 0 and container <= #containers do
                engine.pushItems(peripheral.getName(containers[container]), 1)
            end
        end
    end

    if ammo > 0 then
        for i, cannon in pairs(cannons) do
            local detail = cannon.getItemDetail(1)
            if detail == nil or detail.count < 16 then
                local slots = find_item("minecraft:potato", 16)
                if #slots > 0 then
                    cannon.pullItems(slots[1].container, slots[1].slot)
                end
            end
        end
    end

    local monitor = monitors[1]

    monitor.setCursorPos(1, 1)
    monitor.clearLine()
    monitor.setTextColor(colors.white)
    monitor.write("A:")
    if ammo > 64 then
        monitor.setTextColor(colors.lime)
        front_display[1].fg = "0055555"
    elseif ammo > 8 then
        monitor.setTextColor(colors.yellow)
        front_display[1].fg = "0044444"
    else
        monitor.setTextColor(colors.red)
        front_display[1].fg = "00eeeee"
    end
    monitor.write(("%5d"):format(ammo))

    front_display[1].text = ("A:%5d"):format(ammo)

    monitor.setCursorPos(1, 2)
    monitor.clearLine()
    monitor.setTextColor(colors.white)
    monitor.write("F:")
    if fuel > 64 then
        monitor.setTextColor(colors.lime)
        front_display[2].fg = "0055555"
    elseif fuel > 8 then
        monitor.setTextColor(colors.yellow)
        front_display[2].fg = "0044444"
    else
        monitor.setTextColor(colors.red)
        front_display[2].fg = "00eeeee"
    end
    local minutes = math.floor(fuel*80/6/60)
    monitor.write(("%4dm"):format(minutes))

    front_display[2].text = ("F:%4dm"):format(minutes)

    sleep(1)
end

local function set_warning(id, active)
    for _, warning in ipairs(front_display["warnings"]) do
        if warning.id == id then
            warning.active = active
        end
    end
end

local function warning_system()
    local pitch, roll = table.unpack(gimbal.getAngles())
    local altitude = altitude_sensor.getHeight()
    local epoch = os.epoch("local")
    local delta_t = (epoch - warning_data.last_epoch) / 1000
    local delta_alt = altitude - warning_data.last_altitude
    local vertical_speed = delta_alt / delta_t
    local velocity = velocity_sensor.getVelocity()
    local stall_threshold = stall_speed / altitude_sensor.getAirPressure()

    grounded = false
    close_to_ground = false
    for i, sensor in pairs(ground_sensors) do
        if sensor.getDistance() < 3 then
            grounded = true
        elseif sensor.hasHit() then
            close_to_ground = true
        end
    end

    local bank_warning = math.abs(roll) > bank_limit
    set_warning("bank_angle", bank_warning)

    local _, fuel_count = find_item("minecraft:charcoal")
    local fuel_warning = fuel_count < 64
    set_warning("fuel_low", fuel_warning)

    set_warning("altitude", close_to_ground and pitch > 10)

    if close_to_ground then
        if roll > 10 then
            queue_audio("bank-right")
        elseif roll < -10 then
            queue_audio("bank-left")
        end
        if pitch > 10 then
            queue_audio("pull-up")
        end
    end
    if bank_warning then
        queue_audio("bank-angle")
    end
    if velocity < stall_threshold and not grounded then
        queue_audio("stall")
    end
    if vertical_speed < -7 then
        if roll > 15 then
            queue_audio("bank-right")
        elseif roll < -15 then
            queue_audio("bank-left")
        end
        queue_audio("pull-up")
    end
    if fuel_warning and fuel_count < warning_data.last_fuel then
        queue_audio("fuel-low")
    end

    warning_data.last_epoch = epoch
    warning_data.last_altitude = altitude
    warning_data.last_fuel = fuel_count

    monitors[1].setCursorPos(1, 3)
    monitors[1].clearLine()
    monitors[1].setTextColor(colors.white)
    monitors[1].write("V:")
    if velocity > 1.2 * stall_threshold then
        monitors[1].setTextColor(colors.lime)
        front_display[3].fg = "0055555"
    elseif velocity > stall_threshold then
        monitors[1].setTextColor(colors.yellow)
        front_display[3].fg = "0044444"
    else
        monitors[1].setTextColor(colors.red)
        front_display[3].fg = "00eeeee"
    end
    monitors[1].write(("% 2.2f"):format(velocity))

    front_display[3].text = ("V:% 2.2f"):format(velocity)

    monitors[1].setCursorPos(1, 4)
    monitors[1].clearLine()
    monitors[1].setTextColor(colors.blue)
    monitors[1].blit(("%3d %3d"):format(math.abs(pitch), math.abs(roll)), "eeefbbb", "fffffff")

    front_display[4].text = ("%3d %3d"):format(math.abs(pitch), math.abs(roll))
    front_display[4].fg = "eeefbbb"

    sleep(0.1)
end

local function fron_display_cycle()
    sleep(0.1)

    local key_codes = typewriter.getPressedKeyCodes()

    local release_block = true

    for i, key in ipairs(key_codes) do
        if key == keys.r then
            release_block = false
            if not block_front_display_cycle then
                selected_display_line = (selected_display_line + #front_display - 2) % #front_display + 1 
            end
        elseif key == keys.f then
            release_block = false
            if not block_front_display_cycle then
                selected_display_line = (selected_display_line) % #front_display + 1
            end
        end
    end

    block_front_display_cycle = not release_block

    monitors[3].clear()
    monitors[3].setCursorPos(1, 1)
    monitors[3].setTextColor(colors.white)

    local line = front_display[selected_display_line]
    if os.epoch("local") % 1000 < 500 then
        local warnings = front_display["warnings"]
        if cycle_warning then
            local i = last_warning
            repeat
                i = (i % #warnings) + 1
            until i == last_warning or warnings[i].active
            last_warning = i
            cycle_warning = false
        end
        if warnings[last_warning].active then
            line = {text = warnings[last_warning].text, fg = "eeeeeee", bg = "fffffff"}
            monitors[3].setTextColor(colors.red)
        else
            cycle_warning = true
        end
    else
        cycle_warning = true
    end

    monitors[3].blit(line.text:sub(1, 7), line.fg, line.bg)
end

local function main_loop()
    sleep(0.1)

    if stressometer.getStressCapacity() < stress_capacity and not grounded then
        queue_audio("engine-failure")
        queue_audio("land-now")
        set_warning("engine_failure", true)
    else
        stress_capacity = stressometer.getStressCapacity()
        set_warning("engine_failure", false)
    end
        
    local stress = stressometer.getStress()
    
    if stress < stress_capacity then
        rpm = math.abs(speedometer.getSpeed())
    end
    
    local actual_speed = get_speed(top_out + 1, bot_out + 1)
    local drive_stress = 2 * sails * actual_speed
    local peripheral_stress = stress - drive_stress
    
    if relay.getInput("left") then
        target_speed = target_speed - 6
    end
    if relay.getInput("right") then
        target_speed = target_speed + 6
    end
    
    target_speed = math.max(math.min(target_speed, 256), 0)
    
    local max_stress = stress_capacity - peripheral_stress - 1
    local max_speed = max_stress / (2 * sails)
    
    if stress > stress_capacity then
        print("Max Speed: ", max_speed)
        print("Stress Level: ", stress)
        print("Peripheral Stress: ", peripheral_stress)
        print("Drive Stress: ", drive_stress)
        print("Drive RPM: ", actual_speed)
        print("Top Out: ", top_out)
        print("Bottom Out: ", bot_out)
        print("Speed: ", speed)
        print("Target Speed: ", target_speed)
        print()
        speaker.playNote("pling")
    end

    local min_speed = 0

    if velocity_sensor.getVelocity() > 10 then
        min_speed = math.max(math.min(max_speed, 16), 0)
    end
    
    speed = math.max(math.min(target_speed, 256, max_speed), min_speed)
    front_display[5].text = ("% 3d:% 3d"):format(speed, target_speed)
    apply_speed(max_speed)
end

local function play_audio(file)
    local decoder = dfpwm.make_decoder()
    for chunk in io.lines("/audio/"..file..".dfpwm", 16*1024) do
        local buffer = decoder(chunk)
        while not speaker.playAudio(buffer) do
            os.pullEvent("speaker_audio_empty")
        end
    end
end

local function audio_loop()
    os.pullEvent()
    if #audio_queue > 0 then
        play_audio(audio_queue[1])
        audio_queue = {table.unpack(audio_queue, 2)}
    end
end

local function state_error(err)
    speaker.stop()
    speaker.playSound("block.anvil.land")
    print("[error] "..err)
end

apply_speed()
monitors[1].clear()
monitors[2].clear()

print("Stress Capacity: ", stress_capacity)
print("RPM: ", rpm)

print()

print(#containers, "Storage Containers")
print(#cannons, "Cannons,", ({find_item("minecraft:potato")})[2], "Potatos")
print(#engines, "Engines,", ({find_item("minecraft:charcoal")})[2]*80/6/60, "Minutes of fuel")

local function safe_loop(loop)
    while true do
        local status, err = pcall(loop)
        if err == "Terminated" then
            return
        end
        if not status then
            local xstatus = pcall(state_error, err)
            if not xstatus then
                pcall(speaker.stop)
                pcall(speaker.playSound, "block.amethyst_block.break")
            end
        end
    end
end

parallel.waitForAny(
    function ()
        safe_loop(main_loop)
    end,
    function ()
        safe_loop(audio_loop)
    end,
    function ()
        safe_loop(warning_system)
    end,
    function ()
        safe_loop(move_items)
    end,
    function ()
        safe_loop(fron_display_cycle)
    end
)

speed = 0
apply_speed()
monitors[1].clear()
monitors[2].clear()