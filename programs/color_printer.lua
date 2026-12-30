local ddoc = require("/programs/api/ddoc")
local printer_api = require("/programs/api/color_printer")

local wireless = #({peripheral.find("modem", function (name, wrapped)
    return wrapped.isWireless()
end)})

local function event_loop(spawn)
    local event
    local terminated = false
    while not terminated do
        event = {os.pullEventRaw()}

        if event[1] == "terminate" then
            terminated = true
        elseif event[1] == "modem_message" then
            local side, channel, replyChannel, message = table.unpack(event, 2)
            local modem = peripheral.wrap(side)
            if channel == os.getComputerID() then
                printer_api.print(ddoc.as_ddoc(message), function (status, ...)
                    local args = {...}
                    if not modem or not modem.isOpen(os.getComputerID()) then
                        return
                    end
                    if status == "queued" or status == "queue" then
                        pcall(modem.transmit, replyChannel, channel, {status = "queue", position = args[1]})
                    elseif status == "failed" then
                        pcall(modem.transmit, replyChannel, channel, {status = "error", messages = args})
                    elseif status == "started" then
                        pcall(modem.transmit, replyChannel, channel, {status = "start"})
                    elseif status == "page" then
                        pcall(modem.transmit, replyChannel, channel, {status = "page", page = args[1]})
                    elseif status == "done" then
                        pcall(modem.transmit, replyChannel, channel, {status = "done"})
                    end
                end)
            end
        elseif event[1] == "peripheral" then
            local side = event[2]
            if peripheral.getType(side) == "modem" and peripheral.wrap(side).isWireless() then
                wireless = wireless + 1
                peripheral.wrap(side).open(os.getComputerID())
            end
        elseif event[1] == "peripheral_detach" then
            local side = event[2]
            if peripheral.getType(side) == "modem" and peripheral.wrap(side).isWireless() then
                wireless = wireless - 1
            end
        end
    end
end

parallel.waitForAll(event_loop)