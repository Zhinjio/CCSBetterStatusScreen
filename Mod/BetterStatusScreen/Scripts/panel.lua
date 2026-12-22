-- Draws the pages on every objective screen in the world. All screens show the same page.
-- The screen's widget is a switcher with the game's three views (0 start, 1 active quest, 2 quest finished); ours is a fourth.

local Panel = { page = 1, shown = {} }
local cfg, log, Stock
local GOLD = { R = 0.723, G = 0.515, B = 0.008, A = 1 }
local WHITE = { R = 0.85, G = 0.85, B = 0.85, A = 1 }
local GRAY = { R = 0.32, G = 0.32, B = 0.32, A = 1 }
local BLACK = { R = 0, G = 0, B = 0, A = 1 }
local RED = { R = 0.75, G = 0.05, B = 0.03, A = 1 }
-- warnings by level: a wrong count is red, money to clean yellow, a mixed pack off-white
local LEVEL = { { R = 1, G = 0.07, B = 0.04, A = 1 }, { R = 1, G = 0.75, B = 0.03, A = 1 }, { R = 0.8, G = 0.77, B = 0.68, A = 1 } }
local WARNINGS = 5              -- how many fit on their page
local BACK = { R = 0.008, G = 0.009, B = 0.011, A = 1 }
local SIDE = { R = 0.022, G = 0.024, B = 0.028, A = 1 }
local ROWS = 14                 -- lines that fit in the table
local ITEM_ROWS = 15            -- items per column on the items page, which uses smaller text

local function valid(o) return o ~= nil and o:IsValid() end
local function text(widget)
    local ok, s = pcall(function() return widget:GetText():ToString() end)
    return ok and type(s) == "string" and s or ""
end
local function number(n)
    local s = ("%.0f"):format(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end
Panel.number = number

-- ------------------------------------------------------------------ pages: title and up to four columns of lines
local function pages()
    local list = { { kind = "all" } }
    if cfg.warningsPage ~= false then list[2] = { kind = "warnings" } end
    if Stock.totals then for _, c in ipairs(Stock.totals.list) do list[#list + 1] = { kind = "currency", code = c.code } end end
    list[#list + 1] = { kind = "supplies" }
    if cfg.itemsPage ~= false then list[#list + 1] = { kind = "items" } end
    list[#list + 1] = { kind = "game" }
    return list
end

local function compose(page)
    local t = Stock.totals
    local a, b, c, d = {}, {}, {}, {}
    local function row(w, x, y, z) a[#a + 1], b[#b + 1], c[#c + 1], d[#d + 1] = w or " ", x or " ", y or " ", z or " " end
    local title, levels = nil, {}
    -- supplies: a line in yellow when there are too few
    local function supply(name, n, low)
        row(name, number(n), n < low and "LOW" or nil)
        levels[#a] = n < low and 2 or nil
    end
    if not t then
        title = "Status"
        row("Counting...")
    elseif page.kind == "all" then
        title = "All currencies"
        row("CURRENCY", "TOTAL", "IN STOCK", "PROCESSING")
        for i, cur in ipairs(t.list) do
            if #a >= ROWS then a[#a] = ("and %d more"):format(#t.list - i + 2); b[#b], c[#c], d[#d] = " ", " ", " "; break end
            row(cur.code, number(cur.value), number(cur.stock), number(cur.value - cur.stock))
        end
    elseif page.kind == "warnings" then
        title = "Warnings"
    elseif page.kind == "currency" then
        local cur = t.currencies[page.code]
        title = page.code
        local sign = " (" .. (Stock.signs[page.code] or page.code) .. ")"
        row("DENOMINATION" .. sign, "COUNT", "IN STOCK", "VALUE" .. sign)
        for _, r in ipairs(cur and cur.rows or {}) do
            if #a >= ROWS then break end
            local face = r.value % 1 == 0 and number(r.value) or ("%.2f"):format(r.value)
            row(face .. (r.coin and " coin" or ""), number(r.count), number(r.stock), number(r.count * r.value))
        end
        local value = { bills = 0, coins = 0 }
        for _, r in ipairs(cur and cur.rows or {}) do
            local kind = r.coin and "coins" or "bills"
            value[kind] = value[kind] + r.count * r.value
        end
        local sums = {}
        for _, kind in ipairs({ "bills", "coins" }) do
            if value[kind] > 0 then
                local cents = math.floor(value[kind] * 100 + 0.5) % 100
                local whole = number(math.floor(value[kind] + 0.005))
                sums[#sums + 1] = ("%s %s%s %s"):format(Stock.signs[page.code] or page.code, whole,
                    cents > 0 and (".%02d"):format(cents) or "", kind)
            end
        end
        title = page.code .. "   " .. table.concat(sums, ",  ")
    elseif page.kind == "supplies" then
        title = "Supplies"
        row("SUPPLY", "FULL")
        for _, s in ipairs(Stock.SPOOLS) do
            supply(s.name, t.spools[s.class] or 0, cfg.lowSpools)
        end
        row()
        row("PALLETS", "EMPTY")
        for _, p in ipairs(Stock.PALLETS) do
            supply(p.name, t.pallets[p.class] or 0, cfg.lowPallets)
        end
    else
        title = "Items"
        -- the fixed list, then anything else held; ring boxes from added currencies go with the other rings
        local items, listed, extra, rings = {}, {}, {}, {}
        for _, item in ipairs(Stock.ITEMS) do listed[item[1]] = true end
        for class, n in pairs(t.items) do
            if not listed[class] then
                local to = class:find("^BP_Ring") and rings or extra
                to[#to + 1] = { Stock.nameOf(class), n }
            end
        end
        local function byName(x, y) return x[1] < y[1] end
        table.sort(extra, byName)
        table.sort(rings, byName)
        for _, item in ipairs(Stock.ITEMS) do
            items[#items + 1] = { item[2], t.items[item[1]] or 0 }
            if item[1] == "BP_RingJPY_C" then for _, r in ipairs(rings) do items[#items + 1] = r end end
        end
        for _, e in ipairs(extra) do items[#items + 1] = e end
        local half = math.min(ITEM_ROWS, math.max(11, math.ceil(#items / 2)))
        row("ITEM", "COUNT", "ITEM", "COUNT")
        for i = 1, half do
            local left, right = items[i], items[i + half]
            row(left and left[1], left and number(left[2]), right and right[1], right and number(right[2]))
        end
    end
    if page.kind == "supplies" and t then           -- one text per cell, so that each line has its own color
        local cells, colors = {}, {}
        for i = 1, #a do
            for j, column in ipairs({ a, b, c }) do cells[(i - 1) * 3 + j], colors[(i - 1) * 3 + j] = column[i], levels[i] end
        end
        return title, cells, colors
    end
    return title, { table.concat(a, "\n"), table.concat(b, "\n"), table.concat(c, "\n"), table.concat(d, "\n") }
end

-- compass directions: the game has none, so north is the end wall of the Warehouse (northYaw in config.lua)
local COMPASS = { [0] = "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local function compass(yaw) return COMPASS[math.floor((yaw - cfg.northYaw) / 45 + 0.5) % 8] end

local function directions(me, w)
    if not (me and w.x) then return "" end
    local x, y, z = (w.x - me.x) / 100, (w.y - me.y) / 100, (w.z - me.floor) / 100
    local d = math.sqrt(x * x + y * y)
    local step = d < 10 and 1 or 5
    local where = d < 1.5 and "right next to you"
        or ("~%d m %s of you"):format(math.floor(d / step + 0.5) * step, compass(math.deg(math.atan(y, x))))
    local height = "floor level"
    if z <= -0.5 then height = ("~%d m below your floor"):format(math.max(1, math.floor(0.5 - z)))
    elseif z >= 0.5 then height = ("~%d m above the floor"):format(math.max(1, math.floor(z + 0.5))) end
    return where .. ", " .. height
end

local function warningBar(me)
    local w = cfg.warningBar ~= false and Stock.warnings[1]
    if not w then return "" end
    local more = #Stock.warnings - 1
    return ("%s (%s): %s%s"):format(w.text, w.place, directions(me, w), more > 0 and ("   +%d more"):format(more) or "")
end

-- the lines of the warnings page, and the level that colors each
local function warningList(me)
    local list = Stock.warnings
    if #list == 0 then return { "Nothing to report" }, {} end
    local lines, levels = { me and "YOU ARE FACING " .. me.facing or "" }, {}
    for i = 1, WARNINGS do
        local w = list[i]
        lines[i + 1] = w and ("%s (%s)\n      %s"):format(w.text, w.place, directions(me, w)) or ""
        levels[i + 1] = w and w.level
    end
    lines[WARNINGS + 2] = (#list > WARNINGS and ("and %d more\n"):format(#list - WARNINGS) or "") .. "\n" .. cfg.northNote
    return lines, levels
end

-- ------------------------------------------------------------------ widgets
local classes = {}
local function make(name, tree)
    if not valid(classes[name]) then classes[name] = StaticFindObject("/Script/UMG." .. name) end
    local o = StaticConstructObject(classes[name], tree)
    assert(valid(o), "cannot create " .. name)
    return o
end
local function label(tree, points, color, justify)
    local t = make("TextBlock", tree)
    t.Font.Size = points
    t:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    if justify then t:SetJustification(justify) end
    return t
end
local function box(tree, color, content, l, t, r, b)
    local o = make("Border", tree)
    o:SetBrushColor(color)
    o:SetPadding({ Left = l, Top = t, Right = r, Bottom = b })
    o:SetContent(content)
    return o
end
local function fill(slot, weight) slot:SetSize({ SizeRule = 1, Value = weight }) end

-- the quest's own text carries the game's styles and pictures, so it goes in the same kind of widget the game uses
local function questText(tree, source)
    local rt = make("RichTextBlock", tree)
    rt.DecoratorClasses[1] = source.DecoratorClasses[1]
    rt.TextStyleSet = source.TextStyleSet
    rt.WrapTextAt = 560
    local scale = make("ScaleBox", tree)
    scale.StretchDirection = 1
    scale:AddChild(rt)
    return rt, scale
end

local function build(screen)
    local ui = screen.Widget:GetUserWidgetObject()
    if not valid(ui) then return end                -- not drawn yet, tried again on the next count
    local switcher, tree = ui.Switcher, ui.WidgetTree
    assert(valid(switcher), "unexpected screen layout")
    local p = { screen = screen, ui = ui, switcher = switcher, last = {} }

    local main = make("VerticalBox", tree)
    local head = make("HorizontalBox", tree)
    p.title = label(tree, 22, BLACK)
    fill(head:AddChildToHorizontalBox(p.title), 1)
    p.hint = label(tree, 15, BLACK, 2)
    head:AddChildToHorizontalBox(p.hint):SetVerticalAlignment(2)
    main:AddChildToVerticalBox(box(tree, GOLD, head, 20, 8, 20, 8))

    local body = make("HorizontalBox", tree)
    fill(main:AddChildToVerticalBox(body), 1)
    -- one table shown at a time: numbers in wide columns, items with long names in smaller text, warnings as lines
    local function grid(points, weights, right)
        local g, columns = make("HorizontalBox", tree), {}
        for i, weight in ipairs(weights) do
            columns[i] = label(tree, points, WHITE, right[i] and 2 or 0)
            local slot = g:AddChildToHorizontalBox(columns[i])
            fill(slot, weight)
            if i == 3 and not right[i] then slot:SetPadding({ Left = 24, Top = 0, Right = 0, Bottom = 0 }) end
        end
        return { box = g, columns = columns }
    end
    p.tables = { numbers = grid(17, { 1.5, 1.2, 1.2, 1.2 }, { false, true, true, true }),
        currency = grid(17, { 2.1, 0.95, 1.05, 1.4 }, { false, true, true, true }),
        items = grid(13, { 2.5, 0.65, 2.75, 0.65 }, { false, true, false, true }) }
    local lines = { box = make("VerticalBox", tree), columns = {} }
    for i = 1, WARNINGS + 2 do
        lines.columns[i] = label(tree, 15, WHITE)
        lines.box:AddChildToVerticalBox(lines.columns[i])
    end
    p.tables.warnings = lines
    local supplies = { box = make("VerticalBox", tree), columns = {} }
    for _ = 1, 3 + #Stock.SPOOLS + #Stock.PALLETS do        -- two headers and an empty line
        local line = make("HorizontalBox", tree)
        for i, weight in ipairs({ 1.5, 1.2, 2.4 }) do
            local cell = label(tree, 17, WHITE, i == 2 and 2 or 0)
            supplies.columns[#supplies.columns + 1] = cell
            local slot = line:AddChildToHorizontalBox(cell)
            fill(slot, weight)
            if i == 3 then slot:SetPadding({ Left = 40, Top = 0, Right = 0, Bottom = 0 }) end
        end
        supplies.box:AddChildToVerticalBox(line)
    end
    p.tables.supplies = supplies
    supplies.box:SetVisibility(1)
    p.tables.currency.box:SetVisibility(1)
    p.tables.items.box:SetVisibility(1)
    p.tables.warnings.box:SetVisibility(1)
    local both = make("VerticalBox", tree)
    both:AddChildToVerticalBox(p.tables.numbers.box)
    both:AddChildToVerticalBox(p.tables.currency.box)
    both:AddChildToVerticalBox(p.tables.items.box)
    both:AddChildToVerticalBox(p.tables.warnings.box)
    both:AddChildToVerticalBox(supplies.box)
    fill(body:AddChildToHorizontalBox(box(tree, BACK, both, 20, 14, 20, 0)), 2.3)

    local side = make("VerticalBox", tree)
    p.questHead = label(tree, 14, GOLD)
    side:AddChildToVerticalBox(p.questHead)
    p.questName = label(tree, 20, WHITE)
    p.questName:SetAutoWrapText(true)
    side:AddChildToVerticalBox(p.questName):SetPadding({ Left = 0, Top = 6, Right = 0, Bottom = 10 })
    local ok, rich, scale = pcall(questText, tree, ui.Description_RichTextBlock)
    if ok then
        p.rich = rich
        side:AddChildToVerticalBox(scale)
    else
        log("quest text shown plain: " .. tostring(rich))
        p.plain = label(tree, 15, WHITE)
        p.plain:SetAutoWrapText(true)
        side:AddChildToVerticalBox(p.plain)
    end
    p.progress = label(tree, 20, GOLD)
    side:AddChildToVerticalBox(p.progress):SetPadding({ Left = 0, Top = 10, Right = 0, Bottom = 0 })
    fill(body:AddChildToHorizontalBox(box(tree, SIDE, side, 16, 14, 16, 0)), 1)

    p.status = label(tree, 14, GRAY)
    main:AddChildToVerticalBox(box(tree, BACK, p.status, 20, 4, 20, 6))
    p.alert = label(tree, 17, WHITE)
    p.alertBox = box(tree, RED, p.alert, 20, 6, 20, 8)
    main:AddChildToVerticalBox(p.alertBox)
    p.back = box(tree, BACK, main, 0, 0, 0, 0)
    p.view = switcher:GetActiveWidgetIndex()
    switcher:AddChild(p.back)
    return p
end

local function set(p, key, widget, value)
    if p.last[key] == value then return false end
    p.last[key] = value
    widget:SetText(FText(value == "" and " " or value))
    return true
end

local function redraw(p)
    p.ui:ForceLayoutPrepass()
    p.ui:Redraw()               -- the game's own: the screen stays frozen until this is called
end

local function update(p, view, now)
    local active = p.switcher:GetActiveWidget()
    local ours = valid(active) and active:GetAddress() == p.back:GetAddress()
    if not ours then
        local index = p.switcher:GetActiveWidgetIndex()
        if index ~= p.view then p.view, p.since = index, now end
    end
    if view.game or (p.view == 2 and not ours and now - (p.since or 0) < 8) then
        if ours then p.switcher:SetActiveWidgetIndex(p.view); redraw(p) end
        return
    end
    local changed = not ours
    if changed then p.switcher:SetActiveWidget(p.back) end
    changed = set(p, "title", p.title, view.title) or changed
    changed = set(p, "hint", p.hint, view.hint) or changed
    local shown = view.table
    if (p.table or "numbers") ~= shown then
        p.table = shown
        for name, t in pairs(p.tables) do t.box:SetVisibility(name == shown and 0 or 1) end
        changed = true
    end
    for i, column in ipairs(p.tables[shown].columns) do
        if shown == "warnings" or shown == "supplies" then
            local value, level = view.columns[i] or "", view.levels[i] or 0
            if set(p, shown .. i, column, value) then
                if shown == "warnings" then column:SetVisibility(value == "" and 1 or 0) end
                changed = true
            end
            if p.last["level" .. shown .. i] ~= level then
                p.last["level" .. shown .. i] = level
                column:SetColorAndOpacity({ SpecifiedColor = LEVEL[level] or WHITE, ColorUseRule = 0 })
                changed = true
            end
        else changed = set(p, shown .. i, column, view.columns[i]) or changed end
    end
    changed = set(p, "status", p.status, view.status) or changed
    local alert = shown == "warnings" and "" or view.alert
    if set(p, "alert", p.alert, alert) then
        p.alertBox:SetVisibility(alert == "" and 1 or 0)
        changed = true
    end
    local level = view.level or 1
    if p.last.alertLevel ~= level then
        p.last.alertLevel = level
        p.alertBox:SetBrushColor(level == 1 and RED or LEVEL[level])
        p.alert:SetColorAndOpacity({ SpecifiedColor = level == 1 and WHITE or BLACK, ColorUseRule = 0 })
        changed = true
    end
    local quest = p.view == 1
    changed = set(p, "questHead", p.questHead, quest and "SET FOR DELIVERY" or "NO QUEST SET FOR DELIVERY") or changed
    changed = set(p, "questName", p.questName, quest and text(p.ui.ObjectiveName) or "") or changed
    local description = quest and text(p.ui.Description_RichTextBlock) or ""
    if p.rich then changed = set(p, "quest", p.rich, description) or changed
    else changed = set(p, "quest", p.plain, (description:gsub("<[^>]*>", ""))) or changed end
    changed = set(p, "progress", p.progress, quest and text(p.ui.Progress) or "") or changed
    if changed then redraw(p); p.again = now + 0.5
    elseif p.again and now >= p.again then p.again = nil; redraw(p) end
end

-- ------------------------------------------------------------------ driver
local failed = {}
local function adopt()
    for _, screen in ipairs(Stock.screens) do
        if valid(screen) then
            local address = screen:GetAddress()
            local p = Panel.shown[address]
            if not (p and valid(p.screen) and valid(p.back)) and not failed[address] then
                local ok, made = pcall(build, screen)
                if ok then
                    Panel.shown[address] = made
                    if made then log("page added to a screen") end
                else failed[address] = true; log("screen left alone: " .. tostring(made)) end
            end
        end
    end
end

local nextUpdate, adopted = 0, nil
local me                        -- where the player is; only followed near a screen, where the directions can be read
local function follow(pawn)
    local at = pawn:K2_GetActorLocation()
    local near = not me
    for _, p in pairs(Panel.shown) do
        if valid(p.screen) then
            local o = p.screen:K2_GetActorLocation()
            near = near or (o.X - at.X) ^ 2 + (o.Y - at.Y) ^ 2 + (o.Z - at.Z) ^ 2 < 2000 ^ 2
        end
    end
    if not near then return end
    local ok, half = pcall(function() return pawn.CapsuleComponent:GetScaledCapsuleHalfHeight() end)
    me = { x = at.X, y = at.Y, floor = at.Z - (ok and type(half) == "number" and half or 90),
        facing = compass(pawn:GetControlRotation().Yaw) }
end
function Panel.step(pawn)
    local now = os.clock()
    if now < nextUpdate then return end
    nextUpdate = now + 0.5
    if adopted ~= Stock.screens then adopted = Stock.screens; adopt() end
    if not next(Panel.shown) then return end
    local list = pages()
    local counted = Stock.totals ~= nil          -- until then there is one page, and no turning
    if not counted then list = { { kind = "all" } }
    elseif Panel.page > #list then Panel.page = 1 elseif Panel.page < 1 then Panel.page = #list end
    local page = list[counted and Panel.page or 1]
    local view = { game = page.kind == "game" }
    if not view.game then
        view.title, view.columns, view.levels = compose(page)
        view.table = Stock.totals and page.kind ~= "all" and page.kind or "numbers"
        view.hint = not counted and "" or ("%d/%d   %s: next"):format(Panel.page, #list, cfg.nextKey)
        follow(pawn)
        view.alert, view.level = warningBar(me), Stock.warnings[1] and Stock.warnings[1].level
        if view.table == "warnings" then view.columns, view.levels = warningList(me) end
        view.status = not Stock.ready and "First count running" or Stock.moving
            and "Money is moving: totals settle when it stops" or "Up to date. Money in your hands is not counted"
    end
    for address, p in pairs(Panel.shown) do
        if not (valid(p.screen) and valid(p.ui) and valid(p.switcher) and valid(p.back)) then Panel.shown[address] = nil
        else
            local ok, err = pcall(update, p, view, now)
            if not ok then Panel.shown[address] = nil; failed[address] = true; log("screen dropped: " .. tostring(err)) end
        end
    end
end

-- true when the player is near a screen and facing it
function Panel.lookedAt(pawn)
    local at, r = pawn:K2_GetActorLocation(), pawn:GetControlRotation()
    local yaw, pitch = math.rad(r.Yaw), math.rad(r.Pitch)
    local fx, fy, fz = math.cos(pitch) * math.cos(yaw), math.cos(pitch) * math.sin(yaw), math.sin(pitch)
    for _, p in pairs(Panel.shown) do
        if valid(p.screen) then
            local o = p.screen:K2_GetActorLocation()
            local x, y, z = o.X - at.X, o.Y - at.Y, o.Z - at.Z
            local d = math.sqrt(x * x + y * y + z * z)
            if d < 1500 and (d < 1 or (x * fx + y * fy + z * fz) / d > 0.75) then return true end
        end
    end
    return false
end

-- north becomes the Warehouse wall the player faces, until the game is closed; its walls stand at 357 degrees
function Panel.setNorth(pawn)
    cfg.northYaw = (math.floor((pawn:GetControlRotation().Yaw - 357) / 90 + 0.5) * 90 + 357) % 360
    nextUpdate = 0
    log(("north set to %.1f"):format(cfg.northYaw))
end

function Panel.turn(by)
    if not Stock.totals then return end
    Panel.page = Panel.page + by
    nextUpdate = 0
end
function Panel.reset() Panel.shown, failed, adopted, nextUpdate, me = {}, {}, nil, 0, nil end
function Panel.setup(config, logger, stock) cfg, log, Stock = config, logger, stock; Panel.page = config.startPage end
return Panel
