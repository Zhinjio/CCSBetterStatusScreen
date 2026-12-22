-- Counts what is in the warehouse, a little per frame, and keeps one record per object standing in the world.
-- Only objects whose contents changed are counted again; a few unchanged ones are refreshed on every pass.
-- Reads only. Keeps plain numbers between passes; the only game objects kept are the screens, checked before each use.

local BUDGET = 0.002            -- seconds of work per frame
local BIG = 5000                -- a container with more money than this waits until its contents stop changing
local NATIVE = "/Script/CashCleanerSim."
local SCANNER = "/Game/Core/Player/Character/States/BP_CharacterState_Scan.Default__BP_CharacterState_Scan_C"
local MONEY_STATES = "MoneyStates_34_EB14D910427D1C024F039A8011E9BD28"

local Stock = { version = 0, ready = false, moving = false, screens = {}, warnings = {} }
local cfg, log

Stock.SPOOLS = {
    { class = "BP_MoneyTape_C", name = "Bill strap spools", uses = 10 },
    { class = "BP_CoinPaper_C", name = "Coin wrap spools", uses = 40 },
    { class = "BP_ClingWrap_C", name = "Plastic wrap spools", uses = 10 },
}
Stock.PALLETS = {
    { class = "BP_Pallet_C", name = "Empty wood pallets" },
    { class = "BP_PlasticPallet_C", name = "Empty plastic pallets" },
}
local SPOOL, PALLET, CASH = {}, {}, {}
for _, s in ipairs(Stock.SPOOLS) do SPOOL[s.class] = s.uses end
for _, p in ipairs(Stock.PALLETS) do PALLET[p.class] = true end
for _, n in ipairs({ "MoneyBill", "MoneyCoin", "MoneyPile", "MoneyPack", "MoneyPackPile", "MoneyStack", "MoneyBlock",
    "MoneyWrappedBlock", "CoinPile", "CoinBlock", "CoinWrappedBlock", "MoneyCoinStack", "MoneyCoinRoll",
    "MoneyCounterStack", "MoneyCounterStack600", "MoneyCounterStack900" }) do CASH["BP_" .. n .. "_C"] = true end

local ITEMS = { "^BP_Necklace", "^BP_Ring", "^BP_Statue", "^BP_Vase", "ingot_C$", "^BP_ToyCar", "^BP_ToyFigurine", "Gem_C$",
    "Crystal_C$", "Wallet_C$", "^BP_RubberbandBall", "^BP_Lighter", "^BP_Grillz" }
local MACHINES = { "Washer", "Dryer", "Counter", "Sorter", "^BP_Line", "Conveyor", "Pneumatic", "Furnace" }
local BAGS = { "Bag", "Backpack", "Case" }

local function valid(o) return o ~= nil and o:IsValid() end
local function unwrap(v)
    if type(v) == "userdata" then
        local ok, t = pcall(function() return v:type() end)
        if ok and (t == "RemoteUnrealParam" or t == "LocalUnrealParam") then return v:get() end
    end
    return v
end
local function className(o) return o:GetClass():GetFName():ToString() end
local function size(list) return type(list) == "table" and #list or list:GetArrayNum() end
local function guidOf(g) g = unwrap(g); return { A = g.A, B = g.B, C = g.C, D = g.D } end
local function matcher(patterns)
    local known = {}
    return function(class)
        if known[class] == nil then
            known[class] = false
            for _, p in ipairs(patterns) do if class:find(p) then known[class] = true; break end end
        end
        return known[class]
    end
end
-- special items in the order they are listed, like with like; the first group is listed even at zero
Stock.ITEMS = {
    { "BP_NecklaceA_C", "Golden Necklace" }, { "BP_NecklaceB_C", "Pink Diamond Necklace" },
    { "BP_Ring_C", "Dollar Ring Box" }, { "BP_RingEUR_C", "Euro Ring Box" }, { "BP_RingJPY_C", "Yen Ring Box" },
    { "BP_StatueA_C", "Golden Statue" }, { "BP_StatueB_C", "Silver Statue" }, { "BP_Vase_C", "Vase" },
    { "BP_Goldingot_C", "Gold Ingot" }, { "BP_RareGem_C", "Rare Gem" }, { "BP_BrightCrystal_C", "Bright Crystal" },
    { "BP_ToyFigurine_C", "Toy Robot (Moon Warrior)" }, { "BP_ToyFigurineMars_C", "Toy Robot (Mars Warrior)" },
    { "BP_ToyFigurineVenus_C", "Toy Robot (Venus Warrior)" }, { "BP_ToyFigurineJupiter_C", "Toy Robot (Jupiter Warrior)" },
    { "BP_ToyCar_C", "Toy Car" }, { "BP_CryptoWallet_C", "Crypto Wallet" }, { "BP_Lighter_C", "Lighter" },
    { "BP_Grillz_C", "Grillz" }, { "BP_RubberbandBall_C", "Rubber Band Ball" },
}
local isItem, isMachine, isBag = matcher(ITEMS), matcher(MACHINES), matcher(BAGS)

-- where an object stands, used for the warnings: "stock" is storage, "loose" is lying about or in a bag
local function placeOf(class)
    if class == "BP_MoneyWrappedBlock_C" or class == "BP_CoinWrappedBlock_C" then return "stock" end
    if CASH[class] or isBag(class) then return "loose" end
    return isMachine(class) and "machine" or "stock"
end

-- ------------------------------------------------------------------ names shown to the player
local names = {}
for _, item in ipairs(Stock.ITEMS) do names[item[1]] = item[2] end
local function nameFrom(class, object)
    if names[class] then return names[class] end
    local ok, text = pcall(function() return object.ObjectName:ToString() end)
    if not ok or type(text) ~= "string" or text == "" then
        text = class:gsub("^BP_", ""):gsub("_C$", ""):gsub("(%l)(%u)", "%1 %2")
    end
    names[class] = text
    return text
end
function Stock.nameOf(class) return names[class] or class end

-- ------------------------------------------------------------------ services
local services
local function getServices(pawn)
    if services and valid(services.bank) and valid(services.objects) and valid(services.scanner) then return services end
    local lib = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
    local s = {
        bank = lib:GetWorldSubsystem(pawn, StaticFindObject(NATIVE .. "InteractiveObjectBank")),
        objects = lib:GetWorldSubsystem(pawn, StaticFindObject(NATIVE .. "InteractiveObjectSubsystem")),
        utils = StaticFindObject(NATIVE .. "Default__InteractiveObjectUtils"),
        scanner = StaticFindObject(SCANNER),
    }
    for _, k in ipairs({ "bank", "objects", "utils", "scanner" }) do
        if not valid(s[k]) then return nil end
    end
    services = s
    Stock.reset()
    return s
end

-- ------------------------------------------------------------------ one object
local records, pass, nextPass = {}, nil, 0
local problems = {}
local function problem(where, err)
    local key = where .. ": " .. tostring(err)
    if not problems[key] then problems[key] = true; log("problem, " .. key) end
end

local function readMap(map, into)
    local n = 0
    map:ForEach(function(k, v)
        local tag, count = k:get().TagName:ToString(), v:get()
        into[tag] = (into[tag] or 0) + count
        n = n + count
    end)
    return n
end

-- the game's own scanner, on its class default object, so the player's scanner is not touched
local function scanCash(s, obj, rec)
    local scan = s.scanner
    scan:ClearScanResults()
    scan:CollectScanResult(obj)
    rec.billCount = readMap(scan["Denomination to Bill Num"], rec.bills)
    rec.pieces = rec.billCount + readMap(scan.DenominationToCoinNum, rec.coins)
    readMap(scan.ScanResult[MONEY_STATES], rec.states)
    scan:ClearScanResults()
end

-- Money counts as in stock when it is clean and in packs of 100 (or a multiple) of one denomination, coin rolls or
-- plastic wrapped blocks, wherever those are. Everything else, and all money inside machines, is being processed.
local PIECE = { BP_MoneyBill_C = true, BP_MoneyCoin_C = true }
local function isPacked(class, pieces)
    if class:find("Wrapped") or class == "BP_MoneyCoinRoll_C" then return true end
    return class == "BP_MoneyPack_C" and pieces > 0 and pieces % 100 == 0
end

local tagOf = {}
local function denomination(s, st)
    local data = {}
    if not s.utils:FindTypedObjectData_Generic(data, st.Data) then return end
    local tags = unwrap(data.GameplayTags.GameplayTags)
    for i = 1, size(tags) do
        local tag = unwrap(tags[i]).TagName:ToString()
        if tag:find("^Object%.Property%.Denomination%.") then return tag end
    end
end

-- the game's own list of the denominations in a pack, one entry per bill: tag -> bills, how many there are, how many
-- tags, and whether any bill carries a mark (police, FBI or gang; a counterfeit is not a marked bill)
local MARKS = { police_last = true, fbi_last = true, marks_last = true }
local function tally(data)
    local counts, total, kinds, marked = {}, 0, 0, false
    for k, r in pairs(data.Aggregations or {}) do
        local name = unwrap(k):ToString():lower()
        if MARKS[name] then
            local list = unwrap(unwrap(r).OrderedList)
            for i = 1, size(list) do
                if unwrap(list[i]).TagName:ToString() ~= "Object.Property.Mark.Fake" then marked = true end
            end
        elseif name == "denomination" then
            local list = unwrap(unwrap(r).OrderedList)
            total = size(list)
            for i = 1, total do
                local tag = unwrap(list[i]).TagName:ToString()
                if not counts[tag] then counts[tag], kinds = 0, kinds + 1 end
                counts[tag] = counts[tag] + 1
            end
        end
    end
    return counts, total, kinds, marked
end

-- what a container holds is read later, one thing per turn; wrap = it is inside a plastic wrapped block
local function enqueue(list, n, wrap)
    for i = 1, n do pass.queue[#pass.queue + 1] = { id = guidOf(list[i]), wrap = wrap } end
end

local function visitCash(s, rec, st, class, wrap)
    if rec.allLoose then return end
    if PIECE[class] then
        if wrap then return end             -- wrapped money is packed, whatever the wrap is made of
        local tag = denomination(s, st)
        if tag then rec.loose[tag] = (rec.loose[tag] or 0) + 1
        else problem("loose money", "no denomination on " .. class) end
        return
    end
    if class == "BP_MoneyCoinRoll_C" or class == "BP_CoinWrappedBlock_C" then rec.packs = rec.packs + 1; return end
    local data = {}
    if not s.utils:FindTypedObjectData_Composition(data, st.Data) or not data.InnerStates then return end
    local list = unwrap(data.InnerStates)
    local n = size(list)
    if class == "BP_MoneyPack_C" and n > 0 then
        local counts, listed, kinds, marked = tally(data)
        if not isPacked(class, n) then
            local to = wrap and rec.oddWrapped or rec.odd
            to[#to + 1] = n
        elseif listed == n and kinds > 1 then
            if not marked then rec.mixed = rec.mixed + 1 end       -- marked bills nearly always come mixed
        elseif listed == n then rec.packs = rec.packs + 1; return end
        if listed == n then
            for tag, count in pairs(counts) do rec.loose[tag] = (rec.loose[tag] or 0) + count end
            return
        end
        problem("pack", "its list of denominations does not match its bills")     -- read bill by bill instead
    end
    if class == "BP_MoneyWrappedBlock_C" then rec.packs = rec.packs + 1; wrap = true end
    enqueue(list, n, wrap)
end

local function addSpool(rec, class, uses)
    rec.spools[class] = (rec.spools[class] or 0) + math.floor((uses or 0) / SPOOL[class])
end

local function storedState(s, id)
    for _, field in ipairs({ "StoredStates", "SerializedStates", "ReserveStates" }) do
        local ok, st = pcall(function() return unwrap(s.bank[field]:Find(id)) end)
        if ok and st then return st end
    end
end

-- something kept inside a container
local function visitStored(s, rec, id, wrap)
    local st = storedState(s, id)
    if not st or not valid(st.LoadedObjectClass) then return end
    local cls = st.LoadedObjectClass
    local class = cls:GetFName():ToString()
    if CASH[class] then return visitCash(s, rec, st, class, wrap) end
    if SPOOL[class] then
        local data = {}
        if s.utils:FindTypedObjectData_Consumable(data, st.Data) then addSpool(rec, class, unwrap(data.usesLeft)) end
        return
    end
    if isItem(class) then
        if not names[class] then
            local ok, cdo = pcall(function() return cls:GetCDO() end)
            nameFrom(class, ok and cdo or nil)
        end
        rec.items[class] = (rec.items[class] or 0) + 1
        return
    end
    local data = {}
    if s.utils:FindTypedObjectData_Composition(data, st.Data) and data.InnerStates then
        local list = unwrap(data.InnerStates)
        enqueue(list, size(list))
    end
end

-- how much of it needs cleaning; one bill can be both dirty and wet, so this is the largest of the four
local function badCount(states)
    local most = 0
    for _, k in ipairs({ "Dirty", "Wet", "Splatted", "Goo" }) do
        most = math.max(most, states["Object.Modifier." .. k] or 0)
    end
    return most
end
local function setPlace(rec, obj)
    local at = obj:K2_GetActorLocation()
    rec.x, rec.y, rec.z = at.X, at.Y, at.Z
end

-- an object standing in the world
local function visitLive(s, obj, now)
    local class = className(obj)
    if class == "BP_ObjectiveScreen_C" then
        if not obj.bVisual then pass.screens[#pass.screens + 1] = obj end
        return
    end
    if pass.screensOnly or obj.bVisual then return end
    local comp = obj.CompositionComponent
    local inner = valid(comp) and comp.InnerStates or nil
    local n = inner and size(inner) or 0
    local cash = CASH[class] == true
    if n == 0 and not (cash or SPOOL[class] or PALLET[class] or isItem(class)) then return end

    local uses = SPOOL[class] and valid(obj.ConsumableComponent) and obj.ConsumableComponent.usesLeft or 0
    local id = obj.UniqueID
    local key = ("%x:%x:%x:%x"):format(id.A, id.B, id.C, id.D)
    local sig = ("%s:%d:%d"):format(class, n, uses)
    if n > 0 then
        sig = ("%s:%d:%d:%d"):format(sig, comp.AtomicStatesCount, guidOf(inner[1]).A, guidOf(inner[n]).A)
    end
    pass.seen[key] = true
    local old = records[key]
    if old then
        local age = now - old.scanned
        if old.sig == sig then
            old.waiting = nil
            local again = pass.refresh[key] or not old.settled or (old.place == "machine" and n > 0)
                or (old.bad and (old.pieces < BIG or age > 30))
            if not again then
                if old.x then setPlace(old, obj) end       -- it may have been moved, or thrown onto the roof
                return
            end
        else
            pass.changed = pass.changed or old.pieces > 0 or cash
            if old.pieces > BIG and old.waiting ~= sig and age < 30 then old.waiting = sig; return end
        end
    elseif cash then pass.changed = true end

    local rec = { class = class, place = placeOf(class), sig = sig, settled = old ~= nil and old.sig == sig, scanned = now,
        bills = {}, coins = {}, loose = {}, states = {}, items = {}, spools = {}, packs = 0, mixed = 0, odd = {}, oddWrapped = {}, pieces = 0, billCount = 0 }
    if n > 0 or cash then scanCash(s, obj, rec) end
    if SPOOL[class] then addSpool(rec, class, uses) end
    if isItem(class) then nameFrom(class, obj); rec.items[class] = 1 end
    rec.emptyPallet = PALLET[class] and n == 0
    rec.badCount = badCount(rec.states)
    rec.bad = rec.badCount > 0
    if n > 0 or cash then nameFrom(class, obj); setPlace(rec, obj) end
    if rec.bad then rec.badSince = old and old.badSince or now end
    local kinds = 0
    for _, map in ipairs({ rec.bills, rec.coins }) do for _ in pairs(map) do kinds = kinds + 1 end end
    rec.oneKind = kinds == 1
    -- its contents are read next, before any other object; the record counts once they are all read
    pass.pending, pass.pendingKey, pass.queue, pass.head = rec, key, {}, 1
    rec.allLoose = rec.place == "machine" or PIECE[class] or class == "BP_MoneyPile_C" or class == "BP_CoinPile_C"
        or (cash and n == 0 and not isPacked(class, 0))
        or (class == "BP_MoneyPack_C" and not (isPacked(class, n) and kinds == 1))
    local wrap = class == "BP_MoneyWrappedBlock_C"
    local closed = isItem(class) or (cash and not wrap and (rec.allLoose or isPacked(class, n)))
    if not closed then enqueue(inner, n, wrap) end
end

-- ------------------------------------------------------------------ totals
local FIRST = { USD = 1, EUR = 2, GBP = 3, JPY = 4 }
local parsed = {}
local function parse(tag)
    if parsed[tag] == nil then
        parsed[tag] = false
        local code, token = tag:match("^Object%.Property%.Denomination%.(%w+)%.(%w+)$")
        local cents = token and token:match("^[cC](%d+)$")
        local value = cents and tonumber(cents) / 100 or tonumber(token)
        if code and value then parsed[tag] = { code = code, value = value } end
    end
    return parsed[tag]
end

-- money that ended up on the Warehouse roof; anything lower would have fallen to the floor inside
local WAREHOUSE = { x1 = 1250, x2 = 6300, y1 = -1600, y2 = 1300, floor = 10 }
local function onRoof(r)
    return r.x and r.x > WAREHOUSE.x1 and r.x < WAREHOUSE.x2 and r.y > WAREHOUSE.y1 and r.y < WAREHOUSE.y2
        and r.z - WAREHOUSE.floor > cfg.roofHeight
end

local function total(now)
    local t = { currencies = {}, list = {}, items = {}, spools = {}, pallets = {}, processing = 0 }
    local function money(map, coin, r)
        for tag, n in pairs(map) do
            local d = parse(tag)
            if d and n > 0 then
                local c = t.currencies[d.code]
                if not c then
                    c = { code = d.code, value = 0, stock = 0, rows = {}, byKey = {} }
                    t.currencies[d.code] = c
                    t.list[#t.list + 1] = c
                end
                local key = (coin and "c" or "b") .. d.value
                local row = c.byKey[key]
                if not row then
                    row = { coin = coin, value = d.value, count = 0, stock = 0 }
                    c.byKey[key] = row
                    c.rows[#c.rows + 1] = row
                end
                local packed = r.allLoose and 0 or math.max(0, n - (r.loose[tag] or 0))
                -- the game does not say which packs in a container are dirty, only how many bills: with one
                -- denomination that is enough, with several the whole container waits for cleaning
                if r.bad then packed = r.oneKind and math.max(0, packed - r.badCount) or 0 end
                row.count, c.value = row.count + n, c.value + n * d.value
                row.stock, c.stock = row.stock + packed, c.stock + packed * d.value
            end
        end
    end
    local warnings = {}                     -- level 1: wrong count or on the roof, 2: needs cleaning, 3: mixed pack
    local limit, roof = cfg.contaminationMinutes * 60, nil
    local on = setmetatable({}, { __index = function(_, k) return (cfg.warnings or {})[k] ~= false end })
    for _, r in pairs(records) do
        local stock = r.place == "stock"
        money(r.bills, false, r)
        money(r.coins, true, r)
        for k, n in pairs(r.items) do t.items[k] = (t.items[k] or 0) + n end
        for k, n in pairs(r.spools) do t.spools[k] = (t.spools[k] or 0) + n end
        if r.emptyPallet then t.pallets[r.class] = (t.pallets[r.class] or 0) + 1 end
        r.warned = false
        local function warn(level, what)
            r.warned = true
            warnings[#warnings + 1] = { level = level, text = what, place = names[r.class] or r.class,
                x = r.x, y = r.y, z = r.z, stock = stock }
        end
        local function odd(sizes, where)
            if #sizes == 1 then warn(1, ("a pack of %d%s"):format(sizes[1], where))
            elseif #sizes > 1 then warn(1, ("%d packs that are not 100%s"):format(#sizes, where)) end
        end
        if on.roof and (next(r.bills) or next(r.coins)) and onRoof(r) then      -- one warning for all of it
            if roof then
                roof.count = roof.count + 1
                roof.place = roof.count .. " things"
            else
                warn(1, "money on the Warehouse roof")
                roof = warnings[#warnings]
                roof.count = 1
            end
        end
        if on.shortInWrap and r.place ~= "machine" then odd(r.oddWrapped, " inside a wrap") end
        if stock and r.packs > 0 then       -- storage that holds full packs should hold nothing else
            if on.shortPack then odd(r.odd, "") end
            if on.mixedPack and r.mixed > 0 then warn(3, r.mixed .. (r.mixed == 1 and " mixed pack" or " mixed packs")) end
        end
        if r.bad and r.place ~= "machine" then
            local function has(k) return r.states["Object.Modifier." .. k] or 0 end
            local stained, goo, wet, dirty = has("Splatted"), has("Goo"), has("Wet"), has("Dirty")
            local mixedWet, mixedDirt = wet > 0 and wet < r.billCount, dirty > 0 and dirty < r.billCount
            local late = now - r.badSince >= limit
            local what = {}
            if on.stained and stained > 0 then what[#what + 1] = stained .. " stained" end
            if on.goo and goo > 0 then what[#what + 1] = goo .. " goo'd" end
            if on.wet and wet > 0 and (late or (stock and mixedWet)) then what[#what + 1] = wet .. " wet" end
            if on.dirty and mixedDirt and (late or stock) then what[#what + 1] = dirty .. " dirty mixed with clean" end
            if #what > 0 then warn(2, table.concat(what, ", ")) end
        end
    end
    table.sort(t.list, function(a, b)
        local x, y = FIRST[a.code] or 9, FIRST[b.code] or 9
        if x ~= y then return x < y end
        return a.code < b.code
    end)
    for _, c in ipairs(t.list) do
        table.sort(c.rows, function(a, b)
            if a.coin ~= b.coin then return b.coin end
            return a.value > b.value
        end)
    end
    table.sort(warnings, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        if a.stock ~= b.stock then return a.stock end
        return a.x + a.y < b.x + b.y
    end)
    Stock.totals, Stock.warnings = t, warnings
end

-- ------------------------------------------------------------------ currency signs, from the game's own table (added
-- currencies put theirs in it)
Stock.signs = {}
local function readSigns(pawn)
    local lib = StaticFindObject("/Game/Core/Objects/System/FL_InteractiveObject.Default__FL_InteractiveObject_C")
    if not valid(lib) then return end
    local out = {}
    lib:GetCurrencies(pawn, out)
    for k, v in pairs(out.Currencies or {}) do
        local code = unwrap(k).TagName:ToString():match("%.(%w+)$")
        v = unwrap(v)
        local sign = type(v) == "string" and v or v:ToString()
        if code and sign ~= "" then Stock.signs[code] = sign end
    end
end

-- ------------------------------------------------------------------ passes
function Stock.reset()
    records, pass, nextPass = {}, nil, os.clock() + 3
    Stock.ready, Stock.totals, Stock.warnings, Stock.screens, Stock.moving = false, nil, {}, {}, false
end

local function begin()
    local refresh, oldest = {}, {}
    for key, r in pairs(records) do oldest[#oldest + 1] = { key, r.scanned } end
    table.sort(oldest, function(a, b) return a[2] < b[2] end)
    for i = 1, math.min(3, #oldest) do refresh[oldest[i][1]] = true end
    pass = { i = 1, seen = {}, screens = {}, queue = {}, head = 1, refresh = refresh, started = os.clock(),
        screensOnly = #Stock.screens == 0 }
end

local lastChange = -100
local function finish(now)
    local p = pass
    pass = nil
    nextPass = now + cfg.secondsBetweenCounts
    Stock.screens = p.screens
    if p.screensOnly then
        if #p.screens > 0 then nextPass = now end
        return
    end
    for key, r in pairs(records) do
        if not p.seen[key] then
            if r.pieces > 0 then p.changed = true end
            records[key] = nil
        end
    end
    if p.changed then lastChange = now end
    Stock.moving = Stock.ready and now - lastChange < 12
    total(now)
    if not Stock.ready then
        log(("first count done in %.1f s, %d objects with something to count"):format(now - p.started, #p.screens + (function()
            local n = 0; for _ in pairs(records) do n = n + 1 end; return n end)()))
    end
    Stock.ready = true
    Stock.version = Stock.version + 1
end

function Stock.step(pawn)
    local t = os.clock()
    if not pass and t < nextPass then return end
    local s = getServices(pawn)
    if not s then nextPass = t + 2; return end
    if not pass then
        if t < nextPass then return end
        begin()
    end
    local list = s.objects.ObjectsList
    local count = size(list)
    repeat
        if pass.pending then
            if pass.head <= #pass.queue then
                local entry = pass.queue[pass.head]
                pass.queue[pass.head] = false
                pass.head = pass.head + 1
                local ok, err = pcall(visitStored, s, pass.pending, entry.id, entry.wrap)
                if not ok then problem("stored item", err) end
            else
                records[pass.pendingKey] = pass.pending
                pass.pending = nil
            end
        elseif pass.i <= count then
            local obj = list[pass.i]
            pass.i = pass.i + 1
            if valid(obj) then
                local ok, err = pcall(visitLive, s, obj, t)
                if not ok then problem("object", err) end
            end
        else
            finish(os.clock())
            if Stock.totals and not Stock.signsRead then
                Stock.signsRead = true
                local ok, err = pcall(readSigns, pawn)
                if not ok then problem("currency signs", err) end
            end
            return
        end
    until os.clock() - t >= BUDGET
end

function Stock.setup(config, logger) cfg, log = config, logger end
function Stock.debug() return records end
return Stock
