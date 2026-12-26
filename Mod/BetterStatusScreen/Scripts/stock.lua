-- Counts what is in the warehouse, a little per frame, and keeps one record per object standing in the world.
-- Only objects whose contents changed are counted again; a few unchanged ones are refreshed on every pass.
-- Reads only. Keeps plain numbers between passes; the only game objects kept are the screens, checked before each use.

local BUDGET = 0.002            -- seconds of work per frame
local BIG = 5000                -- a container with more money than this waits until its contents stop changing
local NATIVE = "/Script/CashCleanerSim."
local SCANNER = "/Game/Core/Player/Character/States/BP_CharacterState_Scan.Default__BP_CharacterState_Scan_C"
local MONEY_STATES = "MoneyStates_34_EB14D910427D1C024F039A8011E9BD28"

local Stock = { version = 0, ready = false, moving = false, screens = {}, warnings = {}, hideable = 0, hidden = 0 }
local cfg, log

-- what the supplies page can list; key is the name in config.lua, side the column when containers are listed
Stock.SUPPLIES = {
    { title = "SPOOLS", side = 1,
        { key = "billStraps", name = "Bill straps", spool = "BP_MoneyTape_C", uses = 10 },
        { key = "coinWrap", name = "Coin wrap", spool = "BP_CoinPaper_C", uses = 40 },
        { key = "plasticWrap", name = "Plastic wrap", spool = "BP_ClingWrap_C", uses = 10 } },
    { title = "PALLETS", side = 2,
        { key = "woodPallets", name = "Wood pallets", "BP_Pallet_C" },
        { key = "plasticPallets", name = "Plastic pallets", "BP_PlasticPallet_C" } },
    { title = "CONTAINERS", side = 1, extra = true,
        { key = "cardboardS", name = "Cardboard S", "BP_SmallBox_C" },
        { key = "cardboardM", name = "Cardboard M", "BP_Stash_C" },
        { key = "cardboardL", name = "Cardboard L", "BP_LargeBox_C" },
        { key = "cardboardXXL", name = "Cardboard XXL", "BP_XXLBox_C" },
        { key = "giftBoxCubic", name = "Gift box, cubic", "BP_GiftBox_Cube_C" },
        { key = "giftBoxFlat", name = "Gift box, flat", "BP_GiftBox_Flat_C" },
        { key = "shippingCrate", name = "Shipping crate", "BP_WoodenCrate_C" },
        { key = "barrelL", name = "Barrel L", "BP_Barrel_L_C" },
        { key = "barrelXXL", name = "Barrel XXL", "BP_Barrel_XXL_C" } },
    { title = "BAGS & CASES", side = 2, extra = true,
        { key = "backpack", name = "Backpack", "BP_Backpack_C" },
        { key = "teddyBackpack", name = "Teddy backpack", "BP_BearBag_C" },
        { key = "foodDeliveryBag", name = "Food delivery bag", "BP_DeliveryBag_C" },
        { key = "sportsBag", name = "Sports bag", "BP_MoneyBag_C" },
        { key = "bitterRunBag", name = "Bitter Run bag", "BP_TravelBagRegular_C" },
        { key = "mochaHaulBag", name = "Mocha Haul bag", "BP_TravelBagBig_C" },
        { key = "luxuryBag", name = "Luxury bag", "BP_LadyBag_C" },
        { key = "bankBag", name = "Bank bag", "BP_BankBag_C" },
        { key = "smallCase", name = "Small case", "BP_Case_C" },
        { key = "aluminumCase", name = "Aluminum case", "BP_AluminiumCase_C" },
        { key = "suitcase", name = "Suitcase", "BP_Suitcase_C" },
        { key = "vintageCase", name = "Vintage leather case", "BP_VintageCase_C" } },
}
local SPOOL, EMPTY, CASH = {}, {}, {}       -- EMPTY: the pallets and containers that the page lists
-- fewer than this is low; 0 leaves it off the page
function Stock.limitOf(supply) return cfg.suppliesPage ~= false and tonumber((cfg.supplies or {})[supply.key]) or 0 end
local function readSupplies()
    for _, group in ipairs(Stock.SUPPLIES) do
        for _, supply in ipairs(group) do
            if supply.spool then SPOOL[supply.spool] = supply.uses
            elseif Stock.limitOf(supply) > 0 then for _, class in ipairs(supply) do EMPTY[class] = true end end
        end
    end
end
-- how many there are of a supply
function Stock.supplyOf(supply)
    if supply.spool then return Stock.totals.spools[supply.spool] or 0 end
    local n = 0
    for _, class in ipairs(supply) do n = n + (Stock.totals.empties[class] or 0) end
    return n
end
for _, n in ipairs({ "MoneyBill", "MoneyCoin", "MoneyPile", "MoneyPack", "MoneyPackPile", "MoneyStack", "MoneyBlock",
    "MoneyWrappedBlock", "CoinPile", "CoinBlock", "CoinWrappedBlock", "MoneyCoinStack", "MoneyCoinRoll",
    "MoneyCounterStack", "MoneyCounterStack600", "MoneyCounterStack900" }) do CASH["BP_" .. n .. "_C"] = true end

local ITEMS = { "^BP_Necklace", "^BP_Ring", "^BP_Statue", "^BP_Vase", "ingot_C$", "^BP_ToyCar", "^BP_ToyFigurine", "Gem_C$",
    "Crystal_C$", "Wallet_C$", "^BP_RubberbandBall", "^BP_Lighter", "^BP_Grillz" }
local MACHINES = { "Washer", "Dryer", "Counter", "Sorter", "^BP_Line", "Conveyor", "Pneumatic", "Furnace" }
local BELTS = { "^BP_Line", "Conveyor" }      -- machines that money lies on, instead of in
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
-- UE4SS 3.0.1 never lets go of a table that receives results from the game, so a new one for each call fills the memory.
-- These are used again and again instead; what is in one lasts until the next call with the same name.
local tables = {}
local function emptied(name)
    local t = tables[name]
    if not t then t = {}; tables[name] = t end
    for k in pairs(t) do t[k] = nil end
    return t
end
Stock.emptied = emptied

-- ------------------------------------------------------------------ warnings the player has hidden
-- A wrong size or a mix can be meant that way. A hidden warning is kept as the object's ID, which the game saves, and what
-- was wrong, so any change brings it back. The file is with the game's saves, where an update of the mod leaves it alone.
local hidden, found = {}, {}
local folder = os.getenv("LOCALAPPDATA")
local hiddenFile = folder and folder .. "/CashCleanerSimulator/Saved/BetterStatusScreen-hidden.txt"
local function readHidden()
    local file = hiddenFile and io.open(hiddenFile, "r")
    if not file then return end
    for line in file:lines() do
        line = line:gsub("%s+$", "")
        if line ~= "" then hidden[line] = true end
    end
    file:close()
end
local function saveHidden()
    local file, err
    if hiddenFile then file, err = io.open(hiddenFile, "w") end
    if not file then log("hidden warnings are kept only until the game closes: " .. tostring(err)); return end
    local list = {}
    for line in pairs(hidden) do list[#list + 1] = line end
    table.sort(list)
    for _, line in ipairs(list) do file:write(line, "\n") end
    file:close()
end
local function listed(sizes)
    local list = { table.unpack(sizes) }
    table.sort(list)
    return table.concat(list, ",")
end
-- which warnings show, and how many could be hidden or are
local function sift(warnings)
    found = warnings
    local shown = {}
    Stock.hideable, Stock.hidden = 0, 0
    for _, w in ipairs(warnings) do
        if w.hide and hidden[w.hide] and cfg.warningsPage ~= false then Stock.hidden = Stock.hidden + 1
        else
            shown[#shown + 1] = w
            if w.hide then Stock.hideable = Stock.hideable + 1 end
        end
    end
    Stock.warnings = shown
end
-- one key for both: hides what can be hidden, and shows it all again when nothing is left to hide
function Stock.toggleHidden()
    local hide = Stock.hideable > 0
    if not hide and Stock.hidden == 0 then return end
    for _, w in ipairs(found) do if w.hide then hidden[w.hide] = hide or nil end end
    saveHidden()
    sift(found)
end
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
local isItem, isMachine, isBag, isBelt = matcher(ITEMS), matcher(MACHINES), matcher(BAGS), matcher(BELTS)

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
function Stock.isItem(class) return isItem(class) end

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
local load = {}                 -- how the loading of the save goes, until the first count is done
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

-- Money that is dirty, wet, stained or goo'd is queued, with all bills that share its container, except in a machine. Clean money counts as in stock
-- when it is in packs of exactly 100 of one denomination, coin rolls, or plastic wraps of 30 such packs or 10 such rolls. All other clean
-- money, and everything inside machines, is being processed.
local PIECE = { BP_MoneyBill_C = true, BP_MoneyCoin_C = true }
local function isPacked(class, pieces)
    if class:find("Wrapped") or class == "BP_MoneyCoinRoll_C" then return true end
    return class == "BP_MoneyPack_C" and pieces == 100
end

-- the denomination of one bill or coin, and "marked" (police, FBI, gang), "fake" or nil
local function pieceTags(s, st)
    local data = emptied("tags")
    if not s.utils:FindTypedObjectData_Generic(data, st.Data) then return end
    local tags, denomination, special = unwrap(data.GameplayTags.GameplayTags), nil, nil
    for i = 1, size(tags) do
        local tag = unwrap(tags[i]).TagName:ToString()
        if tag:find("^Object%.Property%.Denomination%.") then denomination = denomination or tag
        elseif tag == "Object.Property.Mark.Fake" then special = special or "fake"
        elseif tag:find("^Object%.Property%.Mark%.") then special = "marked" end
    end
    return denomination, special
end

-- the game's own list of the denominations in a pack, one entry per bill: tag -> bills, how many there are, how many
-- tags, whether any bill carries a mark (police, FBI or gang; a counterfeit is not a marked bill), and whether any is
-- marked or counterfeit. The game's summaries only say that there are such bills, not how many.
local MARKS = { police_last = true, fbi_last = true, marks_last = true, fake_last = true }
local function tally(data)
    local counts, total, kinds, marked, special = {}, 0, 0, false, false
    for k, r in pairs(data.Aggregations or {}) do
        local name = unwrap(k):ToString():lower()
        if MARKS[name] then
            local list = unwrap(unwrap(r).OrderedList)
            for i = 1, size(list) do
                local tag = unwrap(list[i]).TagName:ToString()
                if tag:find("^Object%.Property%.Mark%.") then
                    special = true
                    if tag ~= "Object.Property.Mark.Fake" then marked = true end
                end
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
    return counts, total, kinds, marked, special
end

-- Marked and counterfeit bills are not usable money: rec.special counts them by denomination, to be left out of every
-- total; rec.specialPacked are those of them that would otherwise count as in stock, rec.marked those that are marked. They can only be told apart bill
-- by bill, so the result for a pack, pile or machine is remembered for as long as its contents stay the same.
local remembered = {}
local function addSpecial(rec, tag, packed, n, marked, wrap)
    if packed and wrap then wrap.special[tag] = (wrap.special[tag] or 0) + n end
    rec.marked[tag] = (rec.marked[tag] or 0) + marked
    rec.special[tag] = (rec.special[tag] or 0) + n
    if packed then rec.specialPacked[tag] = (rec.specialPacked[tag] or 0) + n end
end
local function keyOf(id) return ("%x:%x:%x:%x"):format(id.A, id.B, id.C, id.D) end
local function findSpecial(rec, key, sig, list, n, packed, wrap)
    local old = remembered[key]
    if old and old.sig == sig then
        old.used = os.clock()
        for tag, count in pairs(old.counts) do addSpecial(rec, tag, packed, count, old.marked[tag] or 0, wrap) end
        return
    end
    local group = { key = key, sig = sig, left = n, counts = {}, marked = {}, packed = packed, wrap = wrap }
    for i = 1, n do pass.queue[#pass.queue + 1] = { id = guidOf(list[i]), group = group } end
end

-- A plastic wrap counts as in stock when it is 30 packs of 100, or 10 coin rolls, of one denomination. That is known once
-- all of it is read.
local WRAP, COIN_WRAP = 3000, 10
local function newWrap(rec, coins)
    local wrap = { coins = coins, rolls = 0, singles = 0, counts = {}, total = 0, special = {} }
    rec.wraps[#rec.wraps + 1] = wrap
    return wrap
end
local function addWrapped(wrap, tag, n)
    wrap.counts[tag] = (wrap.counts[tag] or 0) + n
    wrap.total = wrap.total + n
end
-- what a wrong pack or wrap holds, kept beside its size: a denomination, "mixed", or false when the game does not tell
local function wrong(rec, list, count, counts)
    list[#list + 1] = count
    local held = rec.held[list] or {}
    rec.held[list] = held
    held[#held + 1] = next(counts) and (next(counts, (next(counts))) and "mixed" or next(counts)) or false
end
local function closeWraps(rec)
    for _, wrap in ipairs(rec.wraps) do
        local kinds = 0
        for _ in pairs(wrap.counts) do kinds = kinds + 1 end
        local right = wrap.total == WRAP and not wrap.odd
        if wrap.coins then right = wrap.rolls == COIN_WRAP and wrap.singles == 0 or wrap.rolls == 0 end    -- 0: only coins listed
        local full = right and kinds == 1
        local to = not full and rec.loose or wrap.coins and rec.coinBlocks or rec.blocks
        for tag, n in pairs(wrap.counts) do to[tag] = (to[tag] or 0) + n end
        if not full then
            for tag, n in pairs(wrap.special) do rec.specialPacked[tag] = rec.specialPacked[tag] - n end
            if wrap.coins then
                if not right then wrong(rec, rec.wrongCoinWraps, wrap.rolls, wrap.counts) end
            elseif wrap.total > 0 and wrap.total ~= WRAP and not wrap.odd then wrong(rec, rec.wrongWraps, wrap.total, wrap.counts) end
            if kinds > 1 and not wrap.marked then rec.mixedWraps = rec.mixedWraps + 1 end
        end
    end
    rec.wraps = {}
end

-- what a container holds is read later, one thing per turn; wrap = the plastic wrap it is in
local function enqueue(list, n, wrap)
    for i = 1, n do pass.queue[#pass.queue + 1] = { id = guidOf(list[i]), wrap = wrap } end
end

local function storedState(s, id)
    for _, field in ipairs({ "StoredStates", "SerializedStates", "ReserveStates" }) do
        local ok, st = pcall(function() return unwrap(s.bank[field]:Find(id)) end)
        if ok and st then return st end
    end
end

local function visitCash(s, rec, st, class, wrap, id, group)
    if PIECE[class] then
        local counted = rec.allLoose or wrap or group ~= nil        -- wrapped money is packed, whatever the wrap is made of
        if counted and class == "BP_MoneyCoin_C" and not (wrap and wrap.coins) then return end    -- coins are never marked
        local tag, special = pieceTags(s, st)
        if not tag then return problem("loose money", "no denomination on " .. class) end
        if not counted then rec.loose[tag] = (rec.loose[tag] or 0) + 1 end
        if wrap then
            addWrapped(wrap, tag, 1)
            wrap.singles = wrap.singles + 1
            wrap.marked = wrap.marked or special == "marked"
        end
        if special then
            local packed = wrap or (group and group.packed) or false
            local marked = special == "marked" and 1 or 0
            addSpecial(rec, tag, packed and not rec.allLoose, 1, marked, wrap or group and group.wrap)
            if group then
                group.counts[tag] = (group.counts[tag] or 0) + 1
                group.marked[tag] = (group.marked[tag] or 0) + marked
            end
        end
        return
    end
    if group then group.failed = true end       -- a pile of packs: each pack is remembered by itself
    local data = emptied("cash")
    if class == "BP_MoneyCoinRoll_C" or class == "BP_CoinWrappedBlock_C" then
        rec.packs = rec.packs + 1
        if rec.allLoose or not s.utils:FindTypedObjectData_Composition(data, st.Data) or not data.InnerStates then return end
        local list = unwrap(data.InnerStates)
        local n = size(list)
        if class == "BP_CoinWrappedBlock_C" then return enqueue(list, n, newWrap(rec, true)) end
        local coin = n > 0 and storedState(s, guidOf(list[1]))
        local tag = coin and pieceTags(s, coin)         -- a roll holds one denomination
        if wrap then
            wrap.rolls = wrap.rolls + 1
            if tag then addWrapped(wrap, tag, n) end
        elseif tag then rec.rolls[tag] = (rec.rolls[tag] or 0) + n end
        return
    end
    if not s.utils:FindTypedObjectData_Composition(data, st.Data) or not data.InnerStates then return end
    local list = unwrap(data.InnerStates)
    local n = size(list)
    if class == "BP_MoneyPack_C" and n > 0 then
        local counts, listed, kinds, marked, special = tally(data)
        if special and listed == n then
            findSpecial(rec, keyOf(id), n, list, n, not rec.allLoose and (wrap or isPacked(class, n) and kinds == 1), wrap)
        end
        if rec.allLoose then
            if listed ~= n then enqueue(list, n) end
            return
        end
        if not isPacked(class, n) then
            wrong(rec, wrap and rec.oddWrapped or rec.odd, n, listed == n and counts or {})
            if wrap then wrap.odd = true end
        elseif listed == n and kinds > 1 then
            if wrap then wrap.marked = wrap.marked or marked
            elseif not marked then rec.mixed = rec.mixed + 1 end       -- marked bills nearly always come mixed
        elseif listed == n then
            rec.packs = rec.packs + 1
            if wrap then for tag, count in pairs(counts) do addWrapped(wrap, tag, count) end end
            return
        end
        if listed == n then
            for tag, count in pairs(counts) do
                if wrap then addWrapped(wrap, tag, count) else rec.loose[tag] = (rec.loose[tag] or 0) + count end
            end
            return
        end
        problem("pack", "its list of denominations does not match its bills")     -- read bill by bill instead
    end
    if class == "BP_MoneyWrappedBlock_C" then rec.packs = rec.packs + 1; wrap = not rec.allLoose and newWrap(rec) or nil end
    enqueue(list, n, wrap)
end

local function addSpool(rec, class, uses)
    rec.spools[class] = (rec.spools[class] or 0) + math.floor((uses or 0) / SPOOL[class])
end

-- something kept inside a container
local function visitStored(s, rec, id, wrap, group)
    local st = storedState(s, id)
    if not st or not valid(st.LoadedObjectClass) then return end
    local cls = st.LoadedObjectClass
    local class = cls:GetFName():ToString()
    if CASH[class] then return visitCash(s, rec, st, class, wrap, id, group) end
    if SPOOL[class] then
        local data = emptied("stored")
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
    local data, n = emptied("stored"), 0
    if s.utils:FindTypedObjectData_Composition(data, st.Data) and data.InnerStates then
        local list = unwrap(data.InnerStates)
        n = size(list)
        enqueue(list, n)
    end
    if n == 0 and EMPTY[class] then rec.empties[class] = (rec.empties[class] or 0) + 1 end      -- an empty bag on a pallet
end

-- how much of it needs cleaning; one bill can be both dirty and wet, so this is the largest of the four
local function badCount(states)
    local most = 0
    for _, k in ipairs({ "Dirty", "Wet", "Splatted", "Goo" }) do
        most = math.max(most, states["Object.Modifier." .. k] or 0)
    end
    return most
end
-- a container whose bills are all bad in the same way: a delivery that waits to be processed
local function allBad(rec)
    if not rec.bad or CASH[rec.class] then return false end
    for _, k in ipairs({ "Dirty", "Wet", "Splatted", "Goo" }) do
        local n = rec.states["Object.Modifier." .. k] or 0
        if n > 0 and n < rec.billCount then return false end
    end
    return true
end
local function setPlace(rec, obj)
    local at = obj:K2_GetActorLocation()
    rec.x, rec.y, rec.z = at.X, at.Y, at.Z
end

-- where a belt is: loose money lying on one is being processed
local function addBelt(obj)
    local ok, err = pcall(function()
        local at, half = emptied("center"), emptied("half")
        obj:GetActorBounds(true, at, half, false)
        pass.belts[#pass.belts + 1] = { x = at.X, y = at.Y, z = at.Z,
            dx = math.min(half.X, 300) + 5, dy = math.min(half.Y, 300) + 5, dz = math.min(half.Z, 150) + 40 }
    end)
    if not ok then problem("belt", err) end
end
local function onBelt(belts, r)
    if not CASH[r.class] or not r.x then return false end
    for _, b in ipairs(belts) do
        if math.abs(r.x - b.x) <= b.dx and math.abs(r.y - b.y) <= b.dy and math.abs(r.z - b.z) <= b.dz then return true end
    end
    return false
end

-- an object standing in the world
local function visitLive(s, obj, now)
    local class = className(obj)
    if class == "BP_ObjectiveScreen_C" then
        if not obj.bVisual then pass.screens[#pass.screens + 1] = obj end
        return
    end
    if pass.screensOnly or obj.bVisual then return end
    if isBelt(class) then addBelt(obj) end
    local comp = obj.CompositionComponent
    local inner = valid(comp) and comp.InnerStates or nil
    local n = inner and size(inner) or 0
    local cash = CASH[class] == true
    if n == 0 and not (cash or SPOOL[class] or EMPTY[class] or isItem(class)) then return end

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
        bills = {}, coins = {}, loose = {}, special = {}, specialPacked = {}, marked = {}, blocks = {}, rolls = {}, coinBlocks = {}, wraps = {}, wrongWraps = {}, wrongCoinWraps = {}, mixedWraps = 0, states = {}, items = {}, spools = {}, empties = {}, held = {}, packs = 0, mixed = 0, odd = {}, oddWrapped = {}, pieces = 0, billCount = 0 }
    if n > 0 or cash then scanCash(s, obj, rec) end
    if SPOOL[class] then addSpool(rec, class, uses) end
    if isItem(class) then nameFrom(class, obj); rec.items[class] = 1 end
    if EMPTY[class] and n == 0 then rec.empties[class] = 1 end
    rec.badCount = badCount(rec.states)
    rec.bad = rec.badCount > 0
    if n > 0 or cash then nameFrom(class, obj); setPlace(rec, obj) end
    rec.spoiled = rec.bad and old and (old.spoiled or (old.billCount > 0 and not allBad(old)))   -- was clean, or partly
    local kinds = 0
    for _, map in ipairs({ rec.bills, rec.coins }) do for _ in pairs(map) do kinds = kinds + 1 end end
    rec.oneKind = kinds == 1
    -- its contents are read next, before any other object; the record counts once they are all read
    pass.pending, pass.pendingKey, pass.queue, pass.head = rec, key, {}, 1
    rec.allLoose = rec.place == "machine" or PIECE[class] or class == "BP_MoneyPile_C" or class == "BP_CoinPile_C"
        or (cash and n == 0 and not isPacked(class, 0))
        or (class == "BP_MoneyPack_C" and not (isPacked(class, n) and kinds == 1))
    local wrap = class == "BP_MoneyWrappedBlock_C" or class == "BP_CoinWrappedBlock_C"
    local closed = isItem(class) or (cash and not wrap and (rec.allLoose or isPacked(class, n)))
    if class == "BP_MoneyCoinRoll_C" then rec.rolls = rec.coins end
    if not closed then enqueue(inner, n, wrap and newWrap(rec, class == "BP_CoinWrappedBlock_C") or nil)
    elseif PIECE[class] then
        if class == "BP_MoneyBill_C" then
            local tags = obj.GameplayTags
            local marked, fake = false, false
            for k, count in pairs(rec.states) do
                if count > 0 and k == "Object.Property.Mark.Fake" then fake = true
                elseif count > 0 and k:find("^Object%.Property%.Mark%.") then marked = true end
            end
            if not marked and not fake and valid(tags) then
                fake = tags:HasTag({ TagName = FName("Object.Property.Mark.Fake") }, true) == true
            end
            if marked or fake then
                for tag, count in pairs(rec.bills) do addSpecial(rec, tag, false, count, marked and count or 0) end
            end
        end
    elseif cash and next(rec.bills) then findSpecial(rec, "live " .. key, sig, inner, n, not rec.allLoose) end
end

-- the game's scan counts the marked bills (not the counterfeits): a check on what was found bill by bill
local function checkMarked(rec)
    local marked, found = 0, 0
    for k, n in pairs(rec.states) do
        if k:find("^Object%.Property%.Mark%.") and k ~= "Object.Property.Mark.Fake" then marked = math.max(marked, n) end
    end
    for _, n in pairs(rec.marked) do found = found + n end
    if found < marked then problem("marked bills", ("%s: found %d of at least %d"):format(rec.class, found, marked)) end
end

-- a currency as shown: DKK_1997 is DKK, or DKK 1997 when the game has more than one series of it
local series = {}
function Stock.nameOf(code)
    local base = code:match("^[^_]+")
    return base and (series[base] or 0) > 1 and (code:gsub("_", " ")) or base or code
end

-- ------------------------------------------------------------------ totals
local FIRST = { USD = 1, EUR = 2, GBP = 3, JPY = 4 }
local parsed = {}
local function parse(tag)
    if parsed[tag] == nil then
        parsed[tag] = false
        -- a currency can have a series in its tag (NOK_1990), and a bill a variant that is worth the same (100_B)
        local code, token = tag:match("^Object%.Property%.Denomination%.([%w_]+)%.(%w+)[%w_]*$")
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
        and r.z - WAREHOUSE.floor > (cfg.warnings.roofHeight or 1150)
end

local function round(n) return math.floor(n + 0.5) end

-- "USD 20s", which is quicker to find on sorted pallets than a direction
local function kindOf(tag)
    local d = parse(tag)
    if not d then return nil end
    local face = d.value % 1 == 0 and ("%.0f"):format(d.value):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "") or ("%.2f"):format(d.value)
    return Stock.nameOf(d.code) .. " " .. face .. "s"
end
-- the denominations of the wrong packs or wraps in this list; one = the words for a single one whose bills are unknown
local function heldIn(rec, list, one, before)
    local held, names, seen = rec.held[list] or {}, {}, {}
    for _, tag in ipairs(held) do
        local name = tag == "mixed" and "mixed" or tag and kindOf(tag)
        if name and not seen[name] then seen[name] = true; names[#names + 1] = name end
    end
    if one then
        if held[1] == "mixed" then return one .. " mixed" end
        return names[1] and (before or "") .. " " .. names[1] or one
    end
    if #names == 0 then return "" end
    table.sort(names)
    return ": " .. table.concat(names, ", ", 1, math.min(2, #names)) .. (#names > 2 and (" +%d"):format(#names - 2) or "")
end
-- the same for a whole container, when it holds no more than two
local function contents(bills)
    local names = {}
    for tag, n in pairs(bills) do if n > 0 then names[#names + 1] = kindOf(tag) end end
    table.sort(names)
    return #names > 0 and #names <= 2 and " in " .. table.concat(names, ", ") or ""
end

local function inMachine(r) return r.belt or r.place == "machine" end

-- every currency, bill and coin the game knows, those added by other mods too: { code, value, coin }
local catalog = {}
local function newCurrency(t, code)
    local c = { code = code, value = 0, stock = 0, queued = 0, marked = 0, dirt = {}, about = {}, rows = {}, byKey = {} }
    t.currencies[code] = c
    t.list[#t.list + 1] = c
    return c
end
local function newRow(c, value, coin)
    local row = { coin = coin, value = value, count = 0, stock = 0, queued = 0, packs = 0, blocks = 0, rolls = 0, cblocks = 0 }
    c.byKey[(coin and "c" or "b") .. value] = row
    c.rows[#c.rows + 1] = row
    return row
end

local function total(now)
    local t = { currencies = {}, list = {}, items = {}, spools = {}, empties = {}, processing = 0, special = 0, dirt = {}, marked = 0 }
    for _, d in ipairs(catalog) do newRow(t.currencies[d.code] or newCurrency(t, d.code), d.value, d.coin) end
    local function money(map, coin, r)
        -- ink, goo, dirt and water spread to every bill in the container, so one such bill queues them all; coins stay clean
        local contaminated = r.bad and not coin and not inMachine(r)
        for tag, n in pairs(map) do
            local d = parse(tag)
            local special = coin and 0 or math.min(n, r.special[tag] or 0)
            local marked = coin and 0 or math.min(special, r.marked[tag] or 0)
            t.special = t.special + special
            n = n - special                 -- marked and counterfeit bills count nowhere, but the marked are shown apart
            if d and (n > 0 or marked > 0) then
                local c = t.currencies[d.code] or newCurrency(t, d.code)
                c.held = true
                c.marked, t.marked = c.marked + marked, t.marked + marked
                if n <= 0 then goto continue end
                local row = c.byKey[(coin and "c" or "b") .. d.value] or newRow(c, d.value, coin)
                local inLoose = (r.loose[tag] or 0) - (special - (coin and 0 or r.specialPacked[tag] or 0))
                local packed = (r.allLoose or r.belt) and 0 or math.min(n, math.max(0, n - inLoose))
                local queued = contaminated and n or 0
                if contaminated then packed = 0 end
                row.queued, c.queued = row.queued + queued, c.queued + queued * d.value
                if coin then
                    local block = math.min(packed, r.coinBlocks[tag] or 0)
                    row.cblocks = row.cblocks + block
                    row.rolls = row.rolls + math.min(packed - block, r.rolls[tag] or 0)
                else
                    local block = math.min(packed, r.blocks[tag] or 0)
                    row.blocks, row.packs = row.blocks + block, row.packs + packed - block
                end
                row.count, c.value = row.count + n, c.value + n * d.value
                row.stock, c.stock = row.stock + packed, c.stock + packed * d.value
            end
            ::continue::
        end
    end
    local warnings = {}                     -- level 1: wrong count or on the roof, 2: needs cleaning, 3: mixed pack
    local loose = {}                        -- money lying about that needs cleaning
    local roof = nil
    local on = setmetatable({}, { __index = function(_, k) return cfg.warnings[k] ~= false end })
    for key, r in pairs(records) do
        local stock = r.place == "stock"
        money(r.bills, false, r)
        money(r.coins, true, r)
        if r.bad and not inMachine(r) then     -- the game counts these for the whole object: shared out over its currencies
            local codes, last, several, pieces = {}, nil, false, 0
            for tag, n in pairs(r.bills) do
                local d = n > 0 and parse(tag)
                if d then
                    several = several or (last and last ~= d.code)
                    last = d.code
                    codes[last], pieces = (codes[last] or 0) + n, pieces + n
                end
            end
            for _, k in ipairs({ "Splatted", "Goo", "Dirty", "Wet" }) do
                local n = r.states["Object.Modifier." .. k] or 0
                if n > 0 then
                    t.dirt[k] = (t.dirt[k] or 0) + n
                    for code, count in pairs(codes) do
                        local c = t.currencies[code]
                        if c then
                            c.dirt[k] = (c.dirt[k] or 0) + round(n * count / pieces)
                            c.about[k] = c.about[k] or several
                        end
                    end
                end
            end
        end
        for k, n in pairs(r.items) do t.items[k] = (t.items[k] or 0) + n end
        for k, n in pairs(r.spools) do t.spools[k] = (t.spools[k] or 0) + n end
        for k, n in pairs(r.empties) do t.empties[k] = (t.empties[k] or 0) + n end
        r.warned = false
        local function warn(level, what, about)       -- about: what a player may hide this as
            r.warned = true
            warnings[#warnings + 1] = { level = level, text = what, place = names[r.class] or r.class,
                x = r.x, y = r.y, z = r.z, stock = stock, hide = about and key .. " " .. about }
        end
        local function odd(sizes, where)
            if #sizes == 1 then warn(1, ("a pack of %d%s%s"):format(sizes[1], heldIn(r, sizes, ""), where), "packs" .. where .. " " .. sizes[1])
            elseif #sizes > 1 then warn(1, ("%d wrong-size packs%s%s"):format(#sizes, where ~= "" and " in wraps" or "", heldIn(r, sizes)), "packs" .. where .. " " .. listed(sizes)) end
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
        local delivery = allBad(r) and not r.spoiled        -- waits its turn: queued, and nothing to warn about
        if on.wrapSize and not inMachine(r) and not delivery then
            odd(r.oddWrapped, " inside a wrap")
            if #r.wrongWraps == 1 then warn(1, ("a wrap of %d%s, not %d"):format(r.wrongWraps[1], heldIn(r, r.wrongWraps, " bills"), WRAP), "wraps " .. r.wrongWraps[1])
            elseif #r.wrongWraps > 1 then warn(1, ("%d wrong-size wraps%s"):format(#r.wrongWraps, heldIn(r, r.wrongWraps)), "wraps " .. listed(r.wrongWraps)) end
            if #r.wrongCoinWraps == 1 then warn(1, ("a coin wrap of %d sleeve%s%s, not %d"):format(r.wrongCoinWraps[1], r.wrongCoinWraps[1] == 1 and "" or "s", heldIn(r, r.wrongCoinWraps, "", " of"), COIN_WRAP), "coin wraps " .. r.wrongCoinWraps[1])
            elseif #r.wrongCoinWraps > 1 then warn(1, ("%d wrong-size coin wraps%s"):format(#r.wrongCoinWraps, heldIn(r, r.wrongCoinWraps)), "coin wraps " .. listed(r.wrongCoinWraps)) end
        end
        if on.mixed and r.mixedWraps > 0 and not inMachine(r) and not delivery then
            warn(3, r.mixedWraps .. (r.mixedWraps == 1 and " mixed wrap" or " mixed wraps"), "mixed wraps " .. r.mixedWraps)
        end
        if stock and r.packs > 0 and not delivery then       -- storage that holds full packs should hold nothing else
            if on.packSize then odd(r.odd, "") end
            if on.mixed and r.mixed > 0 then warn(3, r.mixed .. (r.mixed == 1 and " mixed pack" or " mixed packs"), "mixed packs " .. r.mixed) end
        end
        if r.bad and not inMachine(r) and not delivery then
            local function has(k) return r.states["Object.Modifier." .. k] or 0 end
            local stained, goo, wet, dirty = has("Splatted"), has("Goo"), has("Wet"), has("Dirty")
            local what = {}
            if on.ink and stained > 0 then what[#what + 1] = stained .. " inked" end
            if on.goo and goo > 0 then what[#what + 1] = goo .. " goo'd" end
            -- wet and dirty are normal for money being worked on, and wet dries by itself: only a problem in storage
            if on.wet and stock and wet > 0 then what[#what + 1] = wet .. " wet" end
            if on.dirty and stock and dirty > 0 then
                if dirty < r.billCount then what[#what + 1] = dirty .. " dirty mixed with clean"
                elseif r.spoiled then what[#what + 1] = dirty .. " dirty, some were clean" end
            end
            if #what > 0 then
                warn(2, table.concat(what, ", ") .. contents(r.bills))
                if CASH[r.class] then
                    local w = table.remove(warnings)
                    w.what, w.count = what, r.billCount
                    loose[#loose + 1] = w
                end
            end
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
    if #loose <= 2 then for _, w in ipairs(loose) do warnings[#warnings + 1] = w end
    else                                    -- one line for all of it, that leads to the smallest: the easiest to overlook
        local sums, order, least = {}, {}, loose[1]
        for _, w in ipairs(loose) do
            if w.count < least.count then least = w end
            for _, part in ipairs(w.what) do
                local n, what = part:match("^(%d+) (.+)$")
                if not sums[what] then sums[what] = 0; order[#order + 1] = what end
                sums[what] = sums[what] + tonumber(n)
            end
        end
        table.sort(order)
        for i, what in ipairs(order) do order[i] = ("%.0f %s"):format(sums[what], what) end
        least.text = ("%d loose things to clean, %s"):format(#loose, table.concat(order, ", "))
        least.place = "smallest: " .. least.place
        warnings[#warnings + 1] = least
    end
    table.sort(warnings, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        if a.stock ~= b.stock then return a.stock end
        return a.x + a.y < b.x + b.y
    end)
    Stock.totals = t
    sift(warnings)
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
        local code = unwrap(k).TagName:ToString():match("%.([%w_]+)$")
        v = unwrap(v)
        local sign = type(v) == "string" and v or v:ToString()
        if code and sign ~= "" then Stock.signs[code] = sign end
    end
    for code, name in pairs(Stock.signs) do         -- some mods put the code there, and tell the sign when asked for it
        if name == code or name == code:match("^[^_]+") then
            local ok, err = pcall(function()
                local answer = {}
                lib:GetCurrencySymbol({ TagName = FName("Object.Property.Denomination." .. code) }, pawn, answer)
                for _, v in pairs(answer) do
                    v = unwrap(v)
                    local sign = type(v) == "string" and v or v:ToString()
                    if sign ~= "" and sign ~= "None" then Stock.signs[code] = sign end
                end
            end)
            if not ok then problem("currency sign of " .. code, err) end
        end
    end
end

local function readCatalog(pawn)
    local lib = StaticFindObject("/Game/Core/Objects/System/FL_InteractiveObject.Default__FL_InteractiveObject_C")
    if not valid(lib) then return end
    local out, second, third, found, seen = {}, {}, {}, {}, {}
    lib:GetDenominations(pawn, out, second, third)          -- UE4SS 3 puts all three lists in the first table, UE4SS 4 one in each
    for _, more in ipairs({ second, third }) do
        for list, map in pairs(more) do out[list] = map end
    end
    for list, map in pairs(out) do
        for k in pairs(map) do
            local tag = unwrap(k).TagName:ToString()
            local d = parse(tag)
            local coin = list ~= "Bills"
            local key = d and (coin and "c" or "b") .. d.code .. " " .. d.value
            if d and not seen[key] then
                seen[key] = true
                found[#found + 1] = { code = d.code, value = d.value, coin = coin }
            elseif not d and not tag:find("%.Misc%.") then problem("not a known kind of money", tag) end
        end
    end
    catalog, series = found, {}
    local counted = {}
    for _, d in ipairs(found) do
        local base = d.code:match("^[^_]+")
        if base and not counted[d.code] then counted[d.code] = true; series[base] = (series[base] or 0) + 1 end
    end
    log(("%d kinds of bills and coins known to the game"):format(#found))
end

-- ------------------------------------------------------------------ passes
function Stock.reset()
    records, pass, nextPass, remembered, load = {}, nil, os.clock() + 3, {}, {}
    Stock.ready, Stock.totals, Stock.warnings, Stock.screens, Stock.moving = false, nil, {}, {}, false
    Stock.signsRead = false
    found, Stock.hideable, Stock.hidden = {}, 0, 0
end

local function begin()
    local refresh, oldest = {}, {}
    for key, r in pairs(records) do oldest[#oldest + 1] = { key, r.scanned } end
    table.sort(oldest, function(a, b) return a[2] < b[2] end)
    for i = 1, math.min(3, #oldest) do refresh[oldest[i][1]] = true end
    pass = { i = 1, seen = {}, screens = {}, belts = {}, queue = {}, head = 1, refresh = refresh, started = os.clock(),
        screensOnly = #Stock.screens == 0 }
end

local lastChange, lastPruned = -100, 0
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
    for _, r in pairs(records) do r.belt = onBelt(p.belts, r) end
    if p.changed then lastChange = now end
    if now - lastPruned > 600 then      -- packs that are gone
        lastPruned = now
        for key, old in pairs(remembered) do if now - old.used > 3600 then remembered[key] = nil end end
    end
    Stock.moving = Stock.ready and now - lastChange < 12
    total(now)
    if not Stock.ready then
        log(("first count done in %.1f s, %d objects with something to count"):format(now - p.started, #p.screens + (function()
            local n = 0; for _ in pairs(records) do n = n + 1 end; return n end)()))
    end
    Stock.ready = true
    Stock.version = Stock.version + 1
end

-- While a save is being restored the game drops to a few frames a second. The first count waits until the frames have been
-- quick for a while, though not forever: at that speed it would hardly get anywhere, and the game needs the time.
local SLOW, QUIET, LONGEST = 0.1, 3, 90     -- a slow frame, how long without one, the longest wait, in seconds
local function settled(t)
    if load.last and t - load.last > SLOW then load.slow = t end
    load.last = t
    load.from = load.from or t
    load.slow = load.slow or t
    if not load.ready and (t - load.slow >= QUIET or t - load.from >= LONGEST) then
        load.ready = true
        load.waited = t - load.from
    end
    return load.ready
end

local function step(pawn, t)
    if not pass and t < nextPass then return end
    local s = getServices(pawn)
    if not s then nextPass = t + 2; return end
    if not pass then
        if t < nextPass or (not Stock.ready and #Stock.screens > 0 and not load.ready) then return end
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
                local ok, err = pcall(visitStored, s, pass.pending, entry.id, entry.wrap, entry.group)
                if not ok then problem("stored item", err) end
                local g = entry.group
                if g then
                    g.left, g.failed = g.left - 1, g.failed or not ok
                    if g.left == 0 and not g.failed then remembered[g.key] = { sig = g.sig, counts = g.counts, marked = g.marked, used = os.clock() } end
                end
            else
                closeWraps(pass.pending)
                checkMarked(pass.pending)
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
            if not pass.screensOnly and not Stock.signsRead then
                Stock.signsRead = true
                local ok, err = pcall(readSigns, pawn)
                if not ok then problem("currency signs", err) end
                ok, err = pcall(readCatalog, pawn)
                if not ok then problem("list of currencies", err) end
            end
            finish(os.clock())
            return
        end
    until os.clock() - t >= BUDGET
end

function Stock.step(pawn)
    local t = os.clock()
    if Stock.ready then return step(pawn, t) end
    settled(t)
    step(pawn, t)
    if pass and not pass.screensOnly or Stock.ready then    -- how much of the frames the first count takes
        local took = os.clock() - t
        load.frames, load.spent, load.most = (load.frames or 0) + 1, (load.spent or 0) + took, math.max(load.most or 0, took)
        if Stock.ready then
            log(("first count: waited %.0f s for the game to load, then took %.1f ms of a frame on average, %.0f ms at most"):format(
                load.waited or 0, load.spent / load.frames * 1000, load.most * 1000))
        end
    end
end

function Stock.setup(config, logger)
    cfg, log = config, logger
    cfg.warnings = cfg.warnings or {}
    readSupplies()
    readHidden()
end
function Stock.debug() return records end
return Stock
