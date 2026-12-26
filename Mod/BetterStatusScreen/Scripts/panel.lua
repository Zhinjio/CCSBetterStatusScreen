-- Draws the pages on every objective screen in the world. All screens show the same page.
-- The screen's widget is a switcher with the game's three views (0 start, 1 active quest, 2 quest finished); ours is a fourth.

local Panel = { page = 1, shown = {} }
local cfg, log, Stock, Quests
local GOLD = { R = 0.723, G = 0.515, B = 0.008, A = 1 }
local WHITE = { R = 0.85, G = 0.85, B = 0.85, A = 1 }
local GRAY = { R = 0.32, G = 0.32, B = 0.32, A = 1 }
local DIM = { R = 0.42, G = 0.42, B = 0.42, A = 1 }       -- names beside numbers, light enough to read
local BLACK = { R = 0, G = 0, B = 0, A = 1 }
local RED = { R = 0.75, G = 0.05, B = 0.03, A = 1 }
-- warnings by level: a wrong count is red, money to clean yellow, a mixed pack off-white
local LEVEL = { { R = 1, G = 0.07, B = 0.04, A = 1 }, { R = 1, G = 0.75, B = 0.03, A = 1 }, { R = 0.8, G = 0.77, B = 0.68, A = 1 },
    { R = 0.815, G = 0.768, B = 0.002, A = 1 }, { R = 0.791, G = 0.114, B = 0.807, A = 1 } }     -- 4 and 5: story quest, other quest
local WARNINGS = 5              -- how many fit on their page
local BACK = { R = 0.008, G = 0.009, B = 0.011, A = 1 }
local STRIPE = { R = 0.035, G = 0.037, B = 0.042, A = 1 }
local SIDE = { R = 0.022, G = 0.024, B = 0.028, A = 1 }
local AFFECTED = { "Ink", "Goo", "Dirty", "Wet", "Marked" }
local ROWS = 14                 -- lines that fit in the table, two of them under it
local QUEST_ROWS = 17           -- lines on the page of active quests, in smaller text
local OFFER_ROWS = 14           -- lines on the page of offers, which has the whole width of the screen and two lines under it
local ITEM_ROWS = 15            -- lines on the items page, with its header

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
-- text broken into lines of about this width, in letters of average width
local NARROW = "[iIljtfr%.,:;'| ]"
local function wrapText(s, width)
    local lines, line, used = {}, "", 0
    for word in s:gmatch("%S+") do
        local w = 0
        for _, code in utf8.codes(word) do
            local c = utf8.char(code)
            w = w + (c:find(NARROW) and 0.55 or c:find("[MW]") and 1.45 or c:find("%u") and 1.2 or 1)
        end
        if line ~= "" and used + 0.55 + w > width then
            lines[#lines + 1] = line
            line, used = word, w
        else
            line, used = line == "" and word or line .. " " .. word, used + 0.55 + w
        end
    end
    lines[#lines + 1] = line
    return lines
end

-- a quest's lines: its name on the left, its goals next to it
-- for each page: its lines without the header, and how wide the name, the goal and the stock may get
local FITS = { quests = { QUEST_ROWS - 2, 18, 18.5, 14 }, offers = { OFFER_ROWS - 2, 19, 20.5, 15.5 } }
local function questRows(q, fit)
    local rows = {}
    for _, g in ipairs(q.goals) do
        local need, status = wrapText(g.need, fit[3]), wrapText(g.status, fit[4])
        for i = 1, math.max(#need, #status) do
            rows[#rows + 1] = { need = need[i] or "", status = status[i] or "", level = q.timed and g.covered == false and 1 or nil }
        end
    end
    for i, part in ipairs(wrapText(q.name, fit[2] - (q.locked and 2 or 0))) do
        rows[i] = rows[i] or { need = "", status = "" }
        rows[i].name = part
    end
    while #rows > fit[1] do rows[#rows] = nil end
    return rows
end

-- quests over as many pages as they need
local function questPages(list, kind)
    local quests = kind == "offers" and Quests.offers or Quests.active
    local first, page, lines, fit = #list + 1, nil, 0, FITS[kind]
    for _, q in ipairs(quests) do
        q.rows = q.rows or questRows(q, fit)
        if not page or lines + #q.rows > fit[1] then
            page, lines = { kind = kind, quests = {}, part = #list - first + 2 }, 0
            list[#list + 1] = page
        end
        page.quests[#page.quests + 1] = q
        lines = lines + #q.rows
    end
    if not page then list[first] = { kind = kind, quests = {}, part = 1 } end
    for i = first, #list do list[i].parts = #list - first + 1 end
end

-- what the items page lists: the fixed list, then anything else held; ring boxes from added currencies go with the other rings
local function allItems()
    local t = Stock.totals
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
    return items
end

-- a long name goes on two lines, before its part in brackets if it has one
local itemNames = {}
local function itemName(name)
    if itemNames[name] then return itemNames[name] end
    local lines = wrapText(name, 15.5)
    local first, second = name:match("^(.-) (%b())$")
    if #lines > 1 and first then
        lines = wrapText(first, 15.5)
        for _, part in ipairs(wrapText(second, 15.5)) do lines[#lines + 1] = part end
    end
    for i = 2, #lines do lines[i] = "   " .. lines[i] end
    itemNames[name] = lines
    return lines
end

-- items in two columns of about the same length, over more pages when they do not fit
local function itemPages(list)
    local items, total = allItems(), 0
    for _, item in ipairs(items) do item.lines = itemName(item[1]); total = total + #item.lines end
    local most = ITEM_ROWS - 1
    local parts = math.ceil(total / (most * 2))
    local columns, used
    while true do
        local goal = math.min(most, math.ceil(total / (parts * 2)) + (parts > 1 and 1 or 0))
        repeat                                      -- the shortest columns that hold everything
            columns, used = { {} }, 0
            for _, item in ipairs(items) do
                if used + #item.lines > goal and used > 0 then columns[#columns + 1] = {}; used = 0 end
                table.insert(columns[#columns], item)
                used = used + #item.lines
            end
            goal = goal + 1
        until #columns <= parts * 2 or goal > most
        if #columns <= parts * 2 then break end
        parts = parts + 1
    end
    for i = 1, parts do list[#list + 1] = { kind = "items", part = i, parts = parts, left = columns[i * 2 - 1] or {}, right = columns[i * 2] or {} } end
end

-- the supplies that config.lua lists, in one column, or in two with smaller text when there are containers among them
local layout
local function supplyLayout()
    if layout then return layout end
    local groups, small, most, long = {}, false, 0, false
    for _, group in ipairs(Stock.SUPPLIES) do
        local listed = { title = group.title, side = group.side }
        for _, supply in ipairs(group) do if Stock.limitOf(supply) > 0 then listed[#listed + 1] = supply; long = long or #supply.name > 17 end end
        if #listed > 0 then
            groups[#groups + 1] = listed
            small = small or group.extra == true
        end
    end
    layout = { columns = {}, small = small }
    for side = 1, small and 2 or 1 do
        local column, lines = { headers = {}, gaps = {} }, 0
        for _, group in ipairs(groups) do
            if not small or group.side == side then
                if lines > 0 then lines = lines + 1; column.gaps[#column.gaps + 1] = lines end
                column.headers[#column.headers + 1] = lines + 1
                column[#column + 1] = group
                lines = lines + 1 + #group
            end
        end
        column.lines = lines
        most = math.max(most, lines)
        if lines > 0 then layout.columns[#layout.columns + 1] = column end
    end
    layout.points = not small and 17 or most <= 13 and not long and 16 or 14
    return layout
end
-- one text per cell, so that each line has its own color: yellow when there are too few
local function supplyLines()
    local cells, colors, striped, line = {}, {}, {}, 0
    local small = layout.small
    local width = small and 2 or 3
    local function row(name, count, low, level)
        for i, s in ipairs(small and { name, (low ~= " " and low .. "  " or "") .. count } or { name, count, low }) do
            cells[line * width + i], colors[line * width + i] = s, level
        end
        line = line + 1
    end
    for _, column in ipairs(layout.columns) do
        for i, group in ipairs(column) do
            if i > 1 then row(" ", " ", " ") end
            row(group.title, "QTY", " ")
            for n, supply in ipairs(group) do
                local have = Stock.supplyOf(supply)
                local low = have < Stock.limitOf(supply)
                row(supply.name, number(have), low and "LOW" or " ", low and 2 or nil)
                striped[line] = n % 2 == 0
            end
        end
    end
    return "Supplies", cells, colors, striped
end

-- a table of this many lines, on as many pages as it needs
local function tablePages(list, count, kind, code)
    local parts = math.max(1, math.ceil(count / (ROWS - 3)))
    for i = 1, parts do list[#list + 1] = { kind = kind, code = code, part = i, parts = parts } end
end
local function onPage(list, page)
    local at = (page.part - 1) * (ROWS - 3)
    return table.move(list, at + 1, math.min(#list, at + ROWS - 3), 1, {})
end
local function numbered(title, page)
    return page.parts > 1 and ("%s   %d of %d"):format(title, page.part, page.parts) or title
end

local function pages()
    local list = {}
    tablePages(list, Stock.totals and #Stock.totals.list or 0, "all")
    if cfg.warningsPage ~= false then list[#list + 1] = { kind = "warnings" } end
    if cfg.activeQuestsPage ~= false then questPages(list, "quests") end
    if cfg.questOffersPage ~= false then questPages(list, "offers") end
    if Stock.totals then for _, c in ipairs(Stock.totals.list) do if c.held then tablePages(list, #c.rows, "currency", c.code) end end end
    if #supplyLayout().columns > 0 then list[#list + 1] = { kind = "supplies" } end
    if cfg.itemsPage ~= false and Stock.totals then itemPages(list) end
    list[#list + 1] = { kind = "game" }
    return list
end

-- "USD($)"
local function coded(code)
    local sign, name = Stock.signs[code], Stock.nameOf(code)
    return sign and sign ~= code and sign ~= code:match("^[^_]+") and name .. "(" .. sign .. ")" or name
end

-- under the tables: a note, or the numbers of bills that need work (AFFECTED names them); ~ is an estimate, for containers with several currencies
local function footer(page)
    local t = Stock.totals
    if t and page.kind == "offers" and #Quests.active > 0 then
        return "Money and items to fulfill active quests are not included in determining which offered quests you can cover with current stock"
    end
    local c = t and (page.kind == "all" and t or page.kind == "currency" and t.currencies[page.code])
    if not c then return "" end
    local function part(k) return (c.about and c.about[k] and "~" or "") .. number(c.dirt[k] or 0) end
    return "", { part("Splatted"), part("Goo"), part("Dirty"), part("Wet"), number(c.marked) }
end

local function clock(seconds)
    if not seconds then return "" end
    local m = math.floor(seconds / 60)
    if m < 1 then return "< 1m" end
    return m >= 60 and ("%dh %02dm"):format(math.floor(m / 60), m % 60) or m .. "m"
end

-- the active quests or the offers: story quests in yellow and the others in purple, as in the game. What a timed quest
-- still needs is red when the stock falls short.
local function questLines(page)
    local offers = page.kind == "offers"
    local cells, levels, striped, locks = {}, {}, {}, {}
    local lines, width = 0, offers and 6 or 4
    local function line(...)                    -- the offers have two columns more: what they pay
        for i, s in ipairs({ ... }) do if i <= width then cells[lines * width + i] = s end end
        lines = lines + 1
    end
    line("", "STILL", "TIME", "YOUR", "", "")
    line(offers and "OFFER" or "QUEST", "NEEDS", "LEFT", "STOCK", "REP", "BTC")
    for n, q in ipairs(page.quests) do
        for i, r in ipairs(q.rows) do
            line(r.name or "", r.need, i == 1 and clock(q.time) or "", r.status, i == 1 and q.rep and number(q.rep) or "", i == 1 and q.btc and number(q.btc) or "")
            local at = (lines - 1) * width
            levels[at + 1], levels[at + 2], levels[at + 4] = q.story and 4 or 5, r.level, r.level
            striped[lines] = n % 2 == 0
            locks[lines] = i == 1 and q.locked or nil
        end
    end
    if #page.quests == 0 then line("None", "", "", "", "", "") end
    local title = offers and "Quest offers" or "Active quests"
    return page.parts > 1 and ("%s   %d of %d"):format(title, page.part, page.parts) or title, cells, levels, striped, nil, locks
end

local function itemLines(page)
    local cells, striped = {}, {}
    for side, items in ipairs({ page.left, page.right }) do
        local at = (side - 1) * ITEM_ROWS + 1       -- the right half follows the left
        cells[at * 2 - 1], cells[at * 2] = "ITEM", "QTY"
        for n, item in ipairs(items) do
            for i, part in ipairs(item.lines) do
                at = at + 1
                cells[at * 2 - 1], cells[at * 2] = part, i == 1 and number(item[2]) or ""
                striped[at] = n % 2 == 0
            end
        end
    end
    return page.parts > 1 and ("Items   %d of %d"):format(page.part, page.parts) or "Items", cells, {}, striped
end

local function compose(page)
    if (page.kind == "quests" or page.kind == "offers") and Stock.totals then return questLines(page) end
    if page.kind == "supplies" and Stock.totals then return supplyLines() end
    local t = Stock.totals
    local a, b, c, d, e = {}, {}, {}, {}, {}
    local function row(v, w, x, y, z)
        a[#a + 1], b[#b + 1], c[#c + 1], d[#d + 1], e[#e + 1] = v or " ", w or " ", x or " ", y or " ", z or " "
    end
    local title, sums = nil, {}
    if not t then
        title = "Status"
        row("Counting...")
    elseif page.kind == "all" then
        title = numbered("All currencies", page)
        row("CURRENCY", "TOTAL", "QUEUE", "PROCESSING", "IN STOCK")
        for _, cur in ipairs(onPage(t.list, page)) do
            row(coded(cur.code), number(cur.value), number(cur.queued),
                number(math.max(0, cur.value - cur.queued - cur.stock)), number(cur.stock))
        end
    elseif page.kind == "warnings" then
        title = "Warnings"
    elseif page.kind == "currency" then
        local cur = t.currencies[page.code]
        row("TYPE", "QUEUE", "PROCESSING", "IN STOCK", "VALUE")
        for _, r in ipairs(onPage(cur and cur.rows or {}, page)) do
            local face = r.value % 1 == 0 and number(r.value) or ("%.2f"):format(r.value)
            row(face .. (r.coin and " coin" or ""), number(r.queued), number(r.count - r.queued - r.stock),
                number(r.stock), number(r.count * r.value))
        end
        local value = { bills = 0, coins = 0 }
        for _, r in ipairs(cur and cur.rows or {}) do
            local kind = r.coin and "coins" or "bills"
            value[kind] = value[kind] + r.count * r.value
        end
        for _, kind in ipairs({ "bills", "coins" }) do
            if value[kind] > 0 then
                local cents = math.floor(value[kind] * 100 + 0.5) % 100
                local whole = number(math.floor(value[kind] + 0.005))
                sums[kind] = whole .. (cents > 0 and (".%02d"):format(cents) or "")
            end
        end
        title = numbered(coded(page.code), page)
    else
        return itemLines(page)
    end
    if not t or page.kind == "all" or page.kind == "currency" then
        local cells, striped = {}, {}
        for i = 1, #a do
            for _, column in ipairs({ a, b, c, d, e }) do cells[#cells + 1] = column[i] end
            striped[i] = i > 1 and i % 2 == 1
        end
        return title, cells, {}, striped, sums
    end
    return title, {}, {}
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
    local w = cfg.warningBar ~= false and cfg.warningsPage ~= false and Stock.warnings[1]
    if not w then return "" end
    local more = #Stock.warnings - 1
    return ("%s (%s): %s%s"):format(w.text, w.place, directions(me, w), more > 0 and ("   +%d more"):format(more) or "")
end

-- the lines of the warnings page, and the level that colors each
local function warningList(me)
    local list = Stock.warnings
    local keys = cfg.showHideKey
    local note = Stock.hidden > 0 and Stock.hidden .. " hidden.  " or ""
    if not keys or keys == "" then
    elseif Stock.hideable > 0 then note = ("%s%s: hide the %d with a wrong size or a mix"):format(note, keys, Stock.hideable)
    elseif Stock.hidden > 0 then note = note .. keys .. ": show" end
    if #list == 0 then return { "Nothing to report" .. (note ~= "" and "\n\n" .. note or "") }, {} end
    local lines, levels = { me and "YOU ARE FACING " .. me.facing or "" }, {}
    for i = 1, WARNINGS do
        local w = list[i]
        lines[i + 1] = w and ("%s (%s)\n      %s"):format(w.text, w.place, directions(me, w)) or ""
        levels[i + 1] = w and w.level
    end
    lines[WARNINGS + 2] = (#list > WARNINGS and ("and %d more\n"):format(#list - WARNINGS) or "") .. "\n" .. (note ~= "" and note .. "\n" or "") .. cfg.northNote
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

-- the game's own pictures: a bill and a coin from the money gun, and a lock
local pictures = { bills = "Objects/VacuumCleaner/T_Vacuum_MoneyIcon", coins = "Objects/VacuumCleaner/T_Vacuum_CoinIcon",
    lock = "UI/Textures/T_Locked" }
local function picture(kind)
    local path = "/Game/Art/" .. pictures[kind] .. "." .. pictures[kind]:match("[^/]+$")
    local ok, texture = pcall(function()
        local found = StaticFindObject(path)
        if not valid(found) then LoadAsset(path); found = StaticFindObject(path) end
        return found
    end)
    if ok and valid(texture) then return texture end
end

-- a purple lock, not shown yet
local function lock(tree)
    local size, texture = make("SizeBox", tree), picture("lock")
    if texture then
        local image = make("Image", tree)
        image:SetBrushFromTexture(texture, false)
        image:SetColorAndOpacity(LEVEL[5])
        size:SetWidthOverride(18)
        size:SetHeightOverride(18)
        size:SetContent(image)
    else
        local word = label(tree, 11, LEVEL[5])
        word:SetText(FText("LOCKED"))
        size:SetContent(word)
    end
    size:SetVisibility(1)
    return size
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
    head:AddChildToHorizontalBox(p.title)
    p.sums = {}
    for _, kind in ipairs({ "bills", "coins" }) do      -- what the bills and the coins are worth, each with its picture
        local sum = { text = label(tree, 22, BLACK), picture = picture(kind) }
        if sum.picture then
            local image, size = make("Image", tree), make("SizeBox", tree)
            image:SetBrushFromTexture(sum.picture, false)
            image:SetColorAndOpacity(BLACK)
            size:SetWidthOverride(28)
            size:SetHeightOverride(28)
            size:SetContent(image)
            size:SetVisibility(1)
            sum.image = size
            local slot = head:AddChildToHorizontalBox(size)
            slot:SetPadding({ Left = 26, Top = 0, Right = 0, Bottom = 0 })
            slot:SetVerticalAlignment(2)
        end
        head:AddChildToHorizontalBox(sum.text):SetPadding({ Left = 8, Top = 0, Right = 0, Bottom = 0 })
        p.sums[kind] = sum
    end
    fill(head:AddChildToHorizontalBox(label(tree, 22, BLACK)), 1)
    p.hint = label(tree, 15, BLACK, 2)
    head:AddChildToHorizontalBox(p.hint):SetVerticalAlignment(2)
    main:AddChildToVerticalBox(box(tree, GOLD, head, 20, 8, 20, 8))

    local body = make("HorizontalBox", tree)
    fill(main:AddChildToVerticalBox(body), 1)
    -- one table shown at a time: numbers in wide columns, items with long names in smaller text, warnings as lines
    -- a table with a text for each cell, a rule under its headers, and a background for each line
    local function rows(count, headers, points, weights, right, gap, locks)
        if type(headers) == "number" then headers = { headers } end
        local ruled = {}
        for _, n in ipairs(headers) do ruled[n] = true end
        local t = { box = make("VerticalBox", tree), columns = {}, rows = {}, locks = {} }
        for n = 1, count do
            local line = make("HorizontalBox", tree)
            for i, weight in ipairs(weights) do
                local cell = label(tree, points, WHITE, right[i] and 2 or 0)
                t.columns[#t.columns + 1] = cell
                pcall(function() cell:SetClipping(1) end)       -- never into the next column
                local content = cell
                if locks and i == 1 then        -- a lock in front of the name
                    content = make("HorizontalBox", tree)
                    t.locks[n] = lock(tree)
                    local slot = content:AddChildToHorizontalBox(t.locks[n])
                    slot:SetPadding({ Left = 0, Top = 0, Right = 6, Bottom = 0 })
                    slot:SetVerticalAlignment(2)
                    fill(content:AddChildToHorizontalBox(cell), 1)
                end
                local slot = line:AddChildToHorizontalBox(content)
                fill(slot, weight)
                slot:SetPadding({ Left = i == 1 and 6 or i == 3 and gap or 0, Top = 0, Right = right[i] and i < #weights and 0 or 8, Bottom = 0 })
            end
            t.rows[n] = box(tree, BACK, line, 0, 0, 0, 0)
            t.box:AddChildToVerticalBox(t.rows[n])
            if ruled[n] then
                local rule = make("SizeBox", tree)
                rule:SetHeightOverride(2)
                rule:SetContent(box(tree, GRAY, make("HorizontalBox", tree), 0, 0, 0, 0))
                t.box:AddChildToVerticalBox(rule):SetPadding({ Left = 0, Top = 2, Right = 0, Bottom = 3 })
            end
        end
        return t
    end
    local function dimmed(s, justify)
        local o = label(tree, 14, DIM, justify)
        o:SetText(FText(s))
        return o
    end
    local numeric = { false, true, true, true, true }
    p.tables = { numbers = rows(ROWS - 2, 1, 15, { 1.1, 1.25, 1.0, 1.55, 1.15 }, numeric),
        currency = rows(ROWS - 2, 1, 14, { 1.15, 1.1, 1.4, 1.15, 1.55 }, numeric),
        items = { box = make("HorizontalBox", tree), columns = {}, rows = {} } }
    for side = 1, 2 do                              -- two halves, as their lines are striped apart
        local half = rows(ITEM_ROWS, 1, 16, { 2.2, 0.85 }, { false, true })
        local slot = p.tables.items.box:AddChildToHorizontalBox(half.box)
        fill(slot, 1)
        slot:SetPadding({ Left = side == 2 and 12 or 0, Top = 0, Right = side == 1 and 12 or 0, Bottom = 0 })
        for _, cell in ipairs(half.columns) do table.insert(p.tables.items.columns, cell) end
        for _, line in ipairs(half.rows) do table.insert(p.tables.items.rows, line) end
    end
    local lines = { box = make("VerticalBox", tree), columns = {} }
    for i = 1, WARNINGS + 2 do
        lines.columns[i] = label(tree, 15, WHITE)
        lines.box:AddChildToVerticalBox(lines.columns[i])
    end
    p.tables.warnings = lines
    local supplies = { box = make("HorizontalBox", tree), columns = {}, rows = {} }
    local listed = supplyLayout()
    for side, column in ipairs(listed.columns) do
        local weights = listed.small and { 2.15, 0.9 } or { 2.4, 0.9, 1.8 }
        local part = rows(column.lines, column.headers, listed.points, weights, { false, true, false }, 40)
        if listed.small then                        -- half a line between the groups
            for _, n in ipairs(column.gaps) do
                for i = 1, #weights do part.columns[(n - 1) * #weights + i].Font.Size = 7 end
            end
        end
        local slot = supplies.box:AddChildToHorizontalBox(part.box)
        fill(slot, 1)
        if #listed.columns > 1 then slot:SetPadding({ Left = side == 2 and 12 or 0, Top = 0, Right = side == 1 and 12 or 0, Bottom = 0 }) end
        for _, cell in ipairs(part.columns) do table.insert(supplies.columns, cell) end
        for _, line in ipairs(part.rows) do table.insert(supplies.rows, line) end
    end
    p.tables.supplies = supplies
    local quests = rows(QUEST_ROWS, 2, 13, { 2.3, 2.35, 0.95, 1.75 }, {})
    p.tables.quests = quests
    p.tables.offers = rows(OFFER_ROWS, 2, 15, { 2.0, 2.15, 0.7, 1.65, 0.5, 0.6 }, { false, false, false, false, true, true }, nil, true)
    p.tables.offers.box:SetVisibility(1)
    quests.box:SetVisibility(1)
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
    both:AddChildToVerticalBox(quests.box)
    both:AddChildToVerticalBox(p.tables.offers.box)
    p.footer = label(tree, 14, WHITE)
    p.footer:SetAutoWrapText(true)
    both:AddChildToVerticalBox(p.footer):SetPadding({ Left = 0, Top = 8, Right = 0, Bottom = 0 })
    -- gray names and white numbers, with the space between them shared out over the whole width
    p.affected = { box = make("HorizontalBox", tree) }
    for i, name in ipairs(AFFECTED) do
        if i > 1 then fill(p.affected.box:AddChildToHorizontalBox(dimmed("\u{B7}", 1)), 1) end
        p.affected.box:AddChildToHorizontalBox(dimmed(name)):SetPadding({ Left = i == 1 and 6 or 0, Top = 0, Right = 6, Bottom = 0 })
        p.affected[i] = label(tree, 14, WHITE)
        p.affected.box:AddChildToHorizontalBox(p.affected[i]):SetPadding({ Left = 0, Top = 0, Right = i == #AFFECTED and 8 or 0, Bottom = 0 })
    end
    p.affected.box:SetVisibility(1)
    both:AddChildToVerticalBox(p.affected.box):SetPadding({ Left = 0, Top = 8, Right = 0, Bottom = 0 })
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
    p.side = box(tree, SIDE, side, 16, 14, 16, 0)
    fill(body:AddChildToHorizontalBox(p.side), 1)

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
    for kind, sum in pairs(p.sums) do
        local value = view.sums and view.sums[kind] or ""
        if set(p, kind, sum.text, value == "" and "" or sum.image and value or "  " .. value .. " " .. kind) then
            if sum.image then sum.image:SetVisibility(value == "" and 1 or 0) end
            changed = true
        end
    end
    local shown = view.table
    if (p.table or "numbers") ~= shown then
        p.table = shown
        for name, t in pairs(p.tables) do t.box:SetVisibility(name == shown and 0 or 1) end
        p.side:SetVisibility(shown == "offers" and 1 or 0)      -- the quest set for delivery makes room for the offers
        changed = true
    end
    for i, column in ipairs(p.tables[shown].columns) do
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
    end
    for i, row in ipairs(p.tables[shown].rows or {}) do
        local striped = view.striped and view.striped[i] or false
        if (p.last[shown .. "row" .. i] or false) ~= striped then
            p.last[shown .. "row" .. i] = striped
            row:SetBrushColor(striped and STRIPE or BACK)
            changed = true
        end
    end
    for i, icon in ipairs(p.tables[shown].locks or {}) do
        local locked = view.locks and view.locks[i] or false
        if (p.last["lock" .. i] or false) ~= locked then
            p.last["lock" .. i] = locked
            icon:SetVisibility(locked and 0 or 1)
            changed = true
        end
    end
    if set(p, "footer", p.footer, view.footer) then
        p.footer:SetVisibility(view.footer == "" and 1 or 0)
        changed = true
    end
    local affected = view.affected ~= nil
    if (p.last.affected or false) ~= affected then
        p.last.affected = affected
        p.affected.box:SetVisibility(affected and 0 or 1)
        changed = true
    end
    for i, value in ipairs(view.affected or {}) do changed = set(p, "affected" .. i, p.affected[i], value) or changed end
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
    local function id(p) return p.kind .. (p.code or "") .. (p.part or "") end
    if counted and Panel.showing and not Panel.turned then      -- stay on this page when others come or go
        for i, p in ipairs(list) do if id(p) == Panel.showing then Panel.page = i; break end end
    end
    if not counted then list = { { kind = "all", part = 1, parts = 1 } }
    elseif Panel.page > #list then Panel.page = 1 elseif Panel.page < 1 then Panel.page = #list end
    if counted and not Panel.showing then           -- the first page of all
        for i, p in ipairs(list) do if p.kind == Panel.first then Panel.page = i; break end end
    end
    local page = list[counted and Panel.page or 1]
    if counted then Panel.showing, Panel.turned = id(page), false end
    local view = { game = page.kind == "game" }
    if not view.game then
        view.title, view.columns, view.levels, view.striped, view.sums, view.locks = compose(page)
        view.table = Stock.totals and page.kind ~= "all" and page.kind or "numbers"
        view.footer, view.affected = footer(page)
        view.hint = not counted and "" or cfg.previousKey and cfg.previousKey ~= ""
            and ("%s <  %d/%d  > %s"):format(cfg.previousKey, Panel.page, #list, cfg.nextKey) or ("%d/%d  > %s"):format(Panel.page, #list, cfg.nextKey)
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
    Panel.page, Panel.turned = Panel.page + by, true
    nextUpdate = 0
end
-- the key that hides and shows warnings works only on their page
function Panel.hide()
    if Panel.showing ~= "warnings" then return end
    Stock.toggleHidden()
    nextUpdate = 0
end
function Panel.reset() Panel.shown, failed, adopted, nextUpdate, me = {}, {}, nil, 0, nil end
local STARTS = { currencies = "all", warnings = "warnings", activequests = "quests", questoffers = "offers", supplies = "supplies", items = "items", game = "game" }
function Panel.setup(config, logger, stock, quests)
    cfg, log, Stock, Quests = config, logger, stock, quests
    Panel.page, Panel.first = 1, STARTS[tostring(config.startPage):lower()]
    if not Panel.first then log("unknown start page in config.lua: " .. tostring(config.startPage)) end
end
return Panel
