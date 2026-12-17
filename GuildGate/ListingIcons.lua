-- Shared artwork for personal listings. Only catalog entries can be
-- resolved from a Need received from another player.
local _, PN = ...
local Icons = { choices = {} }
PN.ListingIcons = Icons
local byKey, byPath = {}, {}

local function Register(path, label)
    local key = path:match("([^\\]+)$"):lower()
    if byKey[key] then return end
    local entry = { path = path, label = label }
    byKey[key], byPath[path:lower()] = path, key
    table.insert(Icons.choices, entry)
end

for _, service in ipairs(PN.Services.ICONS) do Register(service.path, service.label) end
for _, kind in ipairs(PN.Needs.ICONS) do Register(kind.icon, kind.name) end
Register("Interface\\Icons\\INV_Misc_Herb_Dreamfoil", "Dreamfoil")
for _, tag in ipairs(PN.Tags.PRESETS) do
    if tag.cat == "Professions" or tag.cat == "Positive" then
        Register(PN.Tags.IconPath(tag.name), tag.name)
    end
end

function Icons.Key(path)
    return type(path) == "string" and byPath[path:lower()] or nil
end

function Icons.Resolve(key)
    return byKey[key]
end

local function Tooltip(button, text)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Picture(button)
    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    return tex
end

-- The Needs editor is at the bottom of its pane. Open upwards there.
-- The optional automatic texture follows the chosen item or request type.
function Icons.Build(pane, parent, anchor, automatic)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(22, 22)
    button:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
    local edge = button:CreateTexture(nil, "BACKGROUND")
    edge:SetPoint("TOPLEFT", button, "TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, -1)
    edge:SetColorTexture(0, 0, 0, 0.85)
    button.texture = Picture(button)
    Tooltip(button, "Choose an icon for this listing")
    pane.iconButton = button

    local picker = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    pane.iconPicker = picker
    picker.cells = {}
    local cols, step, top = 6, 28, automatic and 34 or 6
    picker:SetSize(cols * step + 12, top + math.ceil(#Icons.choices / cols) * step + 6)
    if automatic then
        picker:SetPoint("BOTTOMRIGHT", button, "TOPRIGHT", 4, 5)
    else
        picker:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 4, -5)
    end
    picker:SetFrameStrata("DIALOG")
    picker:SetFrameLevel(parent:GetFrameLevel() + 15)
    picker:EnableMouse(true)
    picker:SetClampedToScreen(true)
    picker:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
    })
    picker:SetBackdropColor(0.07, 0.06, 0.05, 0.99)
    picker:SetBackdropBorderColor(unpack(PN.Skin.CARD_EDGE))
    picker:Hide()
    pane:HookScript("OnHide", function() picker:Hide() end)

    local function Select(path)
        pane.iconValue = path
        button.texture:SetTexture(path or automatic())
        picker:Hide()
    end
    if automatic then
        local auto = CreateFrame("Button", nil, picker, "UIPanelButtonTemplate")
        auto:SetSize(cols * step, 22)
        auto:SetPoint("TOP", picker, "TOP", 0, -6)
        auto:SetText("Automatic")
        auto:SetScript("OnClick", function() Select(nil) end)
        picker.auto = auto
        pane.RefreshIcon = function()
            if not pane.iconValue then button.texture:SetTexture(automatic()) end
        end
        pane.ResetIcon = function() Select(nil) end
        Select(nil)
    else
        Select(Icons.choices[1].path)
    end
    for i, entry in ipairs(Icons.choices) do
        local cell = CreateFrame("Button", nil, picker)
        cell:SetSize(step - 4, step - 4)
        cell:SetPoint("TOPLEFT", picker, "TOPLEFT", 8 + ((i-1) % cols) * step,
            -top - 2 - math.floor((i-1) / cols) * step)
        Picture(cell):SetTexture(entry.path)
        Tooltip(cell, entry.label)
        cell:SetScript("OnClick", function() Select(entry.path) end)
        picker.cells[i] = cell
    end
    button:SetScript("OnClick", function()
        if pane.suggest then pane.suggest:Hide() end
        picker:SetShown(not picker:IsShown())
    end)
    return button
end

