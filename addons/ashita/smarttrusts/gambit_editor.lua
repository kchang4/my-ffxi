local imgui = require('imgui')
local layout = {}

function layout.fixedField(label, value)
    imgui.BeginDisabled(true)
    if imgui.BeginCombo(label, value) then
        imgui.EndCombo()
    end

    imgui.EndDisabled()
end

local function renderPriority(state, view)
    local slot = state.selectedSlot[1]
    if imgui.BeginCombo('Priority slot', view.label(slot)) then
        for index = view.first, view.last do
            if not view.visible or view.visible(index) then
                imgui.PushID(index)
                if imgui.Selectable(view.label(index), index == slot) and index ~= slot then
                    state.selectedSlot[1] = index
                    view.select(index)
                end

                imgui.PopID()
            end
        end

        imgui.EndCombo()
    end
end

local function renderRule(state, view)
    local slot = state.selectedSlot[1]
    if not view.hasRow(slot) then
        return
    end

    imgui.Separator()
    imgui.BeginDisabled(view.readOnly and view.readOnly() or false)
    imgui.TextUnformatted('IF')
    view.condition()
    imgui.Separator()
    imgui.TextUnformatted('THEN')
    view.action()
    imgui.EndDisabled()
    imgui.Separator()

    imgui.BeginDisabled(not view.canSave(slot))
    if imgui.Button('Save') then
        view.save(slot)
    end

    imgui.EndDisabled()
    imgui.SameLine()
    imgui.BeginDisabled(state.pending ~= nil or not view.canLoadStock(slot))
    if imgui.Button('Load stock row') then
        view.loadStock(slot)
        state.status = 'Stock rule loaded into the draft. Save to apply it.'
    end

    imgui.EndDisabled()
    if view.extraButtons then
        view.extraButtons(slot)
    end
end

local function renderContents(state, view)
    view.checkTimeout()
    imgui.BeginDisabled(state.pending ~= nil)
    if imgui.Button('Refresh rules') then
        view.refresh(state.selectedSlot[1])
    end

    if view.mode then
        imgui.SameLine()
        view.mode()
    end

    imgui.EndDisabled()
    imgui.Separator()

    local ready = view.ready()
    imgui.BeginDisabled(state.pending ~= nil or not ready)
    imgui.TextWrapped(view.description())
    renderPriority(state, view)
    if ready and view.listButtons then
        view.listButtons()
    end

    if ready then
        renderRule(state, view)
    end

    imgui.EndDisabled()
    if ready and view.reference then
        view.reference()
    end

    imgui.Separator()
end

function layout.window(state, view, close)
    if not state.opened[1] then
        return
    end

    imgui.SetNextWindowSize({ 660, 570 }, ImGuiCond_FirstUseEver)
    if imgui.Begin('Gambit editor - ' .. view.name .. '###SmartTrustGambits', state.opened) then
        if state.context and state.context.loggedIn then
            renderContents(state, view)
        end

        imgui.TextWrapped(state.status)
    end

    imgui.End()
    if not state.opened[1] then
        close()
    end
end

return layout
