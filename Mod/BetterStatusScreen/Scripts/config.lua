-- Better Status Screen settings. Restart the game after changing them.
return {
    nextKey = "F8",             -- next page, while looking at an objective screen (Shift + this key: previous page)
    startPage = 1,              -- 1 = all currencies
    secondsBetweenCounts = 5,
    lowSpools = 10,             -- fewer full spools than this shows in yellow (0 = never)
    lowPallets = 5,             -- the same for empty pallets
    northYaw = 357,               -- which way is north in the warnings, in the game's degrees (90 turns it a quarter clockwise)
    northNote = "North is the Warehouse 'Arrest' Graffiti Wall",
    roofHeight = 1150,          -- money higher than this (in cm) over the Warehouse floor is lying on its roof

    -- true = on, false = off
    itemsPage = true,           -- the page with collectibles and other special items
    warningsPage = true,        -- the page that lists the warnings
    warningBar = true,          -- the bar at the bottom of the other pages, with the first warning
    warnings = {
        shortPack = true,       -- a pack that is not 100, on a pallet or in a box with full packs
        shortInWrap = true,     -- a pack that is not 100, inside a plastic wrap
        roof = true,            -- money on the Warehouse roof
        stained = true,
        goo = true,
        wet = true,
        dirty = true,           -- dirty money mixed with clean
        mixedPack = true,       -- a pack of several denominations, on a pallet or in a box with full packs
    },
    contaminationMinutes = 10,  -- how long wet money, or dirty money mixed with clean, may lie outside your stock
}
