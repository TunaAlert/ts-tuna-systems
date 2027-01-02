local ddoctools = require("/programs/api/ddoctools")

--- true when a document is being printed.
local busy = false
--- The documents to be printed once the current one is done.
local queue = {}

--- Slots the items must not be moved from
local locked_slots = {}

-- The time to wait for hopper ticks
local sleep_time = 0.4
local relay_dropper_face = "front"
local relay_crafter_face = "bottom"

local hopper
local dropper
local relay
local printer
local crafter
local inventory
local inventory_name

local ink = {
    [colors.black] = "minecraft:black_dye",
    [colors.gray]  = "minecraft:gray_dye",
    [colors.lightGray] = "minecraft:light_gray_dye",
    [colors.white] = "minecraft:white_dye",
    [colors.pink] = "minecraft:pink_dye",
    [colors.magenta] = "minecraft:magenta_dye",
    [colors.red] = "minecraft:red_dye",
    [colors.orange] = "minecraft:orange_dye",
    [colors.yellow] = "minecraft:yellow_dye",
    [colors.lime] = "minecraft:lime_dye",
    [colors.green] = "minecraft:green_dye",
    [colors.cyan] = "minecraft:cyan_dye",
    [colors.lightBlue] = "minecraft:light_blue_dye",
    [colors.blue] = "minecraft:blue_dye",
    [colors.purple] = "minecraft:purple_dye",
    [colors.brown] = "minecraft:brown_dye"
}

local display_names = {
    ["minecraft:black_dye"] = "black dye",
    ["minecraft:gray_dye"] =  "gray dye",
    ["minecraft:light_gray_dye"] =  "light gray dye",
    ["minecraft:white_dye"] = "white dye",
    ["minecraft:pink_dye"] = "pink dye",
    ["minecraft:magenta_dye"] = "magenta dye",
    ["minecraft:red_dye"] = "red dye",
    ["minecraft:orange_dye"] = "orange dye",
    ["minecraft:yellow_dye"] = "yellow dye",
    ["minecraft:lime_dye"] = "lime dye",
    ["minecraft:green_dye"] = "green dye",
    ["minecraft:cyan_dye"] = "cyan dye",
    ["minecraft:light_blue_dye"] = "light blue dye",
    ["minecraft:blue_dye"] = "blue dye",
    ["minecraft:purple_dye"] = "purple dye",
    ["minecraft:brown_dye"] = "brown dye",
    ["minecraft:paper"] = "paper",
    ["minecraft:string"] = "string"
}

local max_pages = 16

--- Called on status updates.
--- - "queued", *position*    -- The document was added to the queue at the given position.
--- - "queue", *position*     -- The document changed position in the queue.
--- - "started"               -- The document started printing.
--- - "done"                  -- The document is done printing.
--- - "page", *page*          -- The document started printing a page.
--- - "failed", *reasons*...  -- The document couldn't be printed for the given reasons.
---@alias PrinterCallback fun(status: "queued"|"queue"|"started"|"page"|"done"|"failed", ...)

--- Does nothing
---@type PrinterCallback
local function basic_callback(status, ...) end

--- Counts how often the item with the corresponding name appears in the inventory
---@param item_name string -- The name of the item to be counted
---@return integer count
local function count_item(item_name)
    local list = inventory.list()
    local count = 0
    for _, stack in pairs(list) do
        if stack and stack.name == item_name then
            count = count + stack.count
        end
    end
    return count
end

--- Returns the first index of the corresponding item in the inventory
---@param item_name string -- The name of the item to find
---@return integer slot
local function find_item(item_name)
    local list = inventory.list()
    for slot, stack in pairs(list) do
        if slot and not locked_slots[slot] and stack.name == item_name then
            return slot
        end
    end
    return 0
end

local function is_dye(item)
    return display_names[item] ~= nil
end

local function get_most_common_dye()
    local list = inventory.list()
    local dye_count = {}
    for _, stack in pairs(list) do
        if is_dye(stack.name) then
            if dye_count[stack.name] then
                dye_count[stack.name] = dye_count[stack.name] + stack.count
            else
                dye_count[stack.name] = stack.count
            end
        end
    end
    local common_name = "minecraft:black_dye"
    local common_count = 0
    for dye, count in pairs(dye_count) do
        if count > common_count then
            common_count = count
            common_name = dye
        end
    end
    return common_name
end

--- Returns the last free slot.
---@return integer -- the last free slot,, or 0 if none are free.
local function find_last_slot()
    local size = inventory.size()
    for i = size, 1, -1 do
        if not inventory.getItemDetail(i) then
            return i
        end
    end
    return 0
end

local function unlock_empty_slots()
    for slot, locked in pairs(locked_slots) do
        if inventory.getItemDetail(slot) == nil then
            locked_slots[slot] = nil
        end
    end
end

local function get_dye(part_color)
    local literal_color = colors[part_color]
    if not literal_color then
        if part_color == "background" then
            literal_color = colors.white
        else
            literal_color = colors.black
        end
    end
    return ink[literal_color]
end

--- Prints a page
---@param index integer -- The page number.
---@param page ddoc.Page -- The page to be printed.
---@param title? string -- The title of the page
---@param status_callback PrinterCallback -- Called on status updates. See [PrinterCallback](lua://PrinterCallback).
local function print_page(index, page, title, status_callback)
    status_callback("page", index)

    if title == nil then
        title = tostring(index)
    end

    if #page.parts == 0 then
        local dye_slot = find_item(get_most_common_dye())
        dropper.pullItems(inventory_name, dye_slot, 1)
        relay.setOutput(relay_dropper_face, true)
        local page_slot = find_item("minecraft:paper")
        hopper.pullItems(inventory_name, page_slot, 1)
        sleep(sleep_time)
        relay.setOutput(relay_dropper_face, false)
        printer.newPage()
        printer.setPageTitle(title)
        printer.endPage()
        sleep(sleep_time)
    else
        for i, part in ipairs(page.parts) do
            local dye = get_dye(part.color)
            local dye_slot = find_item(dye)
            dropper.pullItems(inventory_name, dye_slot, 1)
            relay.setOutput(relay_dropper_face, true)
            local page_item = i == 1 and "minecraft:paper" or "computercraft:printed_page"
            local page_slot = find_item(page_item)
            hopper.pullItems(inventory_name, page_slot, 1)
            sleep(sleep_time)
            relay.setOutput(relay_dropper_face, false)
            printer.newPage()
            printer.setPageTitle(title)
            for _, span in ipairs(part.spans) do
                printer.setCursorPos(span.column, span.row)
                printer.write(span.text)
            end
            printer.endPage()
            sleep(sleep_time)
        end
    end
end

--- Prints the document.
---@param document ddoc -- The ddoc to be printed.
---@param status_callback PrinterCallback -- Called on status updates. See [PrinterCallback](lua://PrinterCallback).
local function print_document(document, status_callback)
    local fail_reasons = {}

    hopper = peripheral.find("minecraft:hopper")
    dropper = peripheral.find("minecraft:dropper")
    relay = peripheral.find("redstone_relay")
    printer = peripheral.find("printer")
    crafter = peripheral.find("minecraft:crafter")
    inventory = peripheral.find("inventory", function (name, wrapped)
        return wrapped.size() >= 40
    end)

    if hopper == nil then
        fail_reasons[#fail_reasons+1] = "No hopper found."
    end
    if dropper == nil then
        fail_reasons[#fail_reasons+1] = "No dropper found."
    end
    if relay == nil then
        fail_reasons[#fail_reasons+1] = "No redstone relay found."
    end
    if printer == nil then
        fail_reasons[#fail_reasons+1] = "No printer found."
    end
    if crafter == nil then
        fail_reasons[#fail_reasons+1] = "No crafter found."
    end
    if inventory == nil then
        fail_reasons[#fail_reasons+1] = "No inventory found."
    end

    if #fail_reasons > 0 then
        status_callback("failed", table.unpack(fail_reasons))
        return
    end

    ---@cast hopper ccTweaked.peripheral.Inventory
    ---@cast dropper ccTweaked.peripheral.Inventory
    ---@cast relay ccTweaked.peripheral.RedstoneRelay
    ---@cast printer ccTweaked.peripheral.Printer
    ---@cast crafter ccTweaked.peripheral.Inventory
    ---@cast inventory ccTweaked.peripheral.Inventory

    inventory_name = peripheral.getName(inventory)

    ---@cast inventory_name string

    ---@type ddoc.Page[]
    local pages = ddoctools.as_pages(document, 25, 21)
    local needed_resources = {}

    needed_resources[#needed_resources+1] = {
        item_name = "minecraft:paper",
        count = #pages
    }
    if #pages > 1 then
        needed_resources[#needed_resources+1] = {
            item_name = "minecraft:string",
            count = #pages - 1 - math.floor((#pages - 1) / max_pages)
        }
    end
    local dyes = {}
    for _, page in ipairs(pages) do
        for _, part in ipairs(page.parts) do
            local dye = get_dye(part.color)
            if dyes[dye] then
                dyes[dye] = dyes[dye] + 1
            else
                dyes[dye] = 1
            end
        end
    end
    for dye, count in pairs(dyes) do
        needed_resources[#needed_resources+1] = {
            item_name = dye,
            count = count
        }
    end

    for i, res in ipairs(needed_resources) do
        local available = count_item(res.item_name)
        if available < res.count then
            fail_reasons[#fail_reasons+1] = ("Not enough %s (need %d, have %d)"):format(display_names[res.item_name], res.count, available)
        end
    end

    if #fail_reasons > 0 then
        status_callback("failed", table.unpack(fail_reasons))
        return
    end

    status_callback("started")

    local title = ""
    if document.what == "chapter" or document.what == "document" then
        ---@cast document ddoc.TitleWrapper
        title = document.title
    end

    for i, page in ipairs(pages) do
        unlock_empty_slots()
        local stack_index = (i-1) % 16 + 1
        local page_title = title
        if #pages > max_pages then
            local vol = ((i - 1) / max_pages) + 1
            if document.what == "chapter" then
                page_title = ("%s Vol. %d"):format(title, vol)
            else
                page_title = ("%s Vol. %d: %s"):format(title, vol, page.chaptertitle)
            end
        end
        print_page(i, page, page_title, status_callback)
        local stack_item = "computercraft:printed_page"
        if stack_index ~= 1 then
            stack_item = "computercraft:printed_pages"
            local page_slot = find_item("computercraft:printed_page")
            while page_slot == 0 do
                sleep(0.05)
                page_slot = find_item("computercraft:printed_page")
            end
            crafter.pullItems(inventory_name, page_slot, 1)
            relay.setOutput(relay_crafter_face, true)
            sleep(sleep_time)
            relay.setOutput(relay_crafter_face, false)
        end
        if i ~= #pages and stack_index ~= 16 then
            local stack_slot = find_item(stack_item)
            while stack_slot == 0 do
                sleep(0.05)
                stack_slot = find_item(stack_item)
            end
            local string_slot = find_item("minecraft:string")
            crafter.pullItems(inventory_name, stack_slot, 1)
            crafter.pullItems(inventory_name, string_slot, 1)
        else
            local last_slot = find_last_slot()
            local stack_slot = find_item(stack_item)
            while stack_slot == 0 do
                sleep(0.05)
                stack_slot = find_item(stack_item)
            end
            inventory.pushItems(inventory_name, stack_slot, 1, last_slot)
            locked_slots[last_slot] = true
        end
    end

    status_callback("done")
end

--- Prints the document, or queues it if the printer is busy.
---@param document ddoc -- The ddoc to be printed.
---@param status_callback PrinterCallback
local function queue_document(document, status_callback)
    if status_callback == nil then
        status_callback = basic_callback
    end

    if busy then
        queue[#queue+1] = {document = document, status_callback = status_callback}
        status_callback("queued", #queue)
        return
    end

    busy = true

    local _doc = document
    local _cb = status_callback

    while busy do
        local status = {pcall(print_document, _doc, _cb)}
        if not status[1] then
            status_callback("failed", table.unpack(status, 2), "Check for stuck items.")
            return
        end

        if #queue > 0 then
            local next = queue:remove(1)
            _doc = next.document
            _cb = next.status_callback
            for i, elem in ipairs(queue) do
                elem.status_callback("queue", i)
            end
        else
            busy = false
        end
    end
end

---@return boolean busy -- true if the printer is busy, false otherwise.
local function is_busy()
    return busy
end

---@return integer -- The length of the print queue, not including the document currently being printed.
local function get_queue_length()
    return #queue
end

return {
    print = queue_document,
    is_busy = is_busy,
    get_queue_length = get_queue_length
}