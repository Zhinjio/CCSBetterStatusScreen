-- Reads the active quests and the offers, and compares what they still need with the money and items in stock. Read only.
local Quests = { active = {}, offers = {} }
local log, Stock

local function valid(o) return o ~= nil and o:IsValid() end
local function unwrap(v)
    if type(v) == "userdata" then
        local ok, t = pcall(function() return v:type() end)
        if ok and (t == "RemoteUnrealParam" or t == "LocalUnrealParam") then return v:get() end
    end
    return v
end
local function size(list) return type(list) == "table" and #list or list:GetArrayNum() end
local function str(v) return type(v) == "string" and v or v:ToString() end
local problems = {}
local function problem(where, err)
    local key = where .. ": " .. tostring(err)
    if not problems[key] then problems[key] = true; log("problem, " .. key) end
end

-- ------------------------------------------------------------------ rules
local FORMS = { bills = "bills", packs = "strapped", rolls = "in rolls", blocks = "wrapped", cblocks = "wrapped", coins = "in coins" }
local ADDED = { bills = true, packs = true, blocks = true, coins = true }
local MARKED = { police = true, fbi = true, gangs = true, marks = true }

-- what the rules of a goal ask for: form, currency and denominations; "unknown" is a rule this mod cannot judge
local function readRules(list)
    local r = { denominations = nil }
    for i = 1, size(list) do
        local name = str(unwrap(list[i])):lower()
        local form, what = name:match("^(%l+)%-(.+)$")
        -- Currency Framework's own: cf-<its pack>-packs, or cf-<its pack>-packs-200 for one denomination; coins in cents
        local kind, face = name:match("^cf%-.+%-(%l+)%-?(%d*)$")
        if kind and ADDED[kind] then
            if kind ~= "bills" or not r.form then r.form = kind end
            if face ~= "" then
                r.denominations = r.denominations or {}
                r.denominations[tonumber(face) / (kind == "coins" and 100 or 1)] = true
            end
        elseif form and form ~= "coins" and FORMS[form] then
            local code, face = what:match("^(%l%l%l)(%d*)$")
            if MARKED[what] then r.marked = true
            elseif code and what ~= "fbi" then
                r.form = form
                r.code = code:upper()
                if face ~= "" then
                    r.denominations = r.denominations or {}
                    r.denominations[tonumber(face)] = true
                end
            elseif form == "packs" and what == "100" then r.form = "packs"
            else r.unknown = name end
        end                                     -- the rest is about being clean, dry and genuine, as all stock is
    end
    return r
end

-- ------------------------------------------------------------------ stock that no quest has claimed yet
local function newPool()
    local pool = { money = {}, items = {}, later = {} }
    for _, c in ipairs(Stock.totals.list) do
        local rows = {}
        for _, row in ipairs(c.rows) do
            rows[#rows + 1] = { cents = math.floor(row.value * 100 + 0.5), value = row.value, coin = row.coin,
                packs = row.packs, blocks = row.blocks, rolls = row.rolls, cblocks = row.cblocks }
        end
        pool.money[c.code] = rows
    end
    for class, n in pairs(Stock.totals.items) do pool.items[class] = n end
    return pool
end

local ALL = { "packs", "rolls", "blocks", "cblocks" }
local PARTS = { bills = { "packs", "blocks" }, packs = { "packs" }, rolls = { "rolls" }, blocks = { "blocks" }, cblocks = { "cblocks" },
    coins = { "rolls", "cblocks" } }

-- what the pool can give towards an amount, largest money first; returns the amount it falls short, in cents. With keep
-- the money is claimed when it covers the whole amount, or with keep = "part" in any case.
local function take(pool, code, cents, rules, form, keep)
    local parts = form and PARTS[form] or ALL
    local left, taken = cents, {}
    for _, row in ipairs(pool.money[code] or {}) do
        if not rules.denominations or rules.denominations[row.value] then
            for _, part in ipairs(parts) do
                local n = math.min(row[part], math.ceil(left / row.cents))
                if n > 0 and left > 0 then
                    left = left - n * row.cents
                    taken[#taken + 1] = { row, part, n }
                end
            end
        end
    end
    if keep and (left <= 0 or keep == "part") then for _, t in ipairs(taken) do t[1][t[2]] = t[1][t[2]] - t[3] end end
    return math.max(0, left)
end

-- ------------------------------------------------------------------ goals
local function money(code, cents)
    local sign = Stock.signs[code] or Stock.nameOf(code)
    if sign:find("[%a%.]$") then sign = sign .. " " end      -- "kr 200", but "$200"
    local rest = cents % 100
    return sign .. Quests.number(math.floor(cents / 100)) .. (rest > 0 and (".%02d"):format(rest) or "")
end

local function moneyGoal(goal, pool, claim)
    local code = goal.DesiredMoneyCurrency.TagName:ToString():match("%.([%w_]+)$")
    local want, have = goal.DesiredMoneyValueV2, goal.ProvidedMoneyValueV2
    local left = math.max(0, want.Value * 100 + want.SubValue - have.Value * 100 - have.SubValue)
    local rules = readRules(goal.ValidationRules)
    code = rules.code or code
    if not code then return end                 -- no currency named: the game's own text says what it wants
    local need = money(code, left)
    if rules.denominations then
        local faces = {}
        for face in pairs(rules.denominations) do faces[#faces + 1] = face end
        table.sort(faces)
        for i, face in ipairs(faces) do faces[i] = (face % 1 == 0 and "%.0f" or "%.2f"):format(face) .. "s" end
        need = need .. " in " .. table.concat(faces, ", ")
    end
    if rules.form and rules.form ~= "bills" then need = need .. ", " .. FORMS[rules.form] end
    if left == 0 then return "Delivered", "", true end
    -- what an active quest lacks the stock for still takes what there is, once the others have claimed theirs
    local function setAside()
        if not claim or rules.marked then return end
        pool.later[#pool.later + 1] = function()
            local rest = take(pool, code, left, rules, rules.form, "part")
            if rest > 0 and rules.form then take(pool, code, rest, rules, nil, "part") end
        end
    end
    if rules.marked then return need .. ", marked", "Needs marked bills", false end
    if rules.unknown then setAside(); return need, "Check: " .. rules.unknown, false end
    local short = take(pool, code, left, rules, rules.form, claim)
    if short == 0 then return need, "Covered", true end
    setAside()
    if rules.form and rules.form ~= "bills" and take(pool, code, left, rules, nil, false) == 0 then
        return need, "Enough, not " .. FORMS[rules.form], false
    end
    return need, "Short " .. money(code, short), false
end

local function classOf(key)
    key = unwrap(key)
    for _, read in ipairs({ function() return key:get():GetFName():ToString() end, function() return key:ToString() end,
        function() return key:GetFName():ToString() end }) do
        local ok, name = pcall(read)
        if ok and type(name) == "string" and name ~= "" then return name:match("([^%./]+)$") end
    end
end

local function itemGoal(goal, pool, claim)
    local done, needs, covered, known = {}, {}, true, true
    goal.ProvidedObjectsCount:ForEach(function(k, v) done[classOf(k:get()) or "?"] = v:get() end)
    goal.DesiredObjectsCount:ForEach(function(k, v)
        local class = classOf(k:get())
        local left = math.max(0, v:get() - (done[class or "?"] or 0))
        if left == 0 then return end
        if not class or not Stock.isItem(class) then known = false; return end
        needs[#needs + 1] = left .. " " .. Stock.nameOf(class)
        local have = pool.items[class] or 0
        if have < left then
            covered = false
            if claim then pool.later[#pool.later + 1] = function() pool.items[class] = 0 end end
        elseif claim then pool.items[class] = have - left end
    end)
    if not known then return end
    if #needs == 0 then return "Delivered", "", true end
    return table.concat(needs, ", "), covered and "Covered" or "Short", covered
end

local function describe(goal)
    for _, read in ipairs({ function() return goal:GetGoalDescription() end, function() return goal.CustomDescription end }) do
        local ok, text = pcall(function() return str(read()) end)
        if ok and text ~= "" then return (text:gsub("<[^>]*>", ""):gsub("%s+", " ")) end
    end
    return "See the quest"
end

-- how long is left to finish an active quest, or to accept an offer, in the game's hours and minutes as on the phone; nil when
-- there is no limit
local function timeLeft(q, active, clock)
    local left, percent = Stock.emptied("left"), Stock.emptied("percent")
    local ok, has = pcall(function()
        if active then return q:GetTimeLimitRemaining(left, percent) end
        return q:GetAvailabilityLimitRemaining(left, percent)
    end)
    if not ok then problem("quest time", has) end
    if not ok or has == false then return nil end
    local real = left.timeRemaining
    if type(real) ~= "number" or real < 0 then return nil end
    local fine, game = pcall(function() return clock:RealToGameTime(real) end)
    if fine and type(game) == "number" then return game end
    problem("game time", tostring(game))
end

local function readQuest(q, pool, active, clock)
    local quest = { name = str(q.Info.Name), goals = {}, timed = q.Info.bLimitedTime == true, address = q:GetAddress() }
    quest.time = timeLeft(q, active, clock)
    return quest, function()
        for i = 1, size(q.Objectives) do
            local goal = unwrap(q.Objectives[i])
            if valid(goal) then
                local need, status, covered
                local ok, err = pcall(function()
                    if goal:IsA("/Script/CashCleanerSim.QuestObjective_ProvideMoneyValue") then
                        need, status, covered = moneyGoal(goal, pool, active)
                    elseif goal:IsA("/Script/CashCleanerSim.QuestObjective_ProvideObjectsCount") then
                        need, status, covered = itemGoal(goal, pool, active)
                    end
                end)
                if not ok then problem("quest goal", err) end
                if not need then need, status = describe(goal), "" end
                quest.goals[#quest.goals + 1] = { need = need, status = status, covered = covered }
            end
        end
    end
end

-- whether the game hides it, and whether it is a story quest: the test the game's own map uses
local function kindOf(q)
    local tags, hidden, story = q.Info.GameplayTags.GameplayTags, false, false
    for i = 1, size(tags) do
        local tag = unwrap(tags[i]).TagName:ToString()
        hidden = hidden or tag == "Quest.Property.HideForDarkNet"
        for _, kind in ipairs({ "Main", "Side", "Tutorial" }) do story = story or tag:find("^Quest%.Specific%." .. kind) ~= nil end
    end
    return hidden, story
end

-- the reputation and the Bitcoin a quest pays
local function rewards(q)
    local rep, btc = 0, 0
    for i = 1, size(q.Info.Rewards) do
        local reward = unwrap(q.Info.Rewards[i])
        if valid(reward) then
            if reward:IsA("/Script/CashCleanerSim.QuestReward_Reputation") then rep = rep + reward.Reputation
            elseif reward:IsA("/Script/CashCleanerSim.QuestReward_CryptoCurrency") then btc = btc + reward.CryptoCurrency end
        end
    end
    return rep, btc
end

-- quests with the least time left first; the active ones claim stock in that order, offers are each checked against the rest
local function readList(list, pool, active, clock, level)
    local quests = {}
    for i = 1, size(list) do
        local q = unwrap(list[i])
        if valid(q) then
            local ok, err = pcall(function()
                local hidden, story = kindOf(q)
                if hidden then return end
                local quest, goals = readQuest(q, pool, active, clock)
                quest.read, quest.order, quest.story = goals, i, story
                if not active then
                    local fine, rep, btc = pcall(rewards, q)
                    if fine then quest.rep, quest.btc = rep, btc else problem("quest reward", rep) end
                end
                if level and q.Info.bReputationLevelRequirementSet == true then    -- the test of the game's own map
                    quest.locked = level < q.Info.ReputationLevelRequirement
                end
                quests[#quests + 1] = quest
            end)
            if not ok then problem("quest", err) end
        end
    end
    table.sort(quests, function(a, b)
        local x, y = a.time or math.huge, b.time or math.huge
        if x ~= y then return x < y end
        return a.order < b.order
    end)
    for _, quest in ipairs(quests) do quest.read(); quest.read = nil end
    return quests
end

local function services(pawn)
    local lib = StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
    return lib:GetWorldSubsystem(pawn, StaticFindObject("/Script/CashCleanerSim.QuestSubsystem")),
        lib:GetWorldSubsystem(pawn, StaticFindObject("/Script/LucidCore.LucidTimeSubsystem"))
end

-- only the times, once a second: the game's clock runs faster than the counts
local nextTimes = 0
function Quests.countdown(pawn)
    local now = os.clock()
    if now < nextTimes or #Quests.active + #Quests.offers == 0 then return end
    nextTimes = now + 1
    local ok, err = pcall(function()
        local system, clock = services(pawn)
        if not valid(system) then return end
        for _, active in ipairs({ true, false }) do
            local known, list = {}, active and system.ActiveQuests or system.AvailableQuests
            for _, quest in ipairs(active and Quests.active or Quests.offers) do known[quest.address] = quest end
            for i = 1, size(list) do
                local q = unwrap(list[i])
                local quest = valid(q) and known[q:GetAddress()]
                if quest then quest.time = timeLeft(q, active, clock) end
            end
        end
    end)
    if not ok then problem("quest times", err) end
end

function Quests.refresh(pawn)
    if not Stock.totals then return end
    local ok, err = pcall(function()
        local system, clock = services(pawn)
        if not valid(system) then return end
        local pool = newPool()
        Quests.active = readList(system.ActiveQuests, pool, true, clock)
        for _, claim in ipairs(pool.later) do claim() end
        local known, level = pcall(function() return pawn.PlayerState.ReputationLevel end)
        Quests.offers = readList(system.AvailableQuests, pool, false, clock, known and type(level) == "number" and level or nil)
    end)
    if not ok then problem("quests", err) end
end

function Quests.reset() Quests.active, Quests.offers = {}, {} end
function Quests.setup(logger, stock, number) log, Stock, Quests.number = logger, stock, number end
return Quests
