local _, ns = ...

local RoadRouter = {}
ns.RoadRouter = RoadRouter

-- =====================================================================
-- QuestGoToZ Bagimsiz A* (A-Star) En Kisa Yol Motoru
-- Harici hicbir addona bagimli degildir.
-- Retail/Classic/Forever uiMapID farkliliklarindan etkilenmemek icin
-- haritalar hem ID hem de bolge adiyla (C_Map.GetMapInfo) eslestirilir.
-- =====================================================================

local ZONE_ROADS = {
    ["elwynn forest"] = {
        ids = { 37, 1429 },
        nodes = {
            {0.320,0.500},{0.345,0.530},{0.375,0.575},{0.402,0.620},{0.422,0.655}, -- 1-5: SW -> Goldshire
            {0.445,0.595},{0.468,0.520},{0.482,0.445},{0.492,0.400},               -- 6-9: Northshire
            {0.465,0.665},{0.520,0.675},{0.580,0.685},{0.648,0.688},{0.715,0.700}, -- 10-14: Goldshire -> Azora -> Eastvale
            {0.785,0.690},{0.832,0.665},{0.875,0.705},{0.915,0.735},               -- 15-18: Eastvale -> Redridge
            {0.380,0.690},{0.325,0.720},{0.265,0.745},{0.215,0.780},{0.180,0.805}, -- 19-23: Westbrook -> Westfall
            {0.428,0.725},{0.435,0.790},{0.445,0.865},{0.455,0.920},               -- 24-27: Maclure -> Duskwood
            {0.560,0.605},{0.650,0.600},{0.745,0.620},                             -- 28-30: Crystal Lake / Logging north
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{8,9},
            {5,10},{10,11},{11,12},{12,13},{13,14},{14,15},{15,16},{16,17},{15,17},{17,18},
            {5,19},{19,20},{20,21},{21,22},{22,23},
            {5,24},{24,25},{25,26},{26,27},
            {11,28},{12,28},{28,29},{13,29},{29,30},{15,30},
        },
    },

    ["stormwind city"] = {
        ids = { 84, 1453 },
        nodes = {
            {0.715,0.855},{0.675,0.795},{0.640,0.740},{0.605,0.680}, -- 1-4: Valley of Heroes -> Trade
            {0.560,0.670},{0.520,0.665},{0.485,0.725},{0.460,0.790}, -- 5-8: Mage Quarter
            {0.575,0.610},{0.545,0.545},{0.515,0.485},{0.465,0.455}, -- 9-12: Cathedral Square
            {0.640,0.605},{0.645,0.520},{0.645,0.425},{0.665,0.340}, -- 13-16: Dwarven District
            {0.680,0.675},{0.745,0.645},{0.775,0.555},{0.795,0.465}, -- 17-20: Old Town -> Keep
            {0.405,0.440},{0.345,0.415},                             -- 21-22: Harbor
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},
            {4,9},{9,10},{10,11},{11,12},{12,21},{21,22},
            {4,13},{13,14},{14,15},{15,16},
            {4,17},{17,18},{18,19},{19,20},{15,20},{14,19},
        },
    },

    ["westfall"] = {
        ids = { 52, 1436 },
        nodes = {
            {0.625,0.195},{0.600,0.235},{0.585,0.285},{0.565,0.345},{0.558,0.410}, -- 1-5: Bridge -> Saldean
            {0.558,0.475},{0.562,0.528},{0.535,0.565},{0.495,0.605},{0.450,0.650}, -- 6-10: Sentinel Hill -> Moonbrook
            {0.425,0.715},{0.410,0.765},                                           -- 11-12: Deadmines
            {0.480,0.475},{0.420,0.515},{0.375,0.565},{0.345,0.665},{0.320,0.770},{0.305,0.855}, -- 13-18: Jangolode -> Lighthouse
            {0.605,0.575},{0.645,0.615},{0.680,0.640},                             -- 19-21: Duskwood Bridge
            {0.520,0.285},{0.455,0.320},{0.410,0.400},                             -- 22-24: NW farms
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{8,9},{9,10},{10,11},{11,12},
            {6,13},{13,14},{14,15},{15,9},{10,16},{15,16},{16,17},{17,18},
            {7,19},{19,20},{20,21},
            {3,22},{22,23},{23,24},{24,14},
        },
    },

    ["redridge mountains"] = {
        ids = { 49, 1433 },
        nodes = {
            {0.080,0.665},{0.125,0.650},{0.165,0.635},{0.210,0.585},{0.255,0.530}, -- 1-5: Elwynn -> Three Corners -> Bridge
            {0.295,0.485},{0.312,0.445},{0.370,0.425},{0.435,0.420},{0.510,0.435}, -- 6-10: Lakeshire -> Alther's Mill
            {0.575,0.480},{0.645,0.535},{0.715,0.585},{0.775,0.635},               -- 11-14: Stonewatch
            {0.345,0.355},{0.385,0.285},{0.440,0.215},{0.475,0.165},               -- 15-18: Redridge Canyons -> Burning Steppes
            {0.205,0.715},{0.245,0.785},{0.330,0.765},                             -- 19-21: South road / Lakeridge
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{8,9},{9,10},{10,11},{11,12},{12,13},{13,14},
            {7,15},{15,16},{16,17},{17,18},
            {3,19},{19,20},{20,21},
        },
    },

    ["duskwood"] = {
        ids = { 47, 1431 },
        nodes = {
            {0.085,0.645},{0.145,0.595},{0.195,0.555},{0.255,0.515},{0.280,0.460}, -- 1-5: Westfall Bridge -> Raven Hill
            {0.340,0.525},{0.405,0.520},{0.465,0.510},{0.530,0.485},{0.605,0.465}, -- 6-10: Center crossroads -> Darkshire
            {0.680,0.455},{0.745,0.455},{0.775,0.365},{0.835,0.445},{0.895,0.440}, -- 11-15: Darkshire -> Deadwind
            {0.465,0.615},{0.460,0.735},{0.462,0.855},{0.465,0.925},               -- 16-19: STV road
            {0.465,0.405},{0.460,0.305},{0.455,0.220},                             -- 20-22: Elwynn river crossing
            {0.755,0.585},{0.750,0.715},{0.645,0.735},                             -- 23-25: Tranquil Gardens / South
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{3,6},{4,6},{6,7},{7,8},{8,9},{9,10},{10,11},{11,12},{12,13},{12,14},{14,15},
            {8,16},{16,17},{17,18},{18,19},
            {8,20},{20,21},{21,22},
            {12,23},{23,24},{24,25},{25,17},
        },
    },

    ["dun morogh"] = {
        ids = { 27, 1426 },
        nodes = {
            {0.295,0.715},{0.330,0.645},{0.365,0.585},{0.415,0.550},{0.470,0.525}, -- 1-5: Coldridge -> Kharanos
            {0.495,0.465},{0.520,0.405},{0.535,0.350},                             -- 6-8: Ironforge Gate
            {0.535,0.525},{0.595,0.515},{0.645,0.515},{0.700,0.555},{0.765,0.540},{0.840,0.525}, -- 9-14: Amberstill -> Loch Modan
            {0.425,0.455},{0.345,0.420},{0.265,0.435},                             -- 15-17: Brewnall / Gnomeregan
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},
            {5,9},{9,10},{10,11},{11,12},{12,13},{13,14},
            {5,15},{15,16},{16,17},
        },
    },

    ["ironforge"] = {
        ids = { 87, 1455 },
        nodes = {
            {0.195,0.840},{0.275,0.735},{0.365,0.660},{0.465,0.655},{0.565,0.665}, -- 1-5: Gates -> Commons -> Great Forge
            {0.645,0.575},{0.655,0.445},{0.575,0.345},{0.455,0.325},{0.345,0.385}, -- 6-10: Ring road
            {0.275,0.525},{0.500,0.495},{0.720,0.510},                             -- 11-13: Mystic Ward / Center / Tinker Town
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{8,9},{9,10},{10,11},{11,2},
            {4,12},{6,12},{8,12},{10,12},{6,13},{7,13},
        },
    },

    ["loch modan"] = {
        ids = { 48, 1432 },
        nodes = {
            {0.165,0.680},{0.220,0.655},{0.275,0.610},{0.330,0.545},{0.355,0.485}, -- 1-5: Tunnel -> Thelsamar
            {0.375,0.400},{0.395,0.315},{0.435,0.225},{0.475,0.145},               -- 6-9: Stonewrought Dam
            {0.315,0.245},{0.255,0.175},                                           -- 10-11: Wetlands pass
            {0.365,0.665},{0.485,0.680},{0.605,0.670},{0.725,0.655},{0.820,0.635}, -- 12-16: South lake -> Farstrider
            {0.700,0.505},{0.660,0.355},{0.575,0.225},                             -- 17-19: East lake -> Mo'grosh -> Dam
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{8,9},
            {7,10},{10,11},{2,12},{3,12},{12,13},{13,14},{14,15},{15,16},
            {15,17},{17,18},{18,19},{19,9},
        },
    },

    ["wetlands"] = {
        ids = { 56, 1437 },
        nodes = {
            {0.095,0.595},{0.175,0.595},{0.265,0.585},{0.355,0.575},{0.445,0.560}, -- 1-5: Menethil -> Crossroads
            {0.505,0.635},{0.515,0.745},{0.510,0.865},                             -- 6-8: Loch Modan tunnel
            {0.515,0.470},{0.520,0.375},{0.510,0.265},{0.500,0.165},               -- 9-12: Thandol Span (Arathi)
            {0.585,0.545},{0.675,0.525},{0.765,0.485},                             -- 13-15: East Wetlands / Grim Batol
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},
            {5,9},{9,10},{10,11},{11,12},{5,13},{13,14},{14,15},
        },
    },

    ["arathi highlands"] = {
        ids = { 14, 1417 },
        nodes = {
            {0.445,0.885},{0.455,0.755},{0.460,0.620},{0.455,0.495}, -- 1-4: Thandol Span -> Refuge Pointe
            {0.355,0.515},{0.255,0.535},{0.195,0.445},{0.155,0.365}, -- 5-8: Stromgarde / Hillsbrad pass
            {0.555,0.485},{0.665,0.465},{0.735,0.375},               -- 9-11: Hammerfall
            {0.545,0.625},{0.645,0.695},                             -- 12-13: Witherbark / South
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{4,9},{9,10},{10,11},{3,12},{12,13},
        },
    },

    ["hillsbrad foothills"] = {
        ids = { 25, 1424 },
        nodes = {
            {0.155,0.475},{0.255,0.465},{0.365,0.455},{0.475,0.445},{0.575,0.445}, -- 1-5: Silverpine -> Tarren Mill
            {0.625,0.345},{0.620,0.225},                                           -- 6-7: Tarren Mill north
            {0.515,0.555},{0.510,0.665},{0.515,0.765},                             -- 8-10: Southshore
            {0.685,0.485},{0.775,0.545},{0.855,0.575},                             -- 11-13: Arathi pass
            {0.735,0.335},{0.785,0.225},                                           -- 14-15: Hinterlands pass
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{4,8},{5,8},{8,9},{9,10},
            {5,11},{11,12},{12,13},{6,14},{11,14},{14,15},
        },
    },

    ["northern stranglethorn"] = {
        ids = { 50, 1434 },
        nodes = {
            {0.385,0.085},{0.385,0.195},{0.385,0.315},{0.385,0.445},{0.385,0.575}, -- 1-5: Rebel Camp -> Grom'gol crossroads
            {0.315,0.515},{0.285,0.535},                                           -- 6-7: Grom'gol
            {0.465,0.225},{0.555,0.265},{0.635,0.345},                             -- 8-10: Nesingwary / Zul'Gurub
            {0.395,0.725},{0.405,0.885},                                           -- 11-12: Cape of STV road
            {0.485,0.615},{0.565,0.675},                                           -- 13-14: Fort Livingston
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{4,6},{6,7},{2,8},{8,9},{9,10},{5,11},{11,12},{5,13},{13,14},
        },
    },

    ["stranglethorn vale"] = {
        ids = { 224, 210 },
        nodes = {
            {0.385,0.065},{0.385,0.165},{0.385,0.275},{0.385,0.395},{0.385,0.515}, -- 1-5: North STV road
            {0.315,0.315},{0.485,0.165},{0.565,0.215},                             -- 6-8: Grom'gol / ZG
            {0.380,0.635},{0.365,0.745},{0.340,0.835},{0.285,0.875},               -- 9-12: Booty Bay
            {0.455,0.645},{0.525,0.725},                                           -- 13-14: East Cape
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{3,6},{2,7},{7,8},{5,9},{9,10},{10,11},{11,12},{9,13},{13,14},
        },
    },

    ["tirisfal glades"] = {
        ids = { 18, 1420 },
        nodes = {
            {0.305,0.650},{0.385,0.625},{0.465,0.590},{0.545,0.560},{0.610,0.530}, -- 1-5: Deathknell -> Brill
            {0.615,0.635},{0.620,0.725},                                           -- 6-7: Undercity
            {0.715,0.545},{0.815,0.595},{0.885,0.665},                             -- 8-10: WPL Bulwark
            {0.545,0.675},{0.535,0.815},                                           -- 11-12: Silverpine road
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{5,8},{8,9},{9,10},{4,11},{6,11},{11,12},
        },
    },

    ["silverpine forest"] = {
        ids = { 21, 1421 },
        nodes = {
            {0.585,0.085},{0.545,0.185},{0.510,0.295},{0.465,0.405},{0.455,0.525}, -- 1-5: Tirisfal -> Sepulcher
            {0.475,0.645},{0.505,0.755},{0.565,0.845},{0.645,0.875},               -- 6-9: Hillsbrad pass
            {0.435,0.655},{0.395,0.735},                                           -- 10-11: Shadowfang Keep
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{8,9},{5,10},{10,11},
        },
    },

    ["durotar"] = {
        ids = { 1, 1411 },
        nodes = {
            {0.435,0.685},{0.485,0.685},{0.535,0.720},{0.560,0.755}, -- 1-4: Valley of Trials -> Sen'jin
            {0.515,0.600},{0.520,0.510},{0.520,0.425},               -- 5-7: Razor Hill
            {0.505,0.335},{0.485,0.245},{0.460,0.145},               -- 8-10: Orgrimmar Gate
            {0.455,0.430},{0.395,0.435},{0.340,0.440},               -- 11-13: Barrens Bridge
        },
        edges = {
            {1,2},{2,3},{3,4},{2,5},{5,6},{6,7},{7,8},{8,9},{9,10},{7,11},{11,12},{12,13},
        },
    },

    ["orgrimmar"] = {
        ids = { 85, 1454 },
        nodes = {
            {0.475,0.885},{0.495,0.775},{0.510,0.665},{0.495,0.555}, -- 1-4: Front Gate -> Valley of Strength -> Drag
            {0.585,0.555},{0.655,0.475},{0.705,0.385},               -- 5-7: Valley of Honor
            {0.445,0.485},{0.395,0.425},{0.355,0.525},               -- 8-10: Valley of Wisdom / Spirits
            {0.545,0.435},{0.535,0.325},                             -- 11-12: Cleft of Shadow / Rear
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{4,8},{8,9},{9,10},{3,10},{4,11},{11,12},{11,6},
        },
    },

    ["northern barrens"] = {
        ids = { 10, 1413 },
        nodes = {
            {0.680,0.515},{0.625,0.505},{0.560,0.525},{0.495,0.585}, -- 1-4: Durotar Bridge -> Crossroads
            {0.555,0.645},{0.605,0.685},{0.635,0.715},               -- 5-7: Ratchet
            {0.495,0.485},{0.490,0.385},{0.485,0.265},{0.480,0.175}, -- 8-11: Ashenvale road
            {0.480,0.690},{0.465,0.795},{0.455,0.895},               -- 12-14: Southern Barrens road
            {0.425,0.575},{0.365,0.565},{0.315,0.545},               -- 15-17: Wailing Caverns / Stonetalon
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{4,8},{8,9},{9,10},{10,11},
            {4,12},{12,13},{13,14},{4,15},{15,16},{16,17},
        },
    },

    ["mulgore"] = {
        ids = { 7, 1412 },
        nodes = {
            {0.450,0.765},{0.465,0.685},{0.475,0.605},{0.485,0.525}, -- 1-4: Camp Narache -> Bloodhoof
            {0.465,0.445},{0.435,0.365},{0.415,0.295},               -- 5-7: Thunder Bluff lifts
            {0.565,0.605},{0.655,0.605},{0.735,0.615},               -- 8-10: Barrens Gate
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{3,8},{8,9},{9,10},
        },
    },

    ["teldrassil"] = {
        ids = { 57, 1438 },
        nodes = {
            {0.590,0.425},{0.575,0.485},{0.560,0.545},{0.555,0.595}, -- 1-4: Shadowglen -> Dolanaar
            {0.495,0.585},{0.435,0.565},{0.375,0.545},{0.315,0.525}, -- 5-8: Darnassus Gate
            {0.625,0.585},{0.675,0.565},                             -- 9-10: Starbreeze
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{4,9},{9,10},
        },
    },

    ["darkshore"] = {
        ids = { 62, 1439 },
        nodes = {
            {0.505,0.195},{0.475,0.275},{0.445,0.365},{0.425,0.465},{0.410,0.575}, -- 1-5: Lor'danel -> Auberdine -> South
            {0.405,0.685},{0.415,0.795},{0.435,0.895},                             -- 6-8: Ashenvale road
            {0.545,0.365},{0.585,0.465},                                           -- 9-10: East ruins
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{3,9},{9,10},
        },
    },

    ["ashenvale"] = {
        ids = { 63, 1440 },
        nodes = {
            {0.265,0.185},{0.315,0.285},{0.355,0.395},{0.365,0.495}, -- 1-4: Darkshore -> Astranaar
            {0.465,0.525},{0.555,0.555},{0.645,0.585},{0.735,0.625}, -- 5-8: Astranaar -> Splintertree
            {0.735,0.745},{0.715,0.865},                             -- 9-10: Barrens pass
            {0.835,0.585},{0.915,0.555},                             -- 11-12: Azshara pass
            {0.555,0.425},{0.555,0.315},                             -- 13-14: Felwood pass
            {0.265,0.465},{0.185,0.385},                             -- 15-16: Zoram Strand
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{5,6},{6,7},{7,8},{8,9},{9,10},
            {8,11},{11,12},{6,13},{13,14},{4,15},{15,16},
        },
    },

    ["tanaris"] = {
        ids = { 71, 1446 },
        nodes = {
            {0.515,0.155},{0.515,0.225},{0.515,0.295},               -- 1-3: Thousand Needles -> Gadgetzan
            {0.595,0.325},{0.665,0.365},{0.675,0.235},               -- 4-6: Steamwheedle / Caverns of Time
            {0.465,0.385},{0.415,0.485},{0.365,0.565},{0.295,0.575}, -- 7-10: Un'Goro road
            {0.525,0.455},{0.545,0.615},{0.565,0.765},               -- 11-13: South Tanaris
        },
        edges = {
            {1,2},{2,3},{3,4},{4,5},{4,6},{3,7},{7,8},{8,9},{9,10},{3,11},{11,12},{12,13},
        },
    },
}

-- ID -> bolge anahtari eslemesi + birlestirilmis grafik onbellegi
local ID_TO_ZONE_KEY = {}
for zoneKey, data in pairs(ZONE_ROADS) do
    if data.ids then
        for i = 1, #data.ids do
            ID_TO_ZONE_KEY[data.ids[i]] = zoneKey
        end
    end
end

local builtGraphs = {}
local pathCache = nil
local lastPathComputeAt = 0

function RoadRouter:InvalidateCache(mapID)
    if mapID then
        builtGraphs[mapID] = nil
    else
        wipe(builtGraphs)
    end
    pathCache = nil
end

local function ResolveZoneData(mapID)
    local byID = ID_TO_ZONE_KEY[mapID]
    if byID and ZONE_ROADS[byID] then
        return ZONE_ROADS[byID]
    end
    local mapName = ns:GetMapName(mapID)
    if ns:IsSafeString(mapName) and mapName ~= "" then
        local low = string.lower(mapName)
        if ZONE_ROADS[low] then
            return ZONE_ROADS[low]
        end
        for zoneKey, data in pairs(ZONE_ROADS) do
            if low:find(zoneKey, 1, true) then
                return data
            end
        end
    end
    return nil
end

local function BuildGraph(mapID)
    local cached = builtGraphs[mapID]
    if cached ~= nil then
        return cached or nil
    end

    local data = ResolveZoneData(mapID)
    if not data or not data.nodes or #data.nodes < 2 then
        builtGraphs[mapID] = false
        return nil
    end

    local nodes = {}
    local adj = {}
    for i = 1, #data.nodes do
        nodes[i] = { x = data.nodes[i][1], y = data.nodes[i][2] }
        adj[i] = {}
    end

    if data.edges then
        for i = 1, #data.edges do
            local a, b = data.edges[i][1], data.edges[i][2]
            if a ~= b and adj[a] and adj[b] then
                local dx = nodes[b].x - nodes[a].x
                local dy = nodes[b].y - nodes[a].y
                local d = math.sqrt(dx * dx + dy * dy)
                table.insert(adj[a], { to = b, w = d })
                table.insert(adj[b], { to = a, w = d })
            end
        end
    end

    local graph = { nodes = nodes, adj = adj }
    builtGraphs[mapID] = graph
    return graph
end

-- Keskin 90 derece donusleri yumusak kavisli (Bezier radius) donemeclere cevirir
local function SmoothPathCorners(pts)
    if not pts or #pts < 3 then
        return pts
    end

    local out = { { x = pts[1].x, y = pts[1].y } }

    for i = 2, #pts - 1 do
        local prev = pts[i - 1]
        local curr = pts[i]
        local nxt  = pts[i + 1]

        local v1x, v1y = prev.x - curr.x, prev.y - curr.y
        local v2x, v2y = nxt.x - curr.x,  nxt.y - curr.y
        local len1 = math.sqrt(v1x * v1x + v1y * v1y)
        local len2 = math.sqrt(v2x * v2x + v2y * v2y)

        if len1 > 0.0005 and len2 > 0.0005 then
            -- Kose yaricapi: komsu segmentlerin en fazla %38'i kadar yumusatma
            local r1 = len1 * 0.38
            local r2 = len2 * 0.38
            local r = math.min(r1, r2, 0.032)

            local ax = curr.x + (v1x / len1) * r
            local ay = curr.y + (v1y / len1) * r
            local bx = curr.x + (v2x / len2) * r
            local by = curr.y + (v2y / len2) * r

            -- Kuadratik Bezier kavisi (A -> curr -> B) boyunca 4 yumusak nokta
            local steps = 3
            for s = 0, steps do
                local t = s / steps
                local omt = 1 - t
                local qx = omt * omt * ax + 2 * omt * t * curr.x + t * t * bx
                local qy = omt * omt * ay + 2 * omt * t * curr.y + t * t * by
                out[#out + 1] = { x = qx, y = qy }
            end
        else
            out[#out + 1] = { x = curr.x, y = curr.y }
        end
    end

    out[#out + 1] = { x = pts[#pts].x, y = pts[#pts].y }
    return out
end

local function YardDist(ax, ay, bx, by, mapW, mapH)
    local dx = (bx - ax) * mapW
    local dy = (ay - by) * mapH
    return math.sqrt(dx * dx + dy * dy)
end

-- Bagimsiz A* Algoritmasi ile en kisa yol dugum listesini dondurur
-- Donus: { {x=..., y=...}, ... }, isRoadPath (boolean)
function RoadRouter:FindPath(mapID, px, py, tx, ty, mapWidth, mapHeight, targetMapID)
    if not (ns:IsSafeNumber(mapID) and ns:IsSafeNumber(px) and ns:IsSafeNumber(py)
        and ns:IsSafeNumber(tx) and ns:IsSafeNumber(ty)) then
        return nil, false
    end

    if targetMapID and targetMapID ~= mapID then
        return nil, false
    end

    local w = (ns:IsSafeNumber(mapWidth) and mapWidth > 0) and mapWidth or 1000
    local h = (ns:IsSafeNumber(mapHeight) and mapHeight > 0) and mapHeight or 1000

    local directYards = YardDist(px, py, tx, ty, w, h)
    if directYards < 55 then
        return { { x = px, y = py }, { x = tx, y = ty } }, false
    end

    local now = (type(GetTime) == "function") and GetTime() or 0
    local cacheKey = string.format("%d:%d:%d:%d:%d",
        mapID, math.floor(px * 240), math.floor(py * 240), math.floor(tx * 240), math.floor(ty * 240))
    if pathCache and pathCache.key == cacheKey and (now - lastPathComputeAt) < 0.25 then
        pathCache.points[1].x = px
        pathCache.points[1].y = py
        return pathCache.points, pathCache.isRoad
    end

    local graph = BuildGraph(mapID)
    if not graph or #graph.nodes < 2 then
        local direct = { { x = px, y = py }, { x = tx, y = ty } }
        pathCache = { key = cacheKey, points = direct, isRoad = false }
        lastPathComputeAt = now
        return direct, false
    end

    local nodes = graph.nodes
    local adj = graph.adj

    -- Oyuncuya ve hedefe en yakin yol dugumlerini bul
    local startIdx, endIdx = nil, nil
    local bestStartD, bestEndD = math.huge, math.huge
    for i = 1, #nodes do
        local nd = nodes[i]
        local ds = YardDist(px, py, nd.x, nd.y, w, h)
        if ds < bestStartD then
            bestStartD = ds
            startIdx = i
        end
        local de = YardDist(tx, ty, nd.x, nd.y, w, h)
        if de < bestEndD then
            bestEndD = de
            endIdx = i
        end
    end

    if not startIdx or not endIdx or startIdx == endIdx or bestStartD > 950 or bestEndD > 950 then
        local direct = { { x = px, y = py }, { x = tx, y = ty } }
        pathCache = { key = cacheKey, points = direct, isRoad = false }
        lastPathComputeAt = now
        return direct, false
    end

    -- A* arama
    local gScore = {}
    local fScore = {}
    local cameFrom = {}
    local openSet = { [startIdx] = true }
    local closedSet = {}

    gScore[startIdx] = 0
    fScore[startIdx] = YardDist(nodes[startIdx].x, nodes[startIdx].y, nodes[endIdx].x, nodes[endIdx].y, w, h)

    local found = false
    while true do
        local current = nil
        local bestF = math.huge
        for nodeIdx in pairs(openSet) do
            local fs = fScore[nodeIdx] or math.huge
            if fs < bestF then
                bestF = fs
                current = nodeIdx
            end
        end

        if not current then break end
        if current == endIdx then
            found = true
            break
        end

        openSet[current] = nil
        closedSet[current] = true

        local neighbors = adj[current]
        if neighbors then
            local cn = nodes[current]
            for i = 1, #neighbors do
                local nb = neighbors[i].to
                if not closedSet[nb] then
                    local nn = nodes[nb]
                    local stepYards = YardDist(cn.x, cn.y, nn.x, nn.y, w, h)
                    local tentativeG = (gScore[current] or math.huge) + stepYards
                    if tentativeG < (gScore[nb] or math.huge) then
                        cameFrom[nb] = current
                        gScore[nb] = tentativeG
                        fScore[nb] = tentativeG + YardDist(nn.x, nn.y, nodes[endIdx].x, nodes[endIdx].y, w, h)
                        openSet[nb] = true
                    end
                end
            end
        end
    end

    if not found then
        local direct = { { x = px, y = py }, { x = tx, y = ty } }
        pathCache = { key = cacheKey, points = direct, isRoad = false }
        lastPathComputeAt = now
        return direct, false
    end

    local rev = {}
    local cur = endIdx
    while cur do
        table.insert(rev, cur)
        cur = cameFrom[cur]
    end

    local roadTotalYards = bestStartD + (gScore[endIdx] or 0) + bestEndD
    if roadTotalYards > directYards * 3.0 and directYards < 180 then
        local direct = { { x = px, y = py }, { x = tx, y = ty } }
        pathCache = { key = cacheKey, points = direct, isRoad = false }
        lastPathComputeAt = now
        return direct, false
    end

    local pts = { { x = px, y = py } }
    for i = #rev, 1, -1 do
        local nd = nodes[rev[i]]
        if i == #rev and #rev >= 2 then
            local nextNd = nodes[rev[i - 1]]
            if YardDist(px, py, nextNd.x, nextNd.y, w, h) >= YardDist(nd.x, nd.y, nextNd.x, nextNd.y, w, h) then
                table.insert(pts, { x = nd.x, y = nd.y })
            end
        else
            table.insert(pts, { x = nd.x, y = nd.y })
        end
    end
    table.insert(pts, { x = tx, y = ty })

    local smoothed = (#pts > 2) and SmoothPathCorners(pts) or pts
    pathCache = { key = cacheKey, points = smoothed, isRoad = (#pts > 2) }
    lastPathComputeAt = now
    return smoothed, (#pts > 2)
end

function RoadRouter:HasRoadData(mapID)
    return BuildGraph(mapID) ~= nil
end
