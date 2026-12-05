-----------------------------------
-- Smart Trust commands sent through the simulator's player chat packets.
-----------------------------------
local ffi = require('ffi')
local helpers = {}

local commandPacket = ffi.typeof([[
    struct {
        uint16_t id : 9;
        uint16_t size : 7;
        uint16_t sync;
        uint8_t Kind;
        uint8_t unknown00;
        char Str[128];
    }
]])

function helpers.sendCommand(player, command)
    local packet = commandPacket()
    assert(#command < ffi.sizeof(packet.Str), 'Smart Trust test command exceeded chat capacity')
    player.packets:clear()
    ffi.copy(packet.Str, command)
    player.packets:send(0x0B5, packet, ffi.sizeof(packet))
    xi.test.world:skipTime(1)

    local lines = {}
    for _, packet in pairs(player.packets:getIncoming()) do
        if packet.type == 0x017 then
            local text = ''
            for i = 0, packet.size - 24 do
                local byte = packet.data[i + 23]
                if byte == nil or byte == 0 then
                    break
                end

                text = string.format('%s%s', text, string.char(byte))
            end

            table.insert(lines, text)
        end
    end

    return lines
end

function helpers.findLine(lines, prefix)
    for _, line in ipairs(lines) do
        if line:sub(1, #prefix) == prefix then
            return line
        end
    end

    return nil
end

return helpers
