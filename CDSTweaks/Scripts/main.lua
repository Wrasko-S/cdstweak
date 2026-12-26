--[[
  Wrasko Tweaks – UE4SS Lua-mod for Car Dealer Simulator  (mappe: CDSTweaks)
  https://wrasko.com
  Krever UE4SS v4.0.0. Se README.md for installasjon, taster og advarsler.

  Ta sikkerhetskopi av lagringene først. Modden kan lage annonser, godta salg, bruke penger i spillet
  og fjerne biler for godt. Auto-utlegging og autosalg er AV til du slår dem på. F8 må bekreftes.

  Regler for endringer i koden:
  - Alt arbeid skal kjøres på spilltråden (every og onKey). Ikke bruk LoopAsync eller ExecuteWithDelay.
  - Ikke stol på lagrede objekter bare med IsValid(). Bruk isStill, eller finn objektet på nytt.
  - Send aldri strukturer, eller tabeller med strukturer, til spillfunksjoner. Det har krasjet spillet.
]]

------------------------------------------------------------------
-- INNSTILLINGER
------------------------------------------------------------------
local Config = {
    KundeMultiplikator      = 1.5,  -- alltid på (1.0 = vanlig spill)
    EkstraMaksKunder        = 0,    -- alltid på: ekstra ventende kunder

    BonanzaTast             = Key.NUM_ONE, -- 1 på talltastaturet (F7 er spillets feilrapport)
    BonanzaMultiplikator    = 5.0,
    BonanzaEkstraMaksKunder = 4,
    BonanzaVarighetMinutter = 10,   -- ekte minutter

    KnusTast                = Key.F8, -- skrot alle bilene på transporteren (må bekreftes)

    VisStatuslinje          = true,
    StatusTast              = Key.F6, -- skjul/vis statuslinja
    MenyTast                = Key.K,  -- åpne/lukke menyen (styres med piltastene)
    TekstVenstre            = false,  -- true = venstre kant, false = høyre kant (kan endres i menyen)
    TekstHoydeProsent       = 5,      -- 0 = øverst på skjermen, 50 = midten (kan endres i menyen)
    TekstAvstandKant        = 30.0,   -- avstand fra kanten

    SjekkOppdatering        = true,   -- se etter ny versjon på GitHub når spillet starter (false = aldri)
}

------------------------------------------------------------------
local MOD_NAME = "Wrasko Tweaks"
local VERSION = "0.33"
local TAG = "[CDSTweaks] "
local function log(msg) print(TAG .. tostring(msg) .. "\n") end

-- Alt arbeid kjøres på spilltråden. LoopAsync og arbeid direkte i tastefunksjoner kjører på en annen tråd
-- og kan ødelegge Lua-tilstanden (mulig årsak til feilen 1. desember 2026: "cannot be called with 0 parameters").
local function every(ms, name, fn)
    LoopInGameThreadWithDelay(ms, function()
        local ok, err = pcall(fn)
        if not ok then log(name .. " feil: " .. tostring(err)) end
    end)
end

local function onKey(key, name, fn)
    local function run()
        local ok, err = pcall(fn)
        if not ok then log(name .. " feil: " .. tostring(err)) end
    end
    RegisterKeyBind(key, function() ExecuteInGameThread(run) end)
end

-- Blueprint-klasser er ikke lastet når modden starter, så hooks må prøves på nytt til de lykkes
local lateHooks = {}
local function lateHook(path, callback)
    local hook = { path = path, callback = callback, done = false }
    lateHooks[#lateHooks + 1] = hook
    return hook
end

-- En lagret referanse kan ende opp med å peke på et annet objekt når spillet har slettet det gamle,
-- og IsValid() kan likevel svare true. Sjekk derfor alltid at navnet fortsatt stemmer.
local function isStill(obj, fullName)
    if not obj or not fullName then return false end
    local ok, same = pcall(function() return obj:IsValid() and obj:GetFullName() == fullName end)
    return ok and same == true
end

local origDelay = nil
local bonanzaUntil = 0
local maxHookSeen = false

------------------------------------------------------------------
-- STATUSLINJE PÅ SKJERMEN
------------------------------------------------------------------
local hud = { widget = nil, text = nil, flash = nil, flashUntil = 0, hidden = not Config.VisStatuslinje }

-- Fest teksten til venstre eller høyre kant. Kan endres i menyen mens spillet går.
local function hudIsOurs()
    return isStill(hud.widget, hud.widgetName) and isStill(hud.text, hud.textName) and isStill(hud.slot, hud.slotName)
end

local function placeHud()
    if not isStill(hud.slot, hud.slotName) then return end
    local ok, err = pcall(function()
        local x = Config.TekstVenstre and 0.0 or 1.0
        local y = Config.TekstHoydeProsent / 100
        hud.slot:SetAnchors({ Minimum = { X = x, Y = y }, Maximum = { X = x, Y = y } })
        hud.slot:SetAlignment({ X = x, Y = 0.0 })
        hud.slot:SetPosition({ X = Config.TekstVenstre and Config.TekstAvstandKant or -Config.TekstAvstandKant, Y = 0.0 })
    end)
    if not ok then log("Kunne ikke plassere teksten: " .. tostring(err)) end
end

local function makeHud()
    if hudIsOurs() then
        -- Når en lagring lastes kan spillet fjerne teksten fra skjermen uten at objektet slettes
        if not hud.widget:IsInViewport() then
            hud.widget:AddToViewport(100)
            placeHud()
            log("HUD var borte fra skjermen og er vist igjen. Synlig nå: " .. tostring(hud.widget:IsInViewport()))
        end
        return true
    end
    log("Lager HUD" .. (hud.widget and " på nytt, den gamle er borte" or ""))
    hud.widget, hud.text, hud.slot = nil, nil, nil
    local ok, err = pcall(function()
        local gi = FindFirstOf("GameInstance")
        local UserWidget = StaticFindObject("/Script/UMG.UserWidget")
        local WidgetTree = StaticFindObject("/Script/UMG.WidgetTree")
        local Canvas     = StaticFindObject("/Script/UMG.CanvasPanel")
        local TextBlock  = StaticFindObject("/Script/UMG.TextBlock")

        local w = StaticConstructObject(UserWidget, gi, FName("CDSTweaks_HUD"))
        w.WidgetTree = StaticConstructObject(WidgetTree, w, FName("CDSTweaks_Tree"))
        local canvas = StaticConstructObject(Canvas, w.WidgetTree, FName("CDSTweaks_Canvas"))
        w.WidgetTree.RootWidget = canvas

        local t = StaticConstructObject(TextBlock, w.WidgetTree, FName("CDSTweaks_Text"))
        local slot = canvas:AddChildToCanvas(t)
        slot:SetAutoSize(true)
        hud.slot, hud.slotName = slot, slot:GetFullName()
        placeHud()
        pcall(function() t.Font.Size = 14 end)
        pcall(function() t:SetShadowOffset({ X = 1.0, Y = 1.0 }) end)

        w:AddToViewport(100)
        hud.widget, hud.text = w, t
        hud.widgetName, hud.textName = w:GetFullName(), t:GetFullName()
    end)
    if not ok then log("Kunne ikke lage statuslinje: " .. tostring(err)) end
    return ok
end

local function setColor(r, g, b)
    pcall(function()
        hud.text:SetColorAndOpacity({ SpecifiedColor = { R = r, G = g, B = b, A = 1.0 }, ColorUseRule = 0 })
    end)
end

local function flash(msg, seconds)
    hud.flash = msg
    hud.flashUntil = os.time() + (seconds or 5)
    log(msg)
end

local menu = { open = false, index = 1, render = nil } -- fylles ut nederst i filen

------------------------------------------------------------------
-- OPPDATERINGSSJEKK
-- Ved oppstart henter curl (følger med Windows) siste publiserte release fra GitHub til en fil i TEMP.
-- "start /b" gjør at spillet ikke venter på nettet; filen leses av en løkke på spilltråden.
-- Pre-releases og utkast teller ikke, så bare versjoner som er lagt ut ordentlig varsles.
------------------------------------------------------------------
local update = { file = nil, deadline = 0, newer = nil, showUntil = nil, done = true }

local function versionNumbers(s)
    local t = {}
    for n in tostring(s):gmatch("%d+") do t[#t + 1] = tonumber(n) end
    return t
end

local function isNewer(a, b) -- er a nyere enn b?
    local x, y = versionNumbers(a), versionNumbers(b)
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p > q end
    end
    return false
end

local function startUpdateCheck()
    if not Config.SjekkOppdatering then return end
    local tmp = os.getenv("TEMP") or os.getenv("TMP")
    if not tmp then log("Oppdateringssjekk: fant ikke TEMP-mappen"); return end
    update.file = tmp .. "\\WraskoTweaks_latest.json"
    os.remove(update.file)
    local cmd = string.format('start "" /b curl.exe -s -m 15 -o "%s" https://api.github.com/repos/Wrasko-S/cdstweak/releases/latest', update.file)
    local ok, err = pcall(os.execute, cmd)
    if not ok then log("Oppdateringssjekk: kunne ikke starte curl: " .. tostring(err)); return end
    update.deadline = os.time() + 30
    update.done = false
    log("Oppdateringssjekk startet")
end

local function pollUpdateCheck()
    if update.done then return end
    local f = io.open(update.file, "r")
    local body = f and f:read("a")
    if f then f:close() end
    local tag = body and body:match('"tag_name"%s*:%s*"([^"]+)"')
    if tag then
        update.done = true
        os.remove(update.file)
        if isNewer(tag, VERSION) then
            update.newer = tag:gsub("^[vV]", "")
            log("Oppdateringssjekk: ny versjon " .. tag .. " finnes (har v" .. VERSION .. ")")
        else
            log("Oppdateringssjekk: siste versjon er " .. tag .. ", ingenting nytt")
        end
    elseif body and body:match('"message"%s*:%s*"[^"]+"') then -- f.eks. "Not Found" når ingen release er publisert
        update.done = true
        os.remove(update.file)
        log("Oppdateringssjekk: GitHub svarte " .. body:match('"message"%s*:%s*"([^"]+)"'))
    elseif os.time() > update.deadline then
        update.done = true
        os.remove(update.file)
        log("Oppdateringssjekk: fikk ikke svar fra GitHub (" .. (body and #body or 0) .. " byte)")
    end
end

local function updateHud()
    if hud.hidden and not menu.open then
        if hudIsOurs() then hud.widget:SetVisibility(2) end
        return
    end
    if not makeHud() then return end
    hud.widget:SetVisibility(4) -- SelfHitTestInvisible

    local now = os.time()
    local line, r, g, b
    if now < bonanzaUntil then
        local left = bonanzaUntil - now
        line = string.format("● %s v%s  SALES BOOST x%g  (%d:%02d left)", MOD_NAME, VERSION, Config.BonanzaMultiplikator, left // 60, left % 60)
        r, g, b = 1.0, 0.6, 0.1
    else
        line = string.format("● %s v%s", MOD_NAME, VERSION)
        r, g, b = 0.3, 1.0, 0.3
    end
    if update.newer then
        -- Står i hovedmenyen og så 1 minutt etter at en lagring er lastet (kundesystemet finnes bare i spillet)
        if not update.showUntil then
            local cs = FindFirstOf("CustomerSystem_C")
            if cs and cs:IsValid() then update.showUntil = now + 60 end
        end
        if not update.showUntil or now < update.showUntil then line = line .. "\nUpdate available: v" .. update.newer end
    end
    if hud.flash and now < hud.flashUntil then
        line = line .. "\n" .. hud.flash
        r, g, b = 1.0, 0.85, 0.2
    end
    if menu.open and menu.render then
        local ok, txt = pcall(menu.render)
        line = line .. "\n\n" .. (ok and txt or ("Menu error: " .. tostring(txt)))
        r, g, b = 1.0, 1.0, 1.0
    end
    hud.text:SetText(FText(line))
    setColor(r, g, b)
end

-- Kjører updateHud og logger hver ny feil én gang (den kjøres hvert sekund)
local lastHudError = nil
local function safeUpdateHud()
    local ok, err = pcall(updateHud)
    err = not ok and tostring(err) or nil
    if err and err ~= lastHudError then log("HUD-feil: " .. err) end
    lastHudError = err
end

------------------------------------------------------------------
-- KUNDER
------------------------------------------------------------------
local function factors()
    if os.time() < bonanzaUntil then return Config.BonanzaMultiplikator, Config.BonanzaEkstraMaksKunder end
    return Config.KundeMultiplikator, Config.EkstraMaksKunder
end

local function applyCustomers()
    local cs = FindFirstOf("CustomerSystem_C")
    if not (cs and cs:IsValid()) then origDelay = nil; return end
    if origDelay == nil then
        origDelay = cs.TrySpawnMinutesDelay
        log("Fant kundesystem. Original TrySpawnMinutesDelay=" .. tostring(origDelay))
    end
    local mult = math.max(0.01, (factors()))
    local d = origDelay / mult
    if math.type(origDelay) == "integer" then d = math.max(1, math.floor(d + 0.5)) end
    if cs.TrySpawnMinutesDelay ~= d then cs.TrySpawnMinutesDelay = d end
end

-- Maks antall kunder: legg ekstra på returverdien fra GetClientMaxAmount (etter at spillet har regnet den ut)
lateHook("/Game/CarDealerSim/Mechanics/CustomerSystem/CustomerSystem.CustomerSystem_C:GetClientMaxAmount",
        function(self, Amount)
            local _, extra = factors()
            local ok, v = pcall(function() return Amount:get() end)
            if not maxHookSeen then maxHookSeen = true; log("GetClientMaxAmount fanget, verdi=" .. tostring(v)) end
            if ok and type(v) == "number" and extra ~= 0 then Amount:set(v + extra) end
        end)

------------------------------------------------------------------
-- DYPE LOMMER: flere plasser i inventaret
-- BP_InventoryComp_C:GetCapacity returnerer alltid 25. Inventarvinduet og spillets egen sjekk for
-- fullt inventar spør GetCapacity, så returverdien byttes etter at spillet har regnet den ut.
-- 25 = vanlig spill. Lageret (BPC_PlayerStorage) har sin egen GetCapacity og røres ikke.
------------------------------------------------------------------
local Pockets = { Plasser = 25 }
local pocketHookSeen = false
lateHook("/Game/CarDealerSim/Inventory/Items/BP_InventoryComp.BP_InventoryComp_C:GetCapacity",
        function(self, Capacity)
            local ok, v = pcall(function() return Capacity:get() end)
            if not pocketHookSeen then pocketHookSeen = true; log("GetCapacity fanget, verdi=" .. tostring(v)) end
            if ok and type(v) == "number" and Pockets.Plasser > v then Capacity:set(Pockets.Plasser) end
        end)

-- Automatiseringen: bare observasjon foreløpig. Logger hva plassene svarer, én gang per plass og svar.
-- Sonetype (E_AutomationZoneType): 0 foto, 1 lakk, 2 vask, 3 karosseri, 4 mekaniker, 5 kompressor, 6 bensin.
local canRunSeen = {}
lateHook("/Game/CarDealerSim/OfficeAutomation/BP_ParkingSlot_Automation.BP_ParkingSlot_Automation_C:CanRunAutomatedWork",
        function(self, Task, CanRun)
            local ok, info = pcall(function()
                return string.format("type=%s svar=%s plass=%s", tostring(self:get().ZoneType), tostring(CanRun:get()),
                    self:get():GetFName():ToString())
            end)
            local key = ok and info or ("feil: " .. tostring(info))
            if not canRunSeen[key] then canRunSeen[key] = true; log("AUTOMASJON sjekk " .. key) end
        end)

------------------------------------------------------------------
-- VENT MED MEKANIKEREN NÅR DELER MANGLER (A: enkel pause)
-- Roboten spør BP_AutomationRoboticManager_C:IsVehicleTempBannedFromAutomation(CarID) når den henter
-- en bil. Skal bilen til mekanikerverkstedet, og varehuset har for få hele (100 %) av en vanlig deltype,
-- svarer modden "utestengt". Da blir bilen stående til delene er på lager. Ingenting annet endres.
------------------------------------------------------------------
local MechPause = { Vent = false }
-- Sperre ved inngangen (når bilen legges inn) er av: den slapp inn så mange biler som du hadde deler til 3-4 av.
-- Pausen skjer i stedet når bilens tur kommer, i IsZoneValidTaskTarget (se under).
local ENTRY_GATE = false
-- Hvor mange hele som trengs for én bil i verste fall. Automatiseringen bruker de beste delene på lageret,
-- også slitte, så det må finnes nok hele til en hel bil, ellers kan den få slitte deler.
local MECH_PARTS = { Battery = 1, BrakeClips = 4, BrakeDisc = 4, CatalyticConverter = 1, Clutch = 1, Engine = 1,
                     ExhaustManifold = 1, ExhaustMuffler = 1, ExhaustResonator = 1, FrontShockAbsorber = 2,
                     RearShockAbsorber = 2, SupsensionArmPin = 2, TailPipe = 1 }
local STEPS_FIELD = "AutomationSteps_27_0221BC0D4E10347AB0441B8870E085AC"
local MECH_FIELD = "MechanicalWorkshop_1_9F7E1BF249EC30789F3EB5903A30ED9A"
local partsCache = { at = -100, missing = {} }
local mechNote = {}

-- Hele deler (100 %) som faktisk ligger i varehuset, per deltype. Varehuset (BC_ItemContainer) har
-- Items = stabler (BP_ItemStack) med ItemClass og ItemInstances. Låste stabler (TransferLocked) telles ikke.
-- NB: en dels "outer" sier ikke om den ligger på lager: deler som er tatt ut eller montert beholder den.
local function wholePartsInStorage()
    local counts = {}
    local gm = FindFirstOf("BP_GameMode_C")
    local storage = gm and gm:IsValid() and gm.BPC_PlayerStorage
    if not (storage and storage:IsValid()) then error("could not find the warehouse") end
    storage.Items:ForEach(function(_, s)
        local stack = s:get()
        if not (stack and stack:IsValid()) or stack.TransferLocked == true then return end
        local cls = stack.ItemClass
        local name = cls and cls:IsValid() and cls:GetFName():ToString()
        local base = name and name:match("^BP_Product_CarPart_(%w+)_C$") -- Sport/Race-deler har _ og telles ikke
        if not base then return end
        stack.ItemInstances:ForEach(function(_, it)
            local item = it:get()
            if item and item:IsValid() and type(item.Durability) == "number" and item.Durability >= 0.999 then
                counts[base] = (counts[base] or 0) + 1
            end
        end)
    end)
    return counts
end

-- SIKRINGER. Bilens sikringer ligger i VehicleInfoObject.FusesState: kart med S_VehicleFuseState
-- {Installed, Durability, Power}. Power er E_FusePower: 0=5A, 1=10A, 2=15A, 3=20A, 4=25A, 5=30A, 6=40A, 7=50A, 8=60A.
-- På lager er én BP_Product_Fuse<ampere>_C én sikring (10 per stabel).
local FUSE_AMPS = { [0] = 5, 10, 15, 20, 25, 30, 40, 50, 60 }
local fuseReadWarned = false
local F_INSTALLED = "Installed_1_FE67A71B41D0DCCFF9FF5BA9AB7E9E54"
local F_DURABILITY = "Durability_5_E5CEF82A49BAFF9F95BAEAB8DB143B18"
local F_POWER = "Power_9_1FE08BD746ED33BD078DEC9CB08154C1"
local F_PARTID = "PartID_14_43E0C71045F6642C694B38B4135E891E"
local TASK_CARID = "CarID_12_63F91AAE40ABB60AF7A71A9D842688B8"

-- Hele sikringer i varehuset per ampere
local function wholeFusesInStorage()
    local counts = {}
    local gm = FindFirstOf("BP_GameMode_C")
    local storage = gm and gm:IsValid() and gm.BPC_PlayerStorage
    if not (storage and storage:IsValid()) then error("could not find the warehouse") end
    storage.Items:ForEach(function(_, s)
        local stack = s:get()
        if not (stack and stack:IsValid()) or stack.TransferLocked == true then return end
        local cls = stack.ItemClass
        local name = cls and cls:IsValid() and cls:GetFName():ToString()
        -- Klassene heter BP_Product_Fuse<ampere>_C (sett i varehuset 4. des. 2026)
        local amps = name and tonumber(name:match("^BP_Product_Fuse(%d+)_C$") or name:match("^BP_ProductFusePack(%d+)_C$"))
        if not amps then return end
        stack.ItemInstances:ForEach(function(_, it)
            local item = it:get()
            if item and item:IsValid() and type(item.Durability) == "number" and item.Durability >= 0.999 then
                counts[amps] = (counts[amps] or 0) + 1
            end
        end)
    end)
    return counts
end

-- Sikringer bilen må ha nye av, per ampere (mangler eller ikke 100 %)
local function fuseNeeds(info)
    local needs, total, detail = {}, 0, {}
    info.FusesState:ForEach(function(_, v)
        local st = v:get()
        local installed, d, p = st[F_INSTALLED], st[F_DURABILITY], st[F_POWER]
        if installed ~= true or type(d) ~= "number" or d < 0.999 then
            local amps = FUSE_AMPS[p] or ("?" .. tostring(p))
            needs[amps] = (needs[amps] or 0) + 1
            total = total + 1
            detail[#detail + 1] = string.format("%sA %s %s", tostring(amps),
                installed == true and "inne" or "mangler", type(d) == "number" and string.format("%.3f", d) or "?")
        end
    end)
    return needs, total, table.concat(detail, ", ")
end

local function findVehicleInfo(carId)
    for _, info in ipairs(FindAllOf("BP_VehicleInfoObject_C") or {}) do
        if info:IsValid() then
            local ok, id = pcall(function()
                local v = info.CarId
                return type(v) == "string" and v or v:ToString()
            end)
            if ok and id == carId then return info end
        end
    end
    return nil
end

-- Slitte deler på bilen (for B senere): "PartID 0.63"
local function wornParts(info)
    local list = {}
    info.CarParts:ForEach(function(k, v)
        local st = v:get()
        local d = st[F_DURABILITY]
        if st[F_INSTALLED] ~= true or type(d) ~= "number" or d < 0.999 then
            local id = st[F_PARTID]
            list[#list + 1] = string.format("%s %s", id and id:ToString() or k:get():ToString(),
                type(d) == "number" and string.format("%.2f", d) or "?")
        end
    end)
    return list
end

-- Deltyper med for få hele i varehuset til én bil (sjekkes høyst hvert 2. sekund)
local function missingParts()
    if os.time() - partsCache.at < 2 then return partsCache.missing end
    local counts = wholePartsInStorage()
    local missing = {}
    local names = {}
    for name in pairs(MECH_PARTS) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local need, whole = MECH_PARTS[name], counts[name] or 0
        if whole < need then missing[#missing + 1] = string.format("%s (%d/%d)", name, whole, need) end
    end
    partsCache.at, partsCache.missing = os.time(), missing
    return missing
end

-- true hvis bilens automatisering skal innom mekanikerverkstedet, nil hvis ukjent
local function taskNeedsMechanic(arm, carId)
    local found = nil
    for _, mapName in ipairs({ "AUTOMATION TASKS MAP", "UndergroundAutomationTasks" }) do
        pcall(function()
            arm[mapName]:ForEach(function(k, v)
                if found == nil and k:get():ToString() == carId then
                    local steps = v:get()[STEPS_FIELD]
                    local flag = steps and steps[MECH_FIELD]
                    if type(flag) == "boolean" then found = flag end
                end
            end)
        end)
        if found ~= nil then break end
    end
    return found
end

lateHook("/Game/CarDealerSim/OfficeAutomation/BP_AutomationRoboticManager.BP_AutomationRoboticManager_C:IsVehicleTempBannedFromAutomation",
        function(self, CarId, IsBanned)
            if not MechPause.Vent or not ENTRY_GATE then return end
            local ok, err = pcall(function()
                if IsBanned:get() == true then return end
                local carId = CarId:get():ToString()
                local needs = taskNeedsMechanic(self:get(), carId)
                if mechNote["seen:" .. carId] ~= tostring(needs) then
                    mechNote["seen:" .. carId] = tostring(needs)
                    log("MEKANIKER sjekker " .. carId:sub(1, 8) .. ": skal til mekaniker=" .. tostring(needs))
                end
                -- Spørsmålet stilles når bilen legges inn i automatiseringen, før oppgaven finnes (nil).
                -- Da vet vi ikke om den skal til mekanikeren, så den stoppes også (ønsket: heller stoppe alt).
                if needs == false then return end
                local missing = missingParts()
                if #missing == 0 then
                    if mechNote[carId] then log("MEKANIKER " .. carId:sub(1, 8) .. " får kjøre, delene er på lager"); mechNote[carId] = nil end
                    return
                end
                IsBanned:set(true)
                local list = table.concat(missing, ", ")
                if mechNote[carId] ~= list then
                    mechNote[carId] = list
                    log("MEKANIKER venter med " .. carId:sub(1, 8) .. ": ingen hele " .. list)
                    flash("Mechanic awaits parts.", 8)
                end
            end)
            if not ok then log("MEKANIKER feil: " .. tostring(err)) end
        end)

-- Når bilens tur kommer: manageren spør IsZoneValidTaskTarget(oppgave, sone, sonetype, ut bWanted, ut bAndCanRun)
-- for hver sone. Sonetype 4 er mekanikerverkstedet. Mangler hele deler, settes bAndCanRun til false:
-- bilen er fortsatt ønsket der, men må vente. bWanted røres ikke, ellers ville den hoppet over mekanikeren.
local zoneSeen = {}
lateHook("/Game/CarDealerSim/OfficeAutomation/BP_AutomationRoboticManager.BP_AutomationRoboticManager_C:IsZoneValidTaskTarget",
        function(self, Task, Zone, ZoneType, Wanted, CanRun)
            local ok, err = pcall(function()
                local zt = ZoneType:get()
                local wanted, canRun = Wanted:get(), CanRun:get()
                local key = string.format("type=%s wanted=%s canrun=%s", tostring(zt), tostring(wanted), tostring(canRun))
                if not zoneSeen[key] then zoneSeen[key] = true; log("AUTOMASJON sone-sjekk " .. key) end
                if not MechPause.Vent or zt ~= 4 or wanted ~= true or canRun ~= true then return end
                local missing = {}
                for _, m in ipairs(missingParts()) do missing[#missing + 1] = m end
                local carId = "?"
                -- Sikringer sjekkes per bil: har lageret hele sikringer av de størrelsene akkurat denne bilen trenger?
                local okCar, errCar = pcall(function()
                    carId = Task:get()[TASK_CARID]
                    carId = type(carId) == "string" and carId or (carId and carId:ToString()) or "?"
                    local info = carId and findVehicleInfo(carId)
                    if not info then
                        if mechNote.noinfo ~= carId then mechNote.noinfo = carId; log("MEKANIKER fant ikke bilen " .. tostring(carId)) end
                        return
                    end
                    local needs = fuseNeeds(info)
                    local stock = wholeFusesInStorage()
                    for amps, n in pairs(needs) do
                        local have = stock[amps] or 0
                        if have < n then missing[#missing + 1] = string.format("Fuse %sA (%d/%d)", tostring(amps), have, n) end
                    end
                    if not mechNote["worn:" .. carId] then
                        mechNote["worn:" .. carId] = true
                        local okWorn, worn = pcall(wornParts, info)
                        if okWorn then
                            log("MEKANIKER bil " .. carId:sub(1, 8) .. " slitte deler: " .. table.concat(worn, ", "))
                        elseif not mechNote.wornWarned then
                            mechNote.wornWarned = true
                            log("MEKANIKER kunne ikke lese bilens deler (kun logging): " .. tostring(worn))
                        end
                    end
                end)
                if not okCar then log("MEKANIKER bil-feil: " .. tostring(errCar)) end
                -- Én melding per bil når den begynner å vente eller mangler noe nytt, ikke ved hver sjekk
                local key = "wait:" .. carId
                if #missing == 0 then
                    if mechNote[key] then log("MEKANIKER " .. carId:sub(1, 8) .. " får kjøre, delene er på lager"); mechNote[key] = nil end
                    return
                end
                CanRun:set(false)
                local list = table.concat(missing, ", ")
                if mechNote[key] ~= list then
                    local first = mechNote[key] == nil
                    mechNote[key] = list
                    log("MEKANIKER " .. carId:sub(1, 8) .. " venter: ingen hele " .. list)
                    if first then flash("Mechanic awaits parts.", 8) end -- detaljene står i loggen
                end
            end)
            if not ok then log("MEKANIKER sone-feil: " .. tostring(err)) end
        end)

-- Større varehus: BPC_PlayerStorage_C:GetCapacity regner ut plassen fra oppgraderingsnivået.
-- Svaret ganges med valget i menyen (1 = vanlig spill).
local Storage = { Ganger = 1 }
local storageHookSeen = false
lateHook("/Game/CarDealerSim/Mechanics/Storage/BPC_PlayerStorage.BPC_PlayerStorage_C:GetCapacity",
        function(self, Capacity)
            local ok, v = pcall(function() return Capacity:get() end)
            if not storageHookSeen then storageHookSeen = true; log("Lager GetCapacity fanget, verdi=" .. tostring(v)) end
            if ok and type(v) == "number" and v > 0 and Storage.Ganger > 1 then
                Capacity:set(math.floor(v * Storage.Ganger))
            end
        end)

------------------------------------------------------------------
-- TRANSPORTER
------------------------------------------------------------------
local function isVehicle(a)
    if not (a and a:IsValid()) then return false end
    local VehicleBaseClass = StaticFindObject("/Game/CarDealerSim/Core/Vehicle/BP_VehicleBase.BP_VehicleBase_C")
    if VehicleBaseClass and VehicleBaseClass:IsValid() then return a:IsA(VehicleBaseClass) end
    return false -- ukjent: regn den aldri som en bil
end

-- F8 = skrot lasset på transporteren. Koden ligger lenger ned.
local crushTest = nil
local crushJob = nil -- satt mens skrotingen pågår

onKey(Config.KnusTast, "F8", function()
    if not crushTest then return end
    local ok, err = pcall(crushTest)
    if not ok then
        log("SKROT feil: " .. tostring(err))
        flash("Scrapping error. Check the game and UE4SS.log.", 8)
    end
end)

------------------------------------------------------------------
-- HURTIGTASTER OG LØKKE
------------------------------------------------------------------
onKey(Config.BonanzaTast, "Bonanza-tast", function()
    if os.time() < bonanzaUntil then bonanzaUntil = 0; flash("Sales boost OFF.", 4)
    else bonanzaUntil = os.time() + Config.BonanzaVarighetMinutter * 60; flash("Sales boost ON!", 4) end
    pcall(applyCustomers)
    safeUpdateHud()
end)

onKey(Config.StatusTast, "Status-tast", function()
    hud.hidden = not hud.hidden
    safeUpdateHud()
end)

every(1000, "HUD-løkke", function()
    pcall(applyCustomers)
    pcall(pollUpdateCheck)
    if bonanzaUntil ~= 0 and os.time() >= bonanzaUntil then bonanzaUntil = 0; flash("Sales boost finished.", 6) end
    safeUpdateHud()
end)

------------------------------------------------------------------
-- OPPTAKSMODUS (midlertidig, for å lære spillets funksjoner)
-- Logger hva spillet gjør når du legger ut en bil eller bestiller i nettbutikken,
-- og F10 skriver funksjonssignaturer til UE4SS.log. Endrer ingenting.
------------------------------------------------------------------
local function describe(v)
    local ok, val = pcall(function() return v:get() end)
    if not ok then val = v end
    local t = type(val)
    if t == "userdata" then
        local okA, arr = pcall(function()
            if val.GetArrayNum then
                local items = {}
                val:ForEach(function(i, e)
                    local okE, ev = pcall(function() return e:get() end)
                    local s = tostring(okE and ev or e)
                    pcall(function()
                        if type(ev) == "userdata" and ev.IsValid and ev:IsValid() then s = ev:GetFullName()
                        elseif type(ev) == "userdata" and ev.ToString then s = ev:ToString() end
                    end)
                    items[#items + 1] = s
                end)
                return "[" .. val:GetArrayNum() .. "] " .. table.concat(items, " | ")
            end
        end)
        if okA and arr then return arr end
        local ok2, s = pcall(function()
            if val.IsValid and val:IsValid() then return val:GetFullName() end
            if val.ToString then return val:ToString() end
            return tostring(val)
        end)
        return ok2 and s or tostring(val)
    end
    return tostring(val)
end

local RecordHooks = {
    "/Game/CarDealerSim/Core/Game/BP_DeliveryManager.BP_DeliveryManager_C:AddItemToCart",
    "/Game/CarDealerSim/Core/Game/BP_DeliveryManager.BP_DeliveryManager_C:AddNewOrder",
    "/Game/CarDealerSim/Core/Game/BP_DeliveryManager.BP_DeliveryManager_C:CheckOrderAndSendTruck",
    "/Game/CarDealerSim/Objects/Shop/ShopOnlineUI/WBP_Cart.WBP_Cart_C:PayForOrder",
    -- Salg: i butikken og på nettet (bare lesing)
    "/Game/CarDealerSim/Mechanics/NPC/Negotiations/BP_NegotiationComp.BP_NegotiationComp_C:StartSellingNegotiationsNew",
    "/Game/CarDealerSim/Mechanics/NPC/Negotiations/BP_NegotiationComp.BP_NegotiationComp_C:ButtonAcceptNew",
    "/Game/CarDealerSim/Mechanics/NPC/Negotiations/BP_NegotiationComp.BP_NegotiationComp_C:SellCarNew",
    "/Game/CarDealerSim/Mechanics/NPC/Negotiations/BP_NegotiationComp.BP_NegotiationComp_C:EndSellingNegotiationsNew",
    "/Game/CarDealerSim/Mechanics/OnlineNegotiations/BPC_OnlineNegotiations.BPC_OnlineNegotiations_C:SubmitOnlineSellingNegotiation",
    "/Game/CarDealerSim/Mechanics/OnlineNegotiations/BPC_OnlineNegotiations.BPC_OnlineNegotiations_C:AcceptOnlineNegotiation",
    "/Game/CarDealerSim/Mechanics/OnlineNegotiations/BPC_OnlineNegotiations.BPC_OnlineNegotiations_C:AcceptSellingNegotiation",
}
local hooked = {}

-- Feltene i S_OnlineNegotiationData som trengs for å forstå et nettsalg
local OnlineFields = {
    "NegotiationID_46_112EE199405291F2C3137FB097FB77A0",
    "CarID_2_7E082E2C4DC72E4A3D479B967C2FA0F8",
    "OnlineNegotiationType_20_1A37C82F41DA62B3173F02B3908164CF",
    "OnlineNegotiationStatus_38_672E22A74DF2C3767F125EA2BA5D4B08",
    "SaleType_49_E05C7F374549C5F704569CA133ED745B",
    "InitialPrice_23_EC51228A4E62B29A8BDEA0863CE0A135",
    "ClientLastOfferPrice_11_90C228524B19C8C9553663B480F047AF",
    "PlayerLastOfferPrice_13_6C414D134C15DF65DB84769F9DE5762E",
    "MinimalPrice_25_A955481B40283B68C71D4D8B05A012CF",
}

-- Leser et nettsalg. Returnerer nil hvis verdien ikke er et nettsalg.
local function describeNegotiation(param)
    local ok, text = pcall(function()
        local data = param:get()
        if type(data) ~= "userdata" or type(data[OnlineFields[6]]) ~= "number" then return nil end
        local parts = {}
        for _, field in ipairs(OnlineFields) do
            local okField, value = pcall(function() return describe(data[field]) end)
            parts[#parts + 1] = field:match("^(%a+)") .. "=" .. (okField and value or "?")
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end)
    return ok and text or nil
end

-- Fylles ut lenger ned: leser salgskomponenten til kunden og pengene dine
local describeSale = nil

local function tryRegisterRecordHooks()
    for _, path in ipairs(RecordHooks) do
        if not hooked[path] then
            local ok = pcall(function()
                RegisterHook(path, function(self, ...)
                    local parts = {}
                    for i, p in ipairs({ ... }) do
                        parts[#parts + 1] = string.format("#%d=%s", i, describeNegotiation(p) or describe(p))
                    end
                    log("OPPTAK " .. path:match(":(.+)$") .. "  " .. table.concat(parts, "  "))
                    if describeSale and path:find("Negotiation", 1, true) then
                        local okSale, text = pcall(describeSale, self, path)
                        log("SALG " .. (okSale and text or ("feil: " .. tostring(text))))
                    end
                end)
            end)
            if ok then hooked[path] = true; log("Opptak aktivt for " .. path:match(":(.+)$")) end
        end
    end
end

every(5000, "Hook-løkke", function()
    pcall(tryRegisterRecordHooks)
    for _, h in ipairs(lateHooks) do
        if not h.done and pcall(RegisterHook, h.path, h.callback) then
            h.done = true
            log("Hook aktiv: " .. h.path:match(":(.+)$"))
        end
    end
end)

local function dumpFunction(fn, label)
    local parts = {}
    pcall(function()
        fn:ForEachProperty(function(p)
            parts[#parts + 1] = p:GetFName():ToString() .. ":" .. p:GetClass():GetFName():ToString()
        end)
    end)
    log("SIG " .. label .. "(" .. table.concat(parts, ", ") .. ")")
end

local function dumpClassFunctions(cls, filter)
    if not (cls and cls:IsValid()) then return end
    local stop = { Actor = true, Object = true, ActorComponent = true, UserWidget = true,
                   GameModeBase = true, GameInstanceSubsystem = true, WorldSubsystem = true }
    local c, depth = cls, 0
    while c and c:IsValid() and depth < 4 do
        local cname = c:GetFName():ToString()
        if stop[cname] then break end
        pcall(function()
            c:ForEachFunction(function(fn)
                local n = fn:GetFName():ToString()
                if not filter or n:lower():find(filter) then dumpFunction(fn, cname .. ":" .. n) end
            end)
        end)
        c = c:GetSuperStruct()
        depth = depth + 1
    end
end

local function dumpClassProps(cls)
    if not (cls and cls:IsValid()) then return end
    local parts = {}
    pcall(function()
        cls:ForEachProperty(function(p)
            parts[#parts + 1] = p:GetFName():ToString() .. ":" .. p:GetClass():GetFName():ToString()
        end)
    end)
    log("PROPS " .. cls:GetFName():ToString() .. " { " .. table.concat(parts, ", ") .. " }")
end

onKey(Key.F10, "F10", function()
    log("===== DUMP START =====")
    local gm = FindFirstOf("BP_GameMode_C")
    if gm and gm:IsValid() then dumpClassFunctions(gm:GetClass(), "offer") end
    local dm = FindFirstOf("BP_DeliveryManager_C")
    if dm and dm:IsValid() then dumpClassFunctions(dm:GetClass(), nil) end
    local cart = FindFirstOf("WBP_Cart_C")
    if cart and cart:IsValid() then dumpClassFunctions(cart:GetClass(), "order") end
    local cms = FindFirstOf("BP_ConsumableMaterialsSub_C")
    if cms and cms:IsValid() then dumpClassFunctions(cms:GetClass(), nil); dumpClassProps(cms:GetClass()) end
    local eco = FindFirstOf("BP_EconomySystem_C")
    if eco and eco:IsValid() then dumpClassFunctions(eco:GetClass(), "money") end
    local offer = FindFirstOf("BP_VehicleOffer_C")
    if offer and offer:IsValid() then dumpClassProps(offer:GetClass()); dumpClassFunctions(offer:GetClass(), nil) end
    local veh = FindFirstOf("BP_VehicleBase_C")
    if veh and veh:IsValid() then dumpClassFunctions(veh:GetClass(), "driv") ; dumpClassFunctions(veh:GetClass(), "condition") end
    log("===== DUMP SLUTT =====")
    flash("Function dump saved to UE4SS.log", 5)
end)

------------------------------------------------------------------
-- FORBRUKSVARER: varsel, og automatisk bestilling hvis det er slått på
-- Bestillingen gjør det samme som nettbutikken (WBP_ShopOnline_CartSummary:PayForOrder):
-- én produktgjenstand per enhet i handlekurven "CarParts" -> AddNewOrder -> betal varene + DeliveryCost.
-- Butikken betaler med SpendMoneyAsTransaction, som tar en struktur. Den kan vi ikke sende, så modden
-- bruker SpendMoney: pengene trekkes, men kjøpet står ikke som egen linje i banken.
-- Variantnavn i stasjonen -> produkt: Basic=Base, Large/ExtraDurable=Large, RangePlus, EcoFriendly=Eco.
------------------------------------------------------------------
local Restock = {
    Aktiv            = true,
    Bestill          = false, -- true = bestill automatisk (menyvalg)
    BestillNaarUnder = 25,    -- bestill når antall av valgt variant er under dette
    AntallAaBestille = 50,
    VaeskeUnder      = 5,     -- olje, kjølevæske og bremsevæske: bestill når færre flasker enn dette
    VaeskeAntall     = 10,    -- antall flasker per bestilling
    SjekkSekunder    = 30,
}
-- Væsker er flasker i varehuset (BPC_PlayerStorage), slått opp med GetItemsByID.
-- ID-ene og produktene er fra WBP_Worker_FluidChange:GetBottlesFromPlayerAndStorage.
local FLUIDS = {
    { id = "EngineOil4L",  label = "Engine oil",  path = "/Game/CarDealerSim/DataAssets/Products/Fluids/BP_Product_EngineOil.BP_Product_EngineOil_C" },
    { id = "Coolant5L",    label = "Coolant",     path = "/Game/CarDealerSim/DataAssets/Products/Fluids/BP_Product_Coolant.BP_Product_Coolant_C" },
    { id = "BrakeFluid1L", label = "Brake fluid", path = "/Game/CarDealerSim/DataAssets/Products/Fluids/BP_Product_BrakeFluid.BP_Product_BrakeFluid_C" },
}
local CART_NAME = "CarParts"
local PRODUCT_DIR = "/Game/CarDealerSim/DataAssets/Products/ConsumableMaterials/"
local PRODUCT_SUFFIX = { Basic = "Base", Large = "Large", ExtraDurable = "Large", RangePlus = "RangePlus", EcoFriendly = "Eco" }
local PRODUCTS_FIELD = "Products_3_2B1030FE4C3478EE84B40C99395A9476"
local restockPending = {} -- produktklasse -> { at = os.time() } til lageret er over grensen igjen
local restockBlocked = nil

local function enumEntries(funcPath, paramName)
    local entries = {}
    pcall(function()
        local fn = StaticFindObject(funcPath)
        fn:ForEachProperty(function(p)
            if p:GetFName():ToString() == paramName then
                local e = p:GetEnum()
                e:ForEachName(function(name, value)
                    entries[#entries + 1] = { name = name:ToString(), value = value }
                end)
            end
        end)
    end)
    return entries
end

local SUB = "/Script/CarDealerSimulator.ConsumableMaterialSubsystem"
local washTypes, variants = nil, nil
local variantNames = {}
local lastRestockReport = {}

-- Produktklassen for en type og variant, f.eks. ("SandpaperPutty", "ExtraDurable") -> BP_Product_SandpaperPutty_Large_C
local function productClass(typeName, variantName)
    local suffix = PRODUCT_SUFFIX[variantName]
    if not suffix then return nil end
    local folder = suffix == "Base" and "" or (suffix .. "/")
    local name = "BP_Product_" .. typeName .. "_" .. suffix
    local path = PRODUCT_DIR .. folder .. name .. "." .. name .. "_C"
    local cls = StaticFindObject(path)
    if not (cls and cls:IsValid()) then
        pcall(LoadAsset, PRODUCT_DIR .. folder .. name)
        cls = StaticFindObject(path)
    end
    if cls and cls:IsValid() then return cls, name .. "_C" end
    return nil
end

local function loadedClass(path)
    local cls = StaticFindObject(path)
    if not (cls and cls:IsValid()) then
        pcall(LoadAsset, (path:gsub("%.[^.]+$", "")))
        cls = StaticFindObject(path)
    end
    if cls and cls:IsValid() then return cls, path:match("%.([^.]+)$") end
    return nil
end

-- Antall flasker med denne ID-en i varehuset. Inventaret telles ikke: automatiserte biler
-- (VehicleAutomationIsAutomated) henter bare fra varehuset, se GetBottlesFromPlayerAndStorage.
local function bottleCount(id)
    local total = 0
    local gm = FindFirstOf("BP_GameMode_C")
    local holders = { gm and gm:IsValid() and gm.BPC_PlayerStorage }
    for i = 1, 1 do
        local holder = holders[i]
        if not (holder and holder:IsValid()) then error("could not find the warehouse") end
        local out = {}
        holder:GetItemsByID(FName(id), false, false, out)
        local n = #out
        if n == 0 and type(out.Items) == "userdata" then
            local ok, num = pcall(function() return out.Items:GetArrayNum() end)
            if ok and type(num) == "number" then n = num end
        end
        total = total + n
    end
    return total
end

local function cartCount(dm)
    local out = {}
    dm:GetCartProducts(FName(CART_NAME), out)
    local n = #out
    if n == 0 and type(out.Products) == "userdata" then
        local ok, num = pcall(function() return out.Products:GetArrayNum() end)
        if ok and type(num) == "number" then n = num end
    end
    return n
end

-- Hvor mange av hver produktklasse som er bestilt og ennå ikke levert (i kø eller på lastebilen)
local function productsOnTheWay(dm)
    local counts = {}
    for _, field in ipairs({ "OrdersInQueue", "OrdersInDelivery" }) do
        pcall(function()
            dm[field]:ForEach(function(_, order)
                order:get()[PRODUCTS_FIELD]:ForEach(function(_, item)
                    local obj = item:get()
                    if obj and obj:IsValid() then
                        local cls = obj:GetClass():GetFName():ToString()
                        counts[cls] = (counts[cls] or 0) + 1
                    end
                end)
            end)
        end)
    end
    return counts
end

-- Bestiller alt i lista i én bestilling. Returnerer nil hvis det gikk, ellers grunnen.
local function placeRestockOrder(needs)
    local dm = FindFirstOf("BP_DeliveryManager_C")
    if not (dm and dm:IsValid()) then return "the delivery system isn't loaded" end
    local eco = FindFirstOf("BP_EconomySystem_C")
    if not (eco and eco:IsValid()) then return "the economy system isn't loaded" end
    if cartCount(dm) ~= 0 then return "your shop cart isn't empty, so nothing was ordered" end
    local cartIndex = FName(CART_NAME)
    local total, added = 0, 0
    for _, need in ipairs(needs) do
        for _ = 1, need.amount do
            local item = StaticConstructObject(need.cls, dm)
            if not (item and item:IsValid()) then error("could not create " .. need.clsName) end
            if added == 0 or need.price == nil then
                local out = {}
                item:GetBuyValue(out)
                if type(out.Value) ~= "number" or out.Value < 0 then error("could not read the price of " .. need.clsName) end
                need.price = out.Value
            end
            dm:AddItemToCart(item, 1, cartIndex)
            added = added + 1
            total = total + need.price
        end
    end
    local inCart = cartCount(dm)
    local delivery = dm.DeliveryCost
    if inCart ~= added or type(delivery) ~= "number" then
        pcall(function() dm:RemoveAllProductsFromCart(cartIndex) end)
        return string.format("the cart has %d items instead of %d. Nothing was ordered", inCart, added)
    end
    total = total + delivery
    local before = eco.PlayerMoney
    if before < total then
        pcall(function() dm:RemoveAllProductsFromCart(cartIndex) end)
        return string.format("you need $%.0f", total)
    end
    log(string.format("PÅFYLL bestiller %d varer for %.0f (frakt %.0f), penger=%.0f", added, total, delivery, before))
    dm:AddNewOrder(cartIndex)
    if cartCount(dm) ~= 0 then
        restockBlocked = "the order was not placed. Check the shop"
        return restockBlocked
    end
    eco:SpendMoney(total + 0.0)
    local paid = before - eco.PlayerMoney
    log(string.format("PÅFYLL betalt %.0f av %.0f", paid, total))
    if math.abs(paid - total) > 0.5 then restockBlocked = string.format("paid $%.0f instead of $%.0f", paid, total) end
    return nil
end

local function restockCheck()
    if not Restock.Aktiv then return end
    local cms = FindFirstOf("BP_ConsumableMaterialsSub_C")
    if not (cms and cms:IsValid()) then return end
    if not washTypes or #washTypes == 0 then
        washTypes = enumEntries(SUB .. ":GetSelectedVariant", "WashType")
        variants  = enumEntries(SUB .. ":GetConsumableQuantity", "Variant")
        for _, v in ipairs(variants) do variantNames[v.value] = v.name end
    end
    local dm = FindFirstOf("BP_DeliveryManager_C")
    local onTheWay = (Restock.Bestill and dm and dm:IsValid()) and productsOnTheWay(dm) or {}
    local needs, cartRoom = {}, 100 -- butikkens handlekurv tar 100 varer (GetCartCapacity)
    for _, wt in ipairs(washTypes) do
        if not wt.name:find("MAX") and not wt.name:find("None") then
            pcall(function()
                local sel = cms:GetSelectedVariant(wt.value)
                local selName = variantNames[sel] or tostring(sel)
                if selName:find("None") then return end
                local q = cms:GetConsumableQuantity(wt.value, sel)
                if type(q) ~= "number" then return end
                local typeName = wt.name:match("E_(%w+)$") or wt.name
                local variantName = selName:match("::(%w+)$") or selName
                local cls, clsName = productClass(typeName, variantName)
                local key = wt.name .. "/" .. selName
                local report = string.format("%s (%s): %s left", wt.name, selName, tostring(q))
                if q < Restock.BestillNaarUnder then
                    if not Restock.Bestill then
                        report = report .. " -> LOW"
                    elseif not cls then
                        report = report .. " -> can't be ordered automatically"
                    elseif restockPending[clsName] or (onTheWay[clsName] or 0) > 0 then
                        report = report .. " -> on the way"
                    elseif Restock.AntallAaBestille <= cartRoom then
                        cartRoom = cartRoom - Restock.AntallAaBestille
                        needs[#needs + 1] = { cls = cls, clsName = clsName, amount = Restock.AntallAaBestille,
                                              label = typeName .. " " .. variantName }
                        report = report .. string.format(" -> ORDER %d", Restock.AntallAaBestille)
                    end
                elseif clsName and restockPending[clsName] then
                    restockPending[clsName] = nil -- levert og satt på lager
                end
                if lastRestockReport[key] ~= report then
                    lastRestockReport[key] = report
                    log("PÅFYLL " .. report)
                    if report:find("LOW") then flash("Low stock: " .. typeName .. " " .. variantName .. " (" .. q .. " left)", 8) end
                end
            end)
        end
    end
    -- Olje, kjølevæske og bremsevæske
    for _, fluid in ipairs(FLUIDS) do
        local okFluid, errFluid = pcall(function()
            local q = bottleCount(fluid.id)
            local cls, clsName = loadedClass(fluid.path)
            local key = "fluid/" .. fluid.id
            local report = string.format("%s: %d bottles", fluid.label, q)
            if q < Restock.VaeskeUnder then
                if not Restock.Bestill then
                    report = report .. " -> LOW"
                elseif not cls then
                    report = report .. " -> can't be ordered automatically"
                elseif restockPending[clsName] or (onTheWay[clsName] or 0) > 0 then
                    report = report .. " -> on the way"
                elseif Restock.VaeskeAntall <= cartRoom then
                    cartRoom = cartRoom - Restock.VaeskeAntall
                    needs[#needs + 1] = { cls = cls, clsName = clsName, amount = Restock.VaeskeAntall, label = fluid.label }
                    report = report .. string.format(" -> ORDER %d", Restock.VaeskeAntall)
                end
            elseif clsName and restockPending[clsName] then
                restockPending[clsName] = nil
            end
            if lastRestockReport[key] ~= report then
                lastRestockReport[key] = report
                log("PÅFYLL " .. report)
                if report:find("LOW") then flash("Low stock: " .. fluid.label .. " (" .. q .. " bottles)", 8) end
            end
        end)
        if not okFluid and lastRestockReport["fluiderr/" .. fluid.id] ~= tostring(errFluid) then
            lastRestockReport["fluiderr/" .. fluid.id] = tostring(errFluid)
            log("PÅFYLL feil for " .. fluid.label .. ": " .. tostring(errFluid))
        end
    end
    -- Glem gamle bestillinger etter 45 minutter hvis de verken er på vei eller levert
    for clsName, pending in pairs(restockPending) do
        if os.time() - pending.at > 45 * 60 and (onTheWay[clsName] or 0) == 0 then restockPending[clsName] = nil end
    end
    if #needs == 0 or restockBlocked then return end
    local ok, why = pcall(placeRestockOrder, needs)
    if not ok then
        log("PÅFYLL feil: " .. tostring(why))
        restockBlocked = "unexpected error"
        why = restockBlocked
    end
    if why then
        log("PÅFYLL ikke bestilt: " .. why)
        flash("Restock: " .. why .. ".", 10)
        return
    end
    local labels = {}
    for _, need in ipairs(needs) do
        restockPending[need.clsName] = { at = os.time() }
        labels[#labels + 1] = need.amount .. " " .. need.label
    end
    flash("Restock ordered: " .. table.concat(labels, ", ") .. ".", 10)
end

every(Restock.SjekkSekunder * 1000, "Påfyll-løkke", restockCheck)

------------------------------------------------------------------
-- DRIVSTOFFTANKEN PÅ TOMTA (BP_UndergroundTankSystem_C, "UTS")
-- Tre tanker: Fuel1..3 med MaxFuel1..3. Pumpa trekker fra dem (WBP_FuelUTSWidget:DeductFuelFromUTS).
-- Når tankene til sammen er under grensen, fylles de helt opp med UTS:SetFuel(liter, indeks), som er
-- spillets egen funksjon (BI_Fuelable). Det koster literprisen på bensinstasjonen (FuelPrice i
-- WBP_FuelWidget) pluss en leveringsavgift. Betales med SpendMoney, så det blir ikke en linje i banken.
------------------------------------------------------------------
local FuelTank = { Fyll = false, UnderProsent = 25, Levering = 2000 }
local fuelTankNote, fuelTankBlocked, fuelLowSince = nil, nil, nil
local FUEL_WIDGET = "/Game/CarDealerSim/Mechanics/RepairZone/Refuel/WBP_FuelWidget"

local function fuelNote(note)
    if fuelTankNote ~= note then fuelTankNote = note; log("DRIVSTOFF " .. note) end
end

-- Literprisen på bensinstasjonen, lest fra spillets egen pumpe
local function fuelPrice()
    local path = FUEL_WIDGET .. ".Default__WBP_FuelWidget_C"
    local cdo = StaticFindObject(path)
    if not (cdo and cdo:IsValid()) then
        pcall(LoadAsset, FUEL_WIDGET)
        cdo = StaticFindObject(path)
    end
    local price = cdo and cdo:IsValid() and cdo.FuelPrice
    if type(price) ~= "number" or price <= 0 or price > 100 then return nil end
    return price
end

local function fuelTankCheck()
    if not FuelTank.Fyll or fuelTankBlocked then return end
    local uts = FindFirstOf("BP_UndergroundTankSystem_C")
    if not (uts and uts:IsValid()) then return fuelNote("fant ikke drivstofftanken (er den kjøpt, og er du i nærheten?)") end
    local fuel, max = {}, {}
    for i = 1, 3 do
        fuel[i], max[i] = uts["Fuel" .. i], uts["MaxFuel" .. i]
        if type(fuel[i]) ~= "number" or type(max[i]) ~= "number" then return fuelNote("kunne ikke lese tankene") end
    end
    local total, capacity = fuel[1] + fuel[2] + fuel[3], max[1] + max[2] + max[3]
    if capacity <= 0 then return fuelNote("tankene har ingen kapasitet") end
    local percent = total / capacity * 100
    if percent >= FuelTank.UnderProsent then
        fuelLowSince = nil
        return fuelNote(string.format("%.0f av %.0f liter (%.0f %%), tank 1/2/3: %.0f/%.0f, %.0f/%.0f, %.0f/%.0f",
            total, capacity, percent, fuel[1], max[1], fuel[2], max[2], fuel[3], max[3]))
    end
    -- Rett etter oppstart leser tanken 0 liter til lagringen er lastet, og da ville vi betalt for en full tank
    -- som spillet straks overskriver. Fyll derfor bare når tanken har vært lav i minst 2 minutter.
    if not fuelLowSince then fuelLowSince = os.time() end
    if os.time() - fuelLowSince < 120 then
        return fuelNote(string.format("lav (%.0f av %.0f liter), venter 2 min før påfylling", total, capacity))
    end
    local price = fuelPrice()
    if not price then return fuelNote("fant ikke literprisen, fyller ikke") end
    local liters = capacity - total
    local cost = liters * price + FuelTank.Levering
    local eco = FindFirstOf("BP_EconomySystem_C")
    if not (eco and eco:IsValid()) then return end
    local before = eco.PlayerMoney
    if before < cost then return fuelNote(string.format("trenger $%.0f for å fylle tanken", cost)) end
    log(string.format("DRIVSTOFF fyller %.1f liter à %.2f + levering %.0f = %.0f, penger=%.0f", liters, price, FuelTank.Levering, cost, before))
    for i = 1, 3 do
        if fuel[i] < max[i] then uts:SetFuel(max[i] + 0.0, i - 1) end
    end
    pcall(function() uts:UpdateIndicators() end)
    local after = uts.Fuel1 + uts.Fuel2 + uts.Fuel3
    if math.abs(after - capacity) > 0.5 then
        fuelTankBlocked = string.format("the tank has %.0f of %.0f liters after filling", after, capacity)
        log("DRIVSTOFF stoppet: " .. fuelTankBlocked)
        flash("Fuel tank: " .. fuelTankBlocked .. ". Nothing was paid.", 15)
        return
    end
    eco:SpendMoney(cost + 0.0)
    local paid = before - eco.PlayerMoney
    log(string.format("DRIVSTOFF betalt %.0f av %.0f", paid, cost))
    if math.abs(paid - cost) > 0.5 then fuelTankBlocked = string.format("paid $%.0f instead of $%.0f", paid, cost) end
    flash(string.format("Fuel tank refilled: %.0f liters for $%.0f (incl. $%.0f delivery).", liters, cost, FuelTank.Levering), 10)
    fuelTankNote = nil
    fuelLowSince = nil
end

every(30000, "Drivstoff-løkke", function()
    local ok, err = pcall(fuelTankCheck)
    if not ok then
        log("DRIVSTOFF feil: " .. tostring(err))
        fuelTankBlocked = "unexpected error"
    end
end)

------------------------------------------------------------------
-- AUTO-UTLEGGING FOR SALG  (v0.4: kun PRØVEMODUS – legger ikke ut noe ennå)
------------------------------------------------------------------
local function callOut(obj, fname, ...)
    local out = {}
    local args = { ... }
    args[#args + 1] = out
    local ok, ret = pcall(function() return obj[fname](obj, table.unpack(args)) end)
    return ok, out, ret
end

local function simpleProps(obj)
    local parts = {}
    pcall(function()
        obj:GetClass():ForEachProperty(function(p)
            local cls = p:GetClass():GetFName():ToString()
            if cls == "BoolProperty" or cls == "DoubleProperty" or cls == "FloatProperty" or cls == "IntProperty"
                or cls == "StrProperty" or cls == "ByteProperty" or cls == "NameProperty" or cls == "EnumProperty" then
                local n = p:GetFName():ToString()
                local ok, v = pcall(function() return obj[n] end)
                parts[#parts + 1] = n .. "=" .. (ok and describe(v) or "?")
            end
        end)
    end)
    return table.concat(parts, ", ")
end

describeSale = function(self, path)
    local eco = FindFirstOf("BP_EconomySystem_C")
    local text = "penger=" .. ((eco and eco:IsValid()) and tostring(eco.PlayerMoney) or "?")
    if path:find("BP_NegotiationComp", 1, true) then
        local comp = self:get()
        local owner = comp:GetOwner()
        text = text .. " kunde=" .. ((owner and owner:IsValid()) and owner:GetFullName() or "?") .. " felter: " .. simpleProps(comp)
    end
    return text
end

-- Leser bare: prøver spillets egne bildefunksjoner og logger hva de returnerer
local function photoDryRun(eco, carId)
    for _, fname in ipairs({ "GetPhotoCountForCar", "GetPhotosForCar", "GetPhotoTexturesForCar" }) do
        local out, out2 = {}, {}
        local ok, err = pcall(function() eco[fname](eco, carId, out) end)
        if not ok then
            local firstErr = err
            ok, err = pcall(function() eco[fname](eco, carId, out, out2) end)
            if not ok then
                log("BILDER " .. fname .. " feil: " .. tostring(firstErr) .. " / " .. tostring(err))
            end
        end
        if ok then
            local parts, firstItem = {}, nil
            for k, v in pairs(out) do
                parts[#parts + 1] = tostring(k) .. "=" .. describe(v)
                -- Listen kommer som out[1], out[2] ..., og hvert element må pakkes ut med get()
                if k == 1 then
                    local okGet, item = pcall(function() return v:get() end)
                    firstItem = okGet and item or v
                end
            end
            log("BILDER " .. fname .. ": " .. table.concat(parts, "; "))
            if fname == "GetPhotosForCar" and firstItem then
                log("BILDER   første bilde: " .. simpleProps(firstItem))
            end
        end
    end
end

local function listingDryRun()
    local eco = FindFirstOf("BP_EconomySystem_C")
    local photoCars = 0
    local slots = FindAllOf("BP_OfficeParkingSlot_C") or FindAllOf("BP_ParkingSlot_C") or {}
    log(string.format("UTLEGGING: fant %d salgsplasser", #slots))
    local gm = FindFirstOf("BP_GameMode_C")
    for _, slot in ipairs(slots) do
        pcall(function()
            local veh = slot.ParkingSlotVehicle
            if not (veh and veh:IsValid()) then return end
            local info = veh.VehicleInfoObject
            local line = "UTLEGGING plass=" .. slot:GetFName():ToString() .. " bil=" .. veh:GetFName():ToString()
            local okD, r = pcall(function() return veh:CanDriveVehicle(false) end)
            line = line .. " CanDrive=" .. (okD and tostring(r) or "feil")
            if info and info:IsValid() then
                local _, o1 = callOut(info, "GetVehicleScore"); line = line .. " score=" .. describe(o1.Score)
                -- Funksjoner med flere ut-verdier trenger én tabell per verdi
                local tScore, tDrive = {}, {}
                local okT, errT = pcall(function() info:GetTechnicalCondition(tScore, tDrive) end)
                if okT then line = line .. " teknisk=" .. describe(tScore.Score) .. " kjørbar=" .. describe(tDrive.IsDrivable)
                else log("UTLEGGING GetTechnicalCondition feil: " .. tostring(errT)) end
                local okParts, parts = callOut(info, "GetScoreForParts")
                line = line .. " deler=" .. (okParts and describe(parts.Score) or "feil")
                local _, o3 = callOut(info, "GetVehicleAdjustedPrice"); line = line .. " markedsverdi=" .. describe(o3.Value)
                local okF, fatal = pcall(function() return info:IsVehicleFatalDamaged() end)
                line = line .. " fatal=" .. (okF and tostring(fatal) or "?")
                if gm and gm:IsValid() then
                    local oOffer, oFound = {}, {}
                    local okO, errO = pcall(function()
                        gm:GetVehicleOfferByCarID(info.CarId:ToString(), oOffer, oFound)
                    end)
                    -- Found er true også for biler som ikke er lagt ut, så se på selve tilbudsobjektet
                    if okO then
                        local offer = oOffer.VehicleOffer
                        local valid = false
                        pcall(function() valid = offer and offer:IsValid() end)
                        line = line .. " found=" .. describe(oFound.Found) .. " tilbudsobjekt=" .. tostring(valid)
                        -- Bare de to første bilene som ikke er lagt ut
                        if not valid and photoCars < 2 and eco and eco:IsValid() then
                            photoCars = photoCars + 1
                            local cid = info.CarId:ToString()
                            log("BILDER bil=" .. cid)
                            local okPh, errPh = pcall(photoDryRun, eco, cid)
                            if not okPh then log("BILDER feil: " .. tostring(errPh)) end
                        end
                        if valid then
                            line = line .. " tilbudspris=" .. describe(offer.OfferPrice)
                                .. " tilbudsplass=" .. describe(offer.ParkingSlotID)
                        end
                    else log("UTLEGGING GetVehicleOfferByCarID feil: " .. tostring(errO)) end
                end
                log(line)
                log("UTLEGGING   info: " .. simpleProps(info))
            else
                log(line .. " (ingen info)")
            end
        end)
    end
end

-- Objektfeltene til et objekt, med navnet på det de peker på
local function objectProps(obj)
    local parts = {}
    pcall(function()
        obj:GetClass():ForEachProperty(function(p)
            if p:GetClass():GetFName():ToString() ~= "ObjectProperty" then return end
            local n = p:GetFName():ToString()
            pcall(function()
                local v = obj[n]
                if v and v:IsValid() then parts[#parts + 1] = n .. "=" .. v:GetFullName():match("[^%.:]+$") end
            end)
        end)
    end)
    return table.concat(parts, ", ")
end

-- KUNDEDUMP: leser bare kunder, samtaler og penger
local dumpedClasses = {}
local dumpNumber = 0

local function dumpClassOnce(obj)
    local name = obj:GetClass():GetFName():ToString()
    if dumpedClasses[name] then return end
    dumpedClasses[name] = true
    dumpClassProps(obj:GetClass())
    dumpClassFunctions(obj:GetClass(), nil)
end

local function dumpCustomers()
    local eco = FindFirstOf("BP_EconomySystem_C")
    local pc = FindFirstOf("BP_PlayerController_C")
    log(string.format("KUNDER penger=%s musepeker=%s", (eco and eco:IsValid()) and tostring(eco.PlayerMoney) or "?",
        (pc and pc:IsValid()) and tostring(pc.bShowMouseCursor) or "?"))
    for _, className in ipairs({ "CustomerSystem_C", "BP_ClientBase_C", "NPC_Buyer_C", "BP_ClientData_C", "BP_NegotiationComp_C" }) do
        local count = 0
        for _, obj in ipairs(FindAllOf(className) or {}) do
            local ok, err = pcall(function()
                if not obj:IsValid() then return end
                local full = obj:GetFullName()
                -- Hopp over maler som ikke er i bruk
                if full:find("GEN_VARIABLE", 1, true) or full:find("Default__", 1, true) then return end
                count = count + 1
                if count > 12 then return end
                log("KUNDER " .. className .. " " .. full)
                log("KUNDER   verdier: " .. simpleProps(obj))
                log("KUNDER   objekter: " .. objectProps(obj))
                dumpClassOnce(obj)
            end)
            if not ok then log("KUNDER " .. className .. " feil: " .. tostring(err)) end
        end
        log("KUNDER " .. className .. ": " .. count .. " i bruk")
    end
end

-- Logger bare typen til navngitte felter. Verdiene leses ikke.
local function logFieldTypes(label, obj, wanted)
    local found, class, depth = {}, obj:GetClass(), 0
    while class and class:IsValid() and depth < 5 do
        class:ForEachProperty(function(p)
            local n = p:GetFName():ToString()
            if wanted[n] and not found[n] then found[n] = p:GetClass():GetFName():ToString() end
        end)
        class, depth = class:GetSuperStruct(), depth + 1
    end
    for n in pairs(wanted) do log("TROFE felt " .. label .. "." .. n .. ": " .. (found[n] or "FINNES IKKE")) end
end

-- TROFÉDUMP: leser priser, grenser og trofeer. Endrer ingenting.
local function dumpTrophies()
    local crusher = FindFirstOf("BP_CarCrusher_C")
    if crusher and crusher:IsValid() then
        local costs = {}
        local ok, err = pcall(function()
            crusher.TrophyCreationCost:ForEach(function(k, v) costs[#costs + 1] = describe(k) .. "=" .. describe(v) end)
        end)
        log("TROFE priser (type=pris): " .. (ok and table.concat(costs, ", ") or ("feil: " .. tostring(err))))
        for _, n in ipairs({ "SilverThreshold", "GoldThreshold", "DiamondThreshold" }) do
            local okT, v = pcall(function() return describe(crusher[n]) end)
            log("TROFE " .. n .. "=" .. (okT and v or "feil"))
        end
        log("TROFE knuser: " .. (simpleProps(crusher):gsub("Timeline[^,]*, ", "")))
        log("TROFE knuser objekter: " .. objectProps(crusher))
        logFieldTypes("knuser", crusher, { VehicleData = true, VehicleToCrush = true, VehicleInSlot = true,
            SpawnedTrophy = true, ["Trophy Type"] = true, ["No Trophy"] = true, CrushProgressTime = true })
        local info = FindFirstOf("BP_VehicleInfoObject_C")
        if info and info:IsValid() then
            logFieldTypes("bil", info, { ModelPresetInfo = true, Color = true, ProductionYear = true, WasWreck = true })
        end
    else
        log("TROFE fant ikke knuseren")
    end
    local count = 0
    for _, trophy in ipairs(FindAllOf("BP_Trophy_BASE_C") or {}) do
        local ok, err = pcall(function()
            if not trophy:IsValid() then return end
            local full = trophy:GetFullName()
            if full:find("GEN_VARIABLE", 1, true) or full:find("Default__", 1, true) then return end
            count = count + 1
            if count > 5 then return end
            log("TROFE " .. full)
            log("TROFE   verdier: " .. simpleProps(trophy))
            log("TROFE   objekter: " .. objectProps(trophy))
            dumpClassOnce(trophy)
        end)
        if not ok then log("TROFE feil: " .. tostring(err)) end
    end
    log("TROFE trofeer lastet inn i verdenen: " .. count)
end

onKey(Key.F9, "F9", function()
    dumpNumber = dumpNumber + 1
    log("===== DUMP2 START ===== nr " .. dumpNumber)
    local ok, err = pcall(dumpCustomers)
    if not ok then log("KUNDER feil: " .. tostring(err)) end
    ok, err = pcall(dumpTrophies)
    if not ok then log("TROFE feil: " .. tostring(err)) end
    -- Automatiseringen: hvilke stasjoner er registrert, og hvilke funksjoner har de (for pause ved delemangel)
    ok, err = pcall(function()
        local arm = FindFirstOf("BP_AutomationRoboticManager_C")
        if not (arm and arm:IsValid()) then log("AUTOMASJON fant ikke manageren"); return end
        local seen = {}
        arm["ODERED AUTOMATED ZONES"]:ForEach(function(i, z)
            local zone = z:get()
            if zone and zone:IsValid() then
                local cls = zone:GetClass()
                local name = cls:GetFName():ToString()
                log(string.format("AUTOMASJON stasjon %d: %s (%s)", i, name, zone:GetFullName()))
                if not seen[name] then seen[name] = true; dumpClassFunctions(cls, "Automat") end
            end
        end)
    end)
    if not ok then log("AUTOMASJON feil: " .. tostring(err)) end
    -- Bremsedeler: hvor de ligger og hvor hele de er (for pause ved delemangel)
    ok, err = pcall(function()
        for _, cls in ipairs({ "BP_Product_CarPart_BrakeDisc_C", "BP_Product_CarPart_BrakeClips_C" }) do
            local byOuter = {}
            for _, item in ipairs(FindAllOf(cls) or {}) do
                if item:IsValid() then
                    local outer = item:GetOuter()
                    local where = outer and outer:IsValid() and outer:GetClass():GetFName():ToString() or "?"
                    local d = item.Durability
                    local key = where .. " durability=" .. (type(d) == "number" and string.format("%.2f", d) or tostring(d))
                    byOuter[key] = (byOuter[key] or 0) + 1
                end
            end
            for key, n in pairs(byOuter) do log(string.format("BREMSER %s: %d stk i %s", cls, n, key)) end
            local gm = FindFirstOf("BP_GameMode_C")
            local first = (FindAllOf(cls) or {})[1]
            if first and first:IsValid() then dumpClassProps(first:GetClass()) end
        end
    end)
    if not ok then log("BREMSER feil: " .. tostring(err)) end
    ok, err = pcall(function()
        local base = { "Battery", "BrakeClips", "BrakeDisc", "CatalyticConverter", "Clutch", "Engine", "ExhaustManifold",
                       "ExhaustMuffler", "ExhaustResonator", "FrontShockAbsorber", "Intercooler", "RearShockAbsorber",
                       "SupsensionArmPin", "TailPipe", "Windshield" }
        local whole, worn = {}, {} -- whole[klasse] = antall hele i varehuset; worn[bil-info-navn] = { "klasse 0.63", ... }
        for _, b in ipairs(base) do
            for _, suffix in ipairs({ "", "_Sport", "_Race" }) do
                local cls = "BP_Product_CarPart_" .. b .. suffix .. "_C"
                for _, item in ipairs(FindAllOf(cls) or {}) do
                    if item:IsValid() then
                        local outer = item:GetOuter()
                        local where = outer and outer:IsValid() and outer:GetClass():GetFName():ToString() or "?"
                        local d = item.Durability
                        if type(d) == "number" then
                            if where == "BPC_PlayerStorage_C" and d >= 0.999 then
                                whole[cls] = (whole[cls] or 0) + 1
                            elseif where == "BP_VehicleInfoObject_C" and d < 0.999 then
                                local key = outer:GetFullName()
                                worn[key] = worn[key] or {}
                                table.insert(worn[key], string.format("%s %.2f", cls:gsub("BP_Product_CarPart_", ""):gsub("_C$", ""), d))
                            end
                        end
                    end
                end
            end
        end
        local parts = {}
        for cls, n in pairs(whole) do parts[#parts + 1] = cls:gsub("BP_Product_CarPart_", ""):gsub("_C$", "") .. "=" .. n end
        table.sort(parts)
        log("DELER hele (etter outer, kan telle for mye): " .. table.concat(parts, ", "))
        local real, list = wholePartsInStorage(), {}
        for name, n in pairs(real) do list[#list + 1] = name .. "=" .. n end
        table.sort(list)
        log("DELER hele i varehuset (stabler): " .. table.concat(list, ", "))
        log("DELER mangler til én bil: " .. table.concat(missingParts(), ", "))
        -- Sikringer: alle stabler i varehuset med "Fuse" i klassenavnet, antall og prosent
        local gmF = FindFirstOf("BP_GameMode_C")
        gmF.BPC_PlayerStorage.Items:ForEach(function(_, s2)
            local stack = s2:get()
            if not (stack and stack:IsValid()) then return end
            local cls = stack.ItemClass
            local name = cls and cls:IsValid() and cls:GetFName():ToString() or "?"
            if not name:find("Fuse") then return end
            local n, durs = 0, {}
            stack.ItemInstances:ForEach(function(_, it)
                local item = it:get()
                n = n + 1
                if #durs < 3 and item and item:IsValid() then durs[#durs + 1] = tostring(item.Durability) end
            end)
            log(string.format("SIKRING stabel %s: %d stk, låst=%s, prosent=%s", name, n, tostring(stack.TransferLocked),
                table.concat(durs, "/")))
        end)
        local fs, fl = wholeFusesInStorage(), {}
        for a, n in pairs(fs) do fl[#fl + 1] = a .. "A=" .. n end
        log("SIKRING hele i varehuset: " .. table.concat(fl, ", "))
        local cars = 0
        for key, list in pairs(worn) do
            cars = cars + 1
            if cars <= 40 then log("DELER slitt på " .. key:match("[^.]+$") .. ": " .. table.concat(list, ", ")) end
        end
        log("DELER biler med slitte deler: " .. cars)
    end)
    -- Skilt: hvilke biler har ikke rene skilt, hvor mange skiltsett ligger i varehuset, og hva tar spillets funksjoner
    ok, err = pcall(function()
        local dirty, total = {}, 0
        for _, info in ipairs(FindAllOf("BP_VehicleInfoObject_C") or {}) do
            if info:IsValid() and info.PlayerOwned == true then
                total = total + 1
                if info.CarplateCleaned ~= true then
                    local id = info.CarId
                    id = type(id) == "string" and id or id:ToString()
                    dirty[#dirty + 1] = id:sub(1, 8) .. " (" .. tostring(info.CarplateCleaned) .. ")"
                end
            end
        end
        log(string.format("SKILT %d av %d egne biler har ikke rene skilt: %s", #dirty, total, table.concat(dirty, ", ")))
        local kits = 0
        local gm = FindFirstOf("BP_GameMode_C")
        local storage = gm and gm:IsValid() and gm.BPC_PlayerStorage
        if storage and storage:IsValid() then
            storage.Items:ForEach(function(_, sv)
                local stack = sv:get()
                local cls = stack and stack:IsValid() and stack.ItemClass
                local name = cls and cls:IsValid() and cls:GetFName():ToString() or ""
                if name:find("Carplate") then
                    stack.ItemInstances:ForEach(function() kits = kits + 1 end)
                end
            end)
        end
        log("SKILT skiltsett i varehuset: " .. kits)
        for _, path in ipairs({
            "/Game/CarDealerSim/Core/Vehicle/BP_VehicleBase.BP_VehicleBase_C:ClearCarplates",
            "/Game/CarDealerSim/Core/Vehicle/BP_VehicleBase.BP_VehicleBase_C:CanWorkerReplaceCarplates",
            "/Game/CarDealerSim/Core/Vehicle/BP_VehicleBase.BP_VehicleBase_C:CanInteractWithCarplate",
            "/Game/CarDealerSim/Mechanics/Workers/BP_Worker_BodyWorkshop.BP_Worker_BodyWorkshop_C:DoesPlayerStorageHasUsablePlates",
        }) do
            local fn = StaticFindObject(path)
            if fn and fn:IsValid() then dumpFunction(fn, path:match(":(.+)$")) else log("SKILT fant ikke " .. path:match(":(.+)$")) end
        end
    end)
    if not ok then log("SKILT feil: " .. tostring(err)) end
    if not ok then log("DELER feil: " .. tostring(err)) end
    ok, err = pcall(listingDryRun)
    if not ok then log("UTLEGGING feil: " .. tostring(err)) end
    log("===== DUMP2 SLUTT =====")
    flash("Dump " .. dumpNumber .. " saved to UE4SS.log", 5)
end)

------------------------------------------------------------------
-- MENY (K åpner/lukker, pil opp/ned velger, pil venstre/høyre endrer)
------------------------------------------------------------------
-- Ut-lister kan komme som out[1], out[2] ... eller som én TArray
local function outList(out)
    local list = {}
    for _, v in pairs(out) do
        local isArray = pcall(function()
            v:ForEach(function(_, e) list[#list + 1] = e:get() end)
        end)
        if not isArray then
            local ok, item = pcall(function() return v:get() end)
            list[#list + 1] = ok and item or v
        end
    end
    return list
end

local function onOff(v) return v and "ON" or "OFF" end

------------------------------------------------------------------
-- UTLEGGING AV BILER
-- Modden ser selv hvilken type bilen er. Automatikken er AV som standard.
-- Vanlige biler: 110 %, fast pris, avbetaling, salg på nett og garanti.
-- Dealerbiler: fast sum uten ekstra valg.
------------------------------------------------------------------
local LISTING_PERCENT = 1.10
local DEALER_FACTOR = 1.4

local function unwrap(v)
    if type(v) ~= "userdata" then return v end
    local ok, r = pcall(function() return v:get() end)
    if ok and r ~= nil then return r end
    return v
end

local function asString(v)
    v = unwrap(v)
    if type(v) == "string" then return v end
    return v:ToString()
end

-- Returnerer stier, teksturer, dekkede punkter og om bildene er fra fotostudio. Kaster feil hvis noe mangler.
-- Samlet antall fotopunkter for en bil, fra alle bildene til sammen. nil hvis det ikke kan leses.
local photoPointsNoted, pointsSigDumped, pointsFnFailed = {}, false, false
local function tagNames(container)
    local names = {}
    if not container then return names end
    local ok = pcall(function()
        local arr = container.GameplayTags or container
        arr:ForEach(function(_, t)
            local tag = t:get()
            local n = tag and tag.TagName
            n = n and (type(n) == "string" and n or n:ToString())
            if n and n ~= "" and n ~= "None" then names[#names + 1] = n end
        end)
    end)
    if not ok then return {} end
    return names
end

local function pointsForCar(eco, carId, photos)
    if not pointsSigDumped then
        pointsSigDumped = true
        pcall(function()
            local fn = StaticFindObject("/Game/CarDealerSim/Core/Game/BP_EconomySystem.BP_EconomySystem_C:GetPointsCapturedForCar")
            if fn and fn:IsValid() then dumpFunction(fn, "BP_EconomySystem:GetPointsCapturedForCar") end
        end)
    end
    -- 1) Spillets egen funksjon
    if not pointsFnFailed then
        -- Spillet godtar bare to argumenter: bil-ID og én tabell som fylles med PointsCaptured
        local out1, out2 = {}, {}
        local ok, ret = pcall(function() return eco:GetPointsCapturedForCar(carId, out1) end)
        if ok then
            for _, o in ipairs({ out1, out2 }) do
                for _, v in pairs(o) do if type(v) == "number" then return v end end
            end
            if type(ret) == "number" then return ret end
        else
            pointsFnFailed = true
            log("BILDER GetPointsCapturedForCar feilet: " .. tostring(ret))
        end
    end
    -- 2) Slå sammen punktene fra hvert bilde
    local seen, n = {}, 0
    for i = 1, #photos do
        local photo = unwrap(photos[i])
        if photo and photo:IsValid() then
            for _, name in ipairs(tagNames(photo.CapturedTags)) do
                if not seen[name] then seen[name] = true; n = n + 1 end
            end
        end
    end
    if n > 0 then return n end
    return nil
end

local function readPhotos(eco, carId)
    local photos, textures = {}, {}
    eco:GetPhotosForCar(carId, photos)
    eco:GetPhotoTexturesForCar(carId, textures)
    local paths, tex, points, studio = {}, {}, 0, false
    for i = 1, #photos do
        local photo, texture = unwrap(photos[i]), unwrap(textures[i])
        if not (photo and photo:IsValid() and texture and texture:IsValid()) then error("photo " .. i .. " is missing") end
        local path = asString(photo.FilePath)
        if path == "" then error("photo " .. i .. " has no path") end
        paths[i], tex[i] = path, texture
        points = math.max(points, photo.PointsCaptured)
        studio = studio or photo.MadeByPhotoStudio
    end
    if #paths == 0 or #textures ~= #paths then error("photos: " .. #paths .. ", textures: " .. #textures) end
    -- Flere bilder kan dekke punktene til sammen. Spør spillet om samlet antall, ellers slå sammen punktlistene.
    local best = points
    local total = pointsForCar(eco, carId, photos)
    if type(total) == "number" and total > points then points = total end
    local noteKey = carId .. "#" .. #paths
    if not photoPointsNoted[noteKey] then
        photoPointsNoted[noteKey] = true
        log(string.format("BILDER %s: %d bilder, beste enkeltbilde %d punkter, samlet %s, bruker %d",
            carId:sub(1, 8), #paths, best, tostring(total), points))
    end
    return paths, tex, points, studio
end

local function readValue(info)
    local out = {}
    info:GetVehicleAdjustedPrice(out)
    if type(out.Value) ~= "number" then error("could not read the car value") end
    return out.Value
end

local function getOffer(gm, carId)
    local oOffer, oFound = {}, {}
    gm:GetVehicleOfferByCarID(carId, oOffer, oFound)
    local offer = unwrap(oOffer.VehicleOffer)
    if offer and offer:IsValid() then return offer end
    return nil
end

-- Feltene salgsmenyen endrer når en bil legges ut. Returnerer en funksjon som setter dem tilbake.
local function applyListingState(info, points, studio, warranty)
    local old = { info.CapturedPointsInOffer, info.PhotoMadeByPhotoStudio, info.IsOnWarranty }
    local function restore()
        info.CapturedPointsInOffer, info.PhotoMadeByPhotoStudio, info.IsOnWarranty = old[1], old[2], old[3]
    end
    local ok, err = pcall(function()
        info.CapturedPointsInOffer, info.PhotoMadeByPhotoStudio, info.IsOnWarranty = points, studio, warranty
    end)
    if not ok then pcall(restore); error(err) end
    return restore
end

-- Beregner prisen med bilder og garanti, og setter alltid feltene tilbake
local function priceFor(info, points, studio, dealer)
    -- Grunnverdien leses uten bilder og garanti. Biler som er tatt tilbake etter et salg, har fortsatt
    -- bilde- og garantiverdiene fra den gamle annonsen, og da ville grunnverdien blitt for høy.
    local restoreBase = applyListingState(info, 0, false, false)
    local okBase, base = pcall(readValue, info)
    restoreBase()
    if not okBase then error(base) end
    -- Dealerbiler: 1,4 x verdien FØR bildene telles med, rundet ned (sett i opptakene)
    if dealer then return math.floor(base * DEALER_FACTOR), base, base end
    local restore = applyListingState(info, points, studio, true)
    local ok, value = pcall(readValue, info)
    restore()
    if not ok then error(value) end
    -- Garantien skal gi +10 %, og bildene litt til. Alt annet betyr at regnestykket ikke stemmer.
    local factor = value / base
    if factor <= 1.101 or factor > 1.5 then
        error(string.format("unexpected value: %.0f -> %.0f (x%.3f)", base, value, factor))
    end
    return math.floor(value * LISTING_PERCENT + 0.5), base, value
end

local repoNoted = {}

-- Finner en ferdig bil, enten vanlig bil eller dealerbil
-- ===== Skilt og sikringer fra lageret rett før utlegging =====
-- Spillets mekaniker lar ødelagte 5A-sikringer sitte, og strøkne biler sendes aldri innom body shop for nye skilt.
-- Før en bil legges ut byttes slike med ekte deler fra varehuset. Finnes ikke delen, venter bilen.
local swapSigDumped = false
local swapNoted = {}
local function swapLog(key, msg)
    if swapNoted[key] then return end
    swapNoted[key] = true
    log(msg)
end
local function storageOf()
    local gm = FindFirstOf("BP_GameMode_C")
    local storage = gm and gm:IsValid() and gm.BPC_PlayerStorage
    if not (storage and storage:IsValid()) then error("could not find the warehouse") end
    return storage
end

-- Hele sikringer av én størrelse i varehuset: liste med item-objekter
local function wholeFuseItems(storage, amps)
    local items = {}
    storage.Items:ForEach(function(_, sv)
        local stack = sv:get()
        if not (stack and stack:IsValid()) then return end
        local cls = stack.ItemClass
        local name = cls and cls:IsValid() and cls:GetFName():ToString() or ""
        local a = name:match("^BP_Product_Fuse(%d+)_C$")
        if a ~= tostring(amps) then return end
        stack.ItemInstances:ForEach(function(_, it)
            local item = it:get()
            if item and item:IsValid() and type(item.Durability) == "number" and item.Durability >= 0.999 then
                items[#items + 1] = item
            end
        end)
    end)
    return items
end

local function plateKitCount(storage)
    local n = 0
    storage.Items:ForEach(function(_, sv)
        local stack = sv:get()
        if not (stack and stack:IsValid()) then return end
        local cls = stack.ItemClass
        local name = cls and cls:IsValid() and cls:GetFName():ToString() or ""
        if name == "BP_Product_CarplatesKit_C" then stack.ItemInstances:ForEach(function() n = n + 1 end) end
    end)
    return n
end

-- Fjerner ett item fra varehuset. Sant bare hvis antallet faktisk gikk ned med én.
local function removeFromStorage(storage, item, amps)
    if not swapSigDumped then
        swapSigDumped = true
        pcall(function()
            local fn = StaticFindObject("/Game/CarDealerSim/Mechanics/Container/BC_ItemContainer.BC_ItemContainer_C:RemoveItem")
            if fn and fn:IsValid() then dumpFunction(fn, "BC_ItemContainer:RemoveItem") end
        end)
    end
    local before = #wholeFuseItems(storage, amps)
    local tries = {
        function() storage:RemoveItem(item, {}) end,
        function() storage:RemoveItem(item) end,
    }
    for i, try in ipairs(tries) do
        local ok, err = pcall(try)
        if not ok then log("BYTTE RemoveItem forsøk " .. i .. " feilet: " .. tostring(err)) end
        local after = #wholeFuseItems(storage, amps)
        if after == before - 1 then return true end
        if after < before - 1 then log("BYTTE advarsel: " .. (before - after) .. " sikringer forsvant") return true end
    end
    return false
end

-- Bytter ødelagte/manglende sikringer på bilen med hele fra lageret. Returnerer nil eller grunnen til at det stoppet.
local function swapFuses(info, short)
    local storage = storageOf()
    local bad = {}
    info.FusesState:ForEach(function(k, v)
        local st = v:get()
        local d = st[F_DURABILITY]
        if st[F_INSTALLED] ~= true or type(d) ~= "number" or d < 0.999 then
            bad[#bad + 1] = { st = st, amps = FUSE_AMPS[st[F_POWER]], d = d, inst = st[F_INSTALLED] }
        end
    end)
    for _, b in ipairs(bad) do
        if not b.amps then return "unknown fuse size" end
        local items = wholeFuseItems(storage, b.amps)
        if #items == 0 then return "no whole " .. b.amps .. "A fuse in storage" end
        -- Sett sikringen hel, og sjekk at det faktisk ble lagret på bilen (én færre som ikke er hel)
        local _, badBefore = fuseNeeds(info)
        b.st[F_DURABILITY] = 1.0
        b.st[F_INSTALLED] = true
        local _, badAfter = fuseNeeds(info)
        if badAfter ~= badBefore - 1 then
            b.st[F_DURABILITY] = b.d
            b.st[F_INSTALLED] = b.inst
            swapLog(short .. "fuse", "BYTTE " .. short .. ": kunne ikke endre sikringen på bilen, ingenting trukket")
            return "could not change the fuse"
        end
        if not removeFromStorage(storage, items[1], b.amps) then
            -- Tilbake slik den var, så ingenting blir gratis
            b.st[F_DURABILITY] = b.d
            b.st[F_INSTALLED] = b.inst
            swapLog(short .. "take", "BYTTE " .. short .. ": fikk ikke trukket " .. b.amps .. "A fra lageret, sikringen er satt tilbake")
            return "could not take a fuse from storage"
        end
        log(string.format("BYTTE %s: %dA-sikring byttet (var %s), én trukket fra lageret", short, b.amps,
            type(b.d) == "number" and string.format("%.2f", b.d) or "mangler"))
    end
    return nil
end

-- Setter på nye skilt med spillets egen funksjon, som selv trekker ett skiltsett fra lageret
local function swapPlates(veh, info, short)
    if info.CarplateCleaned == true then return nil end
    local storage = storageOf()
    local before = plateKitCount(storage)
    if before == 0 then return "no plate kit in storage" end
    veh:ClearCarplates(true, true, true)
    local after = plateKitCount(storage)
    if info.CarplateCleaned ~= true then
        swapLog(short .. "plate", string.format("BYTTE %s: skiltene ble ikke byttet (skiltsett %d -> %d)", short, before, after))
        return "plates not replaced"
    end
    if after ~= before - 1 then
        log(string.format("BYTTE %s: advarsel, skiltsett %d -> %d", short, before, after))
    end
    log(string.format("BYTTE %s: nye skilt, skiltsett på lager %d -> %d", short, before, after))
    return nil
end

local function findCarToList(gm, eco)
    local reasons = {}
    for _, slot in ipairs(FindAllOf("BP_ParkingSlot_C") or {}) do
        local ok, car = pcall(function()
            if slot:GetFullName():find("VehicleService", 1, true) then return nil end
            local veh = slot.ParkingSlotVehicle
            if not (veh and veh:IsValid()) then return nil end
            local info = veh.VehicleInfoObject
            if not (info and info:IsValid()) then return nil end
            local id = asString(info.CarId)
            local short = id:sub(1, 8)
            local function skip(why) reasons[#reasons + 1] = short .. ": " .. why; return nil end
            if not info.PlayerOwned or not info.CanCreateOffer then return skip("can't be listed") end
            if info.SellingPlayerPrice ~= 0 then return skip("sold") end
            -- Begge feltene må være like. Er bare ett av dem på, er biltypen ukjent.
            if info.IsSpecialVehicle ~= info.IsSetAsNewVehicle then return skip("unknown car type") end
            local dealer = info.IsSpecialVehicle
            if type(dealer) ~= "boolean" then return skip("unknown car type") end
            if info.IsWreckForSell or info.IsAbandonedWreck then return skip("wreck") end
            if getOffer(gm, id) then return skip("already listed") end
            -- Biler som er tatt tilbake fordi kjøperen ikke betalte avbetalingen, beholder bildeverdien fra
            -- den gamle annonsen (CapturedPointsInOffer), men har ingen annonse. De kan legges ut på nytt.
            if info.CapturedPointsInOffer ~= 0 and not repoNoted[id] then
                repoNoted[id] = true
                log("AUTO " .. short .. " har bilder fra en gammel annonse, men ingen annonse nå (trolig tatt tilbake)")
            end
            local okPl, plateWhy = pcall(swapPlates, veh, info, short)
            if not okPl then return skip("plate check error: " .. tostring(plateWhy)) end
            if plateWhy then return skip(plateWhy) end
            local tScore, tDrive = {}, {}
            info:GetTechnicalCondition(tScore, tDrive)
            if type(tScore.Score) ~= "number" or tScore.Score < 0.9999 then return skip("not 100%") end
            if tDrive.IsDrivable ~= true or veh:CanDriveVehicle(false) ~= true then return skip("not drivable") end
            -- Spillet regner tilstanden som 100 % selv med ødelagte sikringer, så de sjekkes for seg
            local okFuses, _, brokenFuses, fuseDetail = pcall(fuseNeeds, info)
            if okFuses and brokenFuses > 0 then
                local okSw, why = pcall(swapFuses, info, short)
                if not okSw then return skip("fuse swap error: " .. tostring(why)) end
                if why then return skip(brokenFuses .. " fuses not 100% (" .. fuseDetail .. "): " .. why) end
                okFuses, _, brokenFuses, fuseDetail = pcall(fuseNeeds, info)
                if okFuses and brokenFuses > 0 then return skip(brokenFuses .. " fuses still not 100% (" .. fuseDetail .. ")") end
            end
            if not okFuses and not fuseReadWarned then
                fuseReadWarned = true
                log("AUTO kunne ikke lese sikringene: " .. tostring(brokenFuses == nil and _ or brokenFuses))
            end
            local paths, tex, points, studio = readPhotos(eco, id)
            if points ~= info.CapturedPointsMax then return skip("photos cover " .. points .. " points") end
            local price, base, value = priceFor(info, points, studio, dealer)
            return { id = id, name = veh:GetClass():GetFName():ToString(), slot = slot, info = info, paths = paths,
                     tex = tex, points = points, studio = studio, price = price, base = base, value = value, dealer = dealer }
        end)
        if ok and car then return car, reasons end
        if not ok then reasons[#reasons + 1] = "error: " .. tostring(car) end
    end
    return nil, reasons
end

-- Lager annonsen. Returnerer "ok", "check" (laget, men noe er uventet), "failed" eller "unknown".
local function createAd(gm, car)
    local restore = applyListingState(car.info, car.points, car.studio, not car.dealer)
    local extra = not car.dealer -- avbetaling, salg på nett og garanti
    local ok, err = pcall(function()
        -- Negotiable=false betyr fast pris
        gm:CreatePlayerVehicleOffer(car.info, car.price + 0.0, car.paths, car.tex, car.slot, false, extra, extra, extra)
    end)
    local okOffer, offer = pcall(getOffer, gm, car.id)
    if not okOffer then
        -- Ukjent resultat: ikke rør feltene, og ikke prøv på nytt
        log("ANNONSE ukjent resultat for " .. car.id .. ": " .. tostring(offer) .. " / " .. tostring(err))
        return "unknown"
    end
    if not offer then
        pcall(restore)
        log("ANNONSE mislyktes for " .. car.id .. ": " .. (ok and "ingen annonse ble laget" or tostring(err)))
        return "failed"
    end
    if not ok then log("ANNONSE finnes, men kallet ga feil: " .. tostring(err)) end
    local okRead, good, summary = pcall(function()
        local paths, tex = offer.PlayerPhotoPaths:GetArrayNum(), offer.Photos:GetArrayNum()
        local match = offer.OfferPrice == car.price and paths == #car.paths and tex == #car.tex
            and offer.Negotiable == false and offer.AllowLeasing == extra
            and offer.CanSellOnline == extra and offer.IsOnWarranty == extra
        return match, string.format("%s dealer=%s pris=%s stier=%d teksturer=%d forhandles=%s avbetaling=%s nett=%s garanti=%s plass=%s",
            car.id, tostring(car.dealer), tostring(offer.OfferPrice), paths, tex, tostring(offer.Negotiable),
            tostring(offer.AllowLeasing), tostring(offer.CanSellOnline), tostring(offer.IsOnWarranty),
            asString(offer.ParkingSlotID))
    end)
    log("ANNONSE laget: " .. tostring(okRead and summary or good))
    return (ok and okRead and good) and "ok" or "check"
end

------------------------------------------------------------------
-- AUTOMATISK UTLEGGING (vanlige biler og dealerbiler)
------------------------------------------------------------------
local AutoList = { AutoUtlegging = false } -- kan slås på i menyen, og valget lagres
local autoState = { key = nil, since = 0, note = nil, blocked = nil }
local AUTO_STABLE_SECONDS = 20

local function autoNote(note)
    if autoState.note ~= note then autoState.note = note; log("AUTO " .. note) end
end

-- Musepekeren vises når en av spillets menyer er åpen, for eksempel salgsmenyen
local function gameMenuOpen()
    local pc = FindFirstOf("BP_PlayerController_C")
    if not (pc and pc:IsValid()) then error("no player controller") end
    local cursor = pc.bShowMouseCursor
    if type(cursor) ~= "boolean" then error("can't tell if a game menu is open (" .. tostring(cursor) .. ")") end
    return cursor
end

local function autoListCheck()
    if not AutoList.AutoUtlegging or autoState.blocked then autoState.key = nil; return end
    local gm, eco = FindFirstOf("BP_GameMode_C"), FindFirstOf("BP_EconomySystem_C")
    if not (gm and gm:IsValid() and eco and eco:IsValid()) then autoState.key = nil; return end
    if crushJob then
        autoState.key, autoState.status = nil, "waiting: scrapping cars"
        autoNote("venter: biler skrotes")
        return
    end
    if gameMenuOpen() then
        autoState.key, autoState.status = nil, "waiting: game menu open"
        autoNote("venter: musepekeren vises (en av spillets menyer er trolig åpen)")
        return
    end
    local car, reasons = findCarToList(gm, eco)
    if not car then
        autoState.key = nil
        autoState.status = "no car ready"
        autoNote("ingen bil klar. " .. table.concat(reasons, ", "))
        return
    end
    -- Samme bil, plass, pris og antall bilder må være uendret i minst 20 sekunder
    local key = string.format("%s|%s|%d|%d|%s", car.id, car.slot:GetFullName(), car.price, #car.paths, tostring(car.dealer))
    if autoState.key ~= key then
        autoState.key, autoState.since, autoState.status = key, os.time(), "found a car, waiting 20 sec"
        autoNote(string.format("fant %s (%s) dealer=%s for %d, verdi=%.2f, prisgrunnlag=%.2f, venter til den er uendret",
            car.name, car.id, tostring(car.dealer), car.price, car.base, car.value))
        return
    end
    if os.time() - autoState.since < AUTO_STABLE_SECONDS then return end
    autoState.key = nil
    -- Sperres før forsøket, så en uventet feil aldri fører til nye forsøk
    autoState.blocked = "unexpected error"
    local result = createAd(gm, car)
    if result == "ok" then
        autoState.blocked, autoState.status = nil, "listed a car"
        autoNote(string.format("la ut %s for %d", car.name, car.price))
        flash(string.format("Auto-listed %s car %s for $%d.", car.dealer and "dealer" or "normal", car.name, car.price), 10)
    else
        autoState.blocked = result
        autoNote("stoppet: " .. result)
        flash("Auto-listing stopped (" .. result .. "). Check the car in the game and UE4SS.log.", 15)
    end
end

every(10000, "Auto-løkke", function()
    local ok, err = pcall(autoListCheck)
    if not ok then autoState.key, autoState.status = nil, "error, see UE4SS.log"; autoNote("feil: " .. tostring(err)) end
end)

------------------------------------------------------------------
-- SKROT ALLE BILENE PÅ TRANSPORTEREN (F8, vent 2 sek, F8 igjen innen 10 sek)
-- Virker der transporteren står. Bilene fjernes med det samme kallet knuseren bruker når den er ferdig:
-- BP_GameMode:DestroyVehicle(CarId, false, false). Selve knuseren brukes ikke: ingen animasjon eller trofé.
-- Plassen frigjøres som i spillets garasjelevering: på lastebilen eller tilhengeren, med ReleaseSlotIfHolds.
-- Én bil om gangen. F8 underveis stopper køen. Kan ikke angres.
-- Køen stopper ved alt som er uventet, og prøver aldri på nytt av seg selv.
------------------------------------------------------------------
local crushPending = { key = nil, untilTime = 0, lastPress = 0 }

-- Bilene på lastebilen: en tabell fra CarId til bil, og antallet
local function loadedCars(truck)
    local out, cars, count = {}, {}, 0
    truck:GetAllLodedVehicles(out)
    for _, veh in ipairs(outList(out)) do
        if not isVehicle(veh) then error("unexpected item on the transporter") end
        local id = asString(veh.VehicleInfoObject.CarId)
        if id == "" or cars[id] then error("missing or duplicate CarId") end
        cars[id], count = veh, count + 1
    end
    return cars, count
end

local function sameObject(a, b)
    return a and b and a:IsValid() and b:IsValid() and a:GetFullName() == b:GetFullName()
end

-- Finner plassene der akkurat denne bilen er LÅST, på lastebilen og tilhengeren.
-- Samme plass kan stå i begge listene, så hver plass telles bare én gang. En plass som bare
-- har registrert bilen uten å låse den, telles ikke. Spillets GetAllLodedVehicles sjekker også låsen.
local function findSlots(truck, veh)
    local found, seen = {}, {}
    local function scan(owner, where)
        if not (owner and owner:IsValid()) then return end
        owner.VehicleSlots:ForEach(function(_, e)
            local slot = e:get()
            if not (slot and slot:IsValid() and sameObject(slot.ParkingSlotVehicle, veh)) then return end
            local name = slot:GetFullName()
            local duplicate, locked = seen[name] ~= nil, slot.HasLockedVehicle
            log(string.format("SKROT   %s: %s låst=%s%s", where, name:match("[^%.:]+$"), tostring(locked),
                duplicate and " (samme plass som i " .. seen[name] .. ")" or ""))
            if duplicate then return end
            seen[name] = where
            if locked == true then found[#found + 1] = { slot = slot, where = where } end
        end)
    end
    scan(truck, "truck")
    scan(truck.Trailer, "trailer")
    return found
end

-- Alle objekter av en klasse i spillverdenen nå. GetAllActorsOfClass skal ikke ta med objekter spillet
-- har slettet, mens en lagret referanse kan se gyldig ut til minnet ryddes. Kaster feil hvis klassen mangler.
local function worldActors(gm, classPath)
    local statics = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    local class = StaticFindObject(classPath)
    if not (statics and statics:IsValid() and class and class:IsValid()) then error("can't list " .. classPath) end
    local out, names, count = {}, {}, 0
    statics:GetAllActorsOfClass(gm, class, out)
    for _, actor in ipairs(outList(out)) do
        names[actor:GetFullName()] = actor
        count = count + 1
    end
    return names, count
end

local VEHICLE_CLASS = "/Game/CarDealerSim/Core/Vehicle/BP_VehicleBase.BP_VehicleBase_C"
local TROPHY_CLASS = "/Game/CarDealerSim/Mechanics/Trophies/BP_Trophy_BASE.BP_Trophy_BASE_C"

local function worldHasVehicle(gm, vehName)
    local names, count = worldActors(gm, VEHICLE_CLASS)
    if count == 0 then error("the list of cars in the world is empty") end
    return names[vehName] ~= nil, count
end

-- Er plassen tom og ulåst?
local function slotIsEmpty(slot)
    if not slot:IsValid() then return false end
    local parked = slot.ParkingSlotVehicle
    return slot.HasLockedVehicle == false and not (parked and parked:IsValid())
end

local function money()
    local eco = FindFirstOf("BP_EconomySystem_C")
    if not (eco and eco:IsValid()) then error("economy system not found") end
    return eco.PlayerMoney
end

local function stopCrush(message)
    local done = crushJob and crushJob.done or 0
    log(string.format("SKROT stoppet etter %d biler: %s", done, message))
    crushJob = nil
    flash(string.format("Scrapping stopped after %d cars: %s", done, message), 20)
end

-- Er transporteren opptatt eller i bevegelse? Returnerer grunnen, eller nil hvis den er klar.
local function transporterBusy(truck)
    local mgr = FindFirstOf("BP_TransporterVehicleManager_C")
    if not (mgr and mgr:IsValid()) then return "the transporter system isn't loaded, go closer to the dealership" end
    local out = {}
    mgr:IsDuringTransport(out)
    if out.Result ~= false or mgr.IsTruckLeaving ~= false then return "the transporter is on a job" end
    local v = truck:GetVelocity()
    if math.sqrt(v.X ^ 2 + v.Y ^ 2 + v.Z ^ 2) > 20 then return "the transporter is moving" end
    return nil
end

-- Kan bilen skrotes? Returnerer grunnen hvis den ikke kan det.
local function cantScrap(gm, id, veh)
    local info = veh.VehicleInfoObject
    if info.PlayerOwned ~= true then return "you don't own it" end
    if info.SellingPlayerPrice ~= 0 then return "it's sold" end
    if getOffer(gm, id) then return "it's listed for sale" end
    return nil
end

------------------------------------------------------------------
-- TROFÉ FOR HVER BIL (Common, Silver, Gold eller Diamond)
-- ALDRI send strukturer, eller tabeller med strukturer, til spillfunksjoner. 1. desember 2026 krasjet
-- spillet av det i 0.21 (push_structproperty), og pcall stopper ikke en slik krasj.
-- Her skrives bare fire enkle tall i knuserens egne data. Så lager spillets egen kode trofeet med
-- Timeline_0__FinishedFunc, som ikke tar parametere.
-- Rekkefølge: lag trofé -> sjekk det -> legg i inventaret -> betal -> frigjør og fjern bilen.
------------------------------------------------------------------
-- TrofeType: -1 = ingen trofé, 0 Common, 1 Silver, 2 Gold, 3 Diamond (4 Rust brukes ikke)
local ScrapOpt = { TrofeType = 0, BortMinutter = 5 }
local TROPHY_NAMES = { [-1] = "NONE", [0] = "COMMON", [1] = "SILVER", [2] = "GOLD", [3] = "DIAMOND" }
local F_PRESETS = "VehiclePresets_2_039BAD6B4EC207D84F64FF9705D70A2B"
local F_BRAND   = "Brand_30_9773E8AA414BB26D87930A81124F2F34"
local F_MODEL   = "Model_27_D8DD805745959006898DA39315144340"
local F_YEAR    = "ProductionYear_5_8BEAD0774673E44DCFA3BABD699AD618"
local F_COLOR   = "VehiclePaintColor_8_FE1DDAA74E7774F4A3CD508FAAC4FE25"
local F_COLORNAME = "ColorName_4_4D6C228D4CC534E6BCB645A290657AC9"
local trophyStat = nil -- siste kall til AddVehicleTrophyCreatedStat

local trophyHook = lateHook("/Game/CarDealerSim/Junkyard/BP_CarCrusher.BP_CarCrusher_C:AddVehicleTrophyCreatedStat",
    function(self, Brand, Model, TrophyType)
        trophyStat = { brand = Brand:get(), model = Model:get(), type = TrophyType:get() }
        log(string.format("TROFE teller økt: merke=%s modell=%s type=%s", tostring(trophyStat.brand),
            tostring(trophyStat.model), tostring(trophyStat.type)))
    end)

-- Et felt som ikke finnes kan komme som userdata, så bare ekte tall godtas
local function wholeNumber(v)
    return type(v) == "number" and v == math.floor(v)
end

-- Finner knuseren og prisen. Returnerer nil og grunnen hvis trofé ikke kan lages nå.
local function trophyReady(gm, ttype)
    if not trophyHook.done then return nil, "the trophy check isn't active yet, wait 10 seconds" end
    local crusher = FindFirstOf("BP_CarCrusher_C")
    if not (crusher and crusher:IsValid()) then return nil, "the crusher isn't loaded" end
    if crusher.bCrushInProgress ~= false or crusher:GetCrushingProcessStatus() ~= false then
        return nil, "the crusher is running"
    end
    -- Er No Trophy på, ville spillkoden startet en vanlig knusing i stedet
    if crusher["No Trophy"] ~= false then return nil, "the crusher is set to no trophy" end
    -- Et trofé som venter i knuseren skal ikke bli byttet ut
    local waiting = crusher.SpawnedTrophy
    if waiting and waiting:IsValid() and worldActors(gm, TROPHY_CLASS)[waiting:GetFullName()] then
        return nil, "a trophy is waiting at the crusher, pick it up first"
    end
    local cost = nil
    crusher.TrophyCreationCost:ForEach(function(k, v)
        if k:get() == ttype then cost = v:get() end
    end)
    if type(cost) ~= "number" or cost <= 0 then return nil, "could not read the trophy price" end
    if money() < cost then return nil, string.format("you need $%.0f for the trophy", cost) end
    return crusher, cost
end

-- De fire tallene trofeet lages av. Returnerer nil og grunnen hvis noe ikke er et vanlig tall.
local function trophyValues(info)
    local preset = info.ModelPresetInfo
    local v = { brand = preset[F_BRAND], model = preset[F_MODEL], year = info.ProductionYear,
                color = info.Color[F_COLORNAME] }
    for name, value in pairs({ brand = v.brand, model = v.model, color = v.color }) do
        if not wholeNumber(value) or value < 0 or value > 255 then
            return nil, string.format("could not read the car's %s (%s)", name, type(value))
        end
    end
    if not wholeNumber(v.year) or v.year < 1900 or v.year > 2100 then
        return nil, "could not read the car's year (" .. type(v.year) .. ")"
    end
    return v
end

-- Er trofétypen låst opp for denne bilmodellen? Common er alltid åpen.
-- Spillet krever 10/25/50 lagde troféer av samme merke og modell for Silver/Gold/Diamond.
-- Returnerer nil hvis den er åpen, ellers grunnen.
--
-- Telleren er det samme som trofémenyen ved knuseren viser (GetDestroyedCarsCount): summen av
-- statistikkene "Trophy0".."Trophy4" for bilens merke og modell. Navnet lages av spillets egen
-- BLF_Utils.CreateStatisticIndex og er et FName, så bare tall, tekst og objekter sendes inn.
local THRESHOLD_FIELDS = { [1] = "SilverThreshold", [2] = "GoldThreshold", [3] = "DiamondThreshold" }

-- Returnerer antallet, eller nil og grunnen
local function trophyCount(gm, info)
    local utils = StaticFindObject("/Game/CarDealerSim/Core/BLF_Utils.Default__BLF_Utils_C")
    if not (utils and utils:IsValid()) then return nil, "could not find the game's helper functions" end
    local stats = gm.BPC_PlayerStatistics
    if not (stats and stats:IsValid()) then return nil, "could not find the game's statistics" end
    local preset = info.ModelPresetInfo
    local brand, model = preset[F_BRAND], preset[F_MODEL]
    if not (wholeNumber(brand) and wholeNumber(model)) then return nil, "could not read the car's model" end
    local sum = 0
    for t = 0, 4 do
        local idx, val = {}, {}
        utils:CreateStatisticIndex(brand, model, "Trophy" .. t, gm, idx)
        if idx.StatIndex == nil then return nil, "could not make the statistic name" end
        stats:GetStatisticIntegerValue(idx.StatIndex, val)
        if not wholeNumber(val.IntegerValue) or val.IntegerValue < 0 then return nil, "could not read the trophy count" end
        sum = sum + val.IntegerValue
    end
    return sum
end

local function safeTrophyCount(gm, info)
    local ok, count, why = pcall(trophyCount, gm, info)
    if not ok then
        log("TROFE teller feil: " .. tostring(count))
        return nil, "could not read the trophy count"
    end
    return count, why
end

local function trophyLocked(gm, info, ttype)
    if ttype == 0 then return nil end
    local crusher = FindFirstOf("BP_CarCrusher_C")
    if not (crusher and crusher:IsValid()) then return "the crusher isn't loaded" end
    local required = crusher[THRESHOLD_FIELDS[ttype] or "?"]
    if not wholeNumber(required) or required < 1 then return "could not read the unlock limit" end
    local have, why = safeTrophyCount(gm, info)
    if not have then return why end
    if have < required then
        return string.format("%s needs %d crushed cars of this model, and you have %d", TROPHY_NAMES[ttype], required, have)
    end
    return nil
end

-- Returnerer nil hvis alt gikk bra, ellers grunnen
local function makeTrophy(gm, veh, expectedCost, ttype)
    local info = veh.VehicleInfoObject
    if info.WasWreck ~= false then return "wrecks can't get a trophy here" end
    local crusher, cost = trophyReady(gm, ttype)
    if not crusher then return cost end
    if cost ~= expectedCost then return "the trophy price changed" end
    local locked = trophyLocked(gm, info, ttype)
    if locked then return locked end
    log("TROFE steg 1: leser bilens tall")
    local want, why = trophyValues(info)
    if not want then return why end
    log(string.format("TROFE steg 2: skriver merke=%d modell=%d år=%d farge=%d", want.brand, want.model, want.year, want.color))
    crusher.VehicleData[F_PRESETS][F_BRAND] = want.brand
    crusher.VehicleData[F_PRESETS][F_MODEL] = want.model
    crusher.VehicleData[F_YEAR] = want.year
    crusher.VehicleData[F_COLOR] = want.color

    -- Les alt tilbake fra knuseren på nytt. Er noe feil, lages ikke trofeet.
    log("TROFE steg 3: leser tallene tilbake")
    local data = crusher.VehicleData
    local got = { brand = data[F_PRESETS][F_BRAND], model = data[F_PRESETS][F_MODEL], year = data[F_YEAR], color = data[F_COLOR] }
    for name, value in pairs(want) do
        if got[name] ~= value then
            log(string.format("TROFE feil verdi i %s: %s, skulle vært %s", name, tostring(got[name]), tostring(value)))
            return "the trophy data could not be set"
        end
    end

    local before = worldActors(gm, TROPHY_CLASS)
    local oldType, oldInit = crusher["Trophy Type"], crusher.bInitialized
    if not wholeNumber(oldType) or type(oldInit) ~= "boolean" then return "could not read the crusher state" end
    trophyStat = nil
    -- bInitialized må være på akkurat under kallet, ellers kjører spillet ExecuteCrush. Settes alltid tilbake.
    local okCall, errCall = pcall(function()
        crusher["Trophy Type"] = ttype
        crusher.bInitialized = true
        if crusher["Trophy Type"] ~= ttype or crusher.bInitialized ~= true or crusher["No Trophy"] ~= false then
            error("the crusher state could not be set")
        end
        log("TROFE steg 4: spillet lager trofeet")
        crusher:Timeline_0__FinishedFunc()
    end)
    local okRestore, errRestore = pcall(function()
        crusher.bInitialized = oldInit
        crusher["Trophy Type"] = oldType
    end)
    log(string.format("TROFE steg 5: kall=%s, satt tilbake=%s", okCall and "ok" or tostring(errCall),
        okRestore and "ok" or tostring(errRestore)))

    -- Nøyaktig ett nytt trofé, lagret i inventaret i samme bilde, før modellen er lastet
    local trophy, trophyName, newCount = nil, nil, 0
    for name, actor in pairs(worldActors(gm, TROPHY_CLASS)) do
        if not before[name] then trophy, trophyName, newCount = actor, name, newCount + 1 end
    end
    local stored = false
    if newCount == 1 then
        log("TROFE steg 6: legger trofeet i inventaret")
        local out = {}
        local okStore, errStore = pcall(function() trophy:StoreItem(true, out) end)
        stored = okStore and out.Success == true and not worldActors(gm, TROPHY_CLASS)[trophyName]
        log(string.format("TROFE steg 7: lagret=%s %s", tostring(stored), okStore and "" or tostring(errStore)))
    end
    if not okCall or not okRestore then return "unexpected crusher error. Don't save, reload your save" end
    if newCount ~= 1 then return "expected 1 new trophy, found " .. newCount .. ". Don't save, reload your save" end
    if not stored then return "the trophy was not stored in your inventory. Don't save, reload your save" end
    if not trophyStat or trophyStat.type ~= ttype or trophyStat.brand ~= want.brand
        or trophyStat.model ~= want.model then
        return "the trophy counter doesn't match the car. Don't save, reload your save"
    end

    -- Betal til slutt, når trofeet er i inventaret
    local eco = FindFirstOf("BP_EconomySystem_C")
    local start = money()
    log("TROFE steg 8: betaler")
    eco:SpendMoney(cost + 0.0)
    local paid = start - money()
    log(string.format("TROFE steg 9: betalt %.2f av %.2f", paid, cost))
    if math.abs(paid - cost) > 0.5 then
        return string.format("paid $%.0f instead of $%.0f. Don't save, reload your save", paid, cost)
    end
    return nil
end

------------------------------------------------------------------
-- TRANSPORTEREN "KJØRER VEKK" MENS LASSET KNUSES
-- Spillet har ingen tur for en tom transporter, så den og hengeren skjules og får kollisjon slått av
-- (bare av/på-verdier sendes) til tiden er ute. Den kommer tilbake med en gang hvis spillet selv
-- sender den på oppdrag, eller hvis lagringen byttes. Skjult tilstand lagres ikke av spillet.
------------------------------------------------------------------
local truckAway = nil -- { truckName, untilTime }

-- Bilene på lasset skjules også, ellers ville de svevet der transporteren sto
local function setTruckShown(truck, shown)
    local actors = { truck, truck.Trailer }
    local okCars, cars = pcall(loadedCars, truck)
    if okCars and cars then
        for _, veh in pairs(cars) do actors[#actors + 1] = veh end
    end
    for _, actor in ipairs(actors) do
        if actor and actor:IsValid() then
            actor:SetActorHiddenInGame(not shown)
            actor:SetActorEnableCollision(shown)
        end
    end
end

local function truckBack(message)
    local away = truckAway
    truckAway = nil
    local trucks = FindAllOf("BP_TowTruckBig_C") or {}
    if #trucks == 1 and isStill(trucks[1], away.truckName) then
        setTruckShown(trucks[1], true)
        log("TRANSPORTER tilbake: " .. message)
        flash("The transporter is back.", 8)
    else
        log("TRANSPORTER tilbake: fant den ikke igjen (" .. message .. ")")
    end
end

local function truckAwayStep()
    if not truckAway then return end
    local trucks = FindAllOf("BP_TowTruckBig_C") or {}
    if #trucks ~= 1 or not isStill(trucks[1], truckAway.truckName) then return truckBack("the save changed") end
    local mgr = FindFirstOf("BP_TransporterVehicleManager_C")
    if mgr and mgr:IsValid() then
        local out = {}
        mgr:IsDuringTransport(out)
        if out.Result == true or mgr.IsTruckLeaving == true then return truckBack("the game sent it on a job") end
    end
    if crushJob then return end
    if os.time() >= truckAway.untilTime then truckBack("time is up") end
end

local function sendTruckAway(truck, carCount)
    if ScrapOpt.BortMinutter <= 0 then return end
    local seconds = math.max(ScrapOpt.BortMinutter * 60, carCount * 5 + 60)
    truckAway = { truckName = truck:GetFullName(), untilTime = os.time() + seconds }
    setTruckShown(truck, false)
    log(string.format("TRANSPORTER borte i %d sekunder", seconds))
    flash(string.format("The transporter drives off with %d cars. Back at %s.", carCount,
        os.date("%H:%M", truckAway.untilTime)), 10)
end

crushTest = function()
    local now = os.time()
    if crushJob then
        -- Tastetrykk rett etter bekreftelsen kan være den samme tasten holdt inne
        if now - crushJob.started >= 3 then crushJob.stop = true end
        return
    end
    local confirming = crushPending.key ~= nil and now <= crushPending.untilTime
    -- En tast som holdes inne gjentas, så for raske trykk bekrefter aldri
    local lastPress = crushPending.lastPress
    crushPending.lastPress = now
    if confirming and now - lastPress < 2 then return end
    local wantedKey = confirming and crushPending.key or nil
    crushPending.key = nil

    local gm = FindFirstOf("BP_GameMode_C")
    if not (gm and gm:IsValid()) then flash("Load a save first.", 5); return end
    local trucks = FindAllOf("BP_TowTruckBig_C") or {}
    if #trucks ~= 1 then flash("Found " .. #trucks .. " transporters, expected 1. Nothing was done.", 8); return end
    local truck = trucks[1]
    if truckAway then flash("The transporter is away. Back at " .. os.date("%H:%M", truckAway.untilTime) .. ".", 8); return end
    local busy = transporterBusy(truck)
    if busy then flash("Nothing was done: " .. busy .. ".", 8); return end
    local pc = FindFirstOf("BP_PlayerController_C")
    local pawn = pc and pc:IsValid() and pc.Pawn
    if pawn and pawn:IsValid() and sameObject(pawn, truck) then
        flash("Nothing was done: get out of the transporter first.", 8)
        return
    end

    local cars, count = loadedCars(truck)
    if count == 0 then flash("No cars on the transporter.", 6); return end
    local ids, total = {}, 0
    for id, veh in pairs(cars) do
        local why = cantScrap(gm, id, veh)
        if why then
            log("SKROT avvist: " .. id .. ": " .. why)
            flash("Nothing was done: car " .. id:sub(1, 8) .. " can't be scrapped because " .. why .. ".", 10)
            return
        end
        local slots = findSlots(truck, veh)
        if #slots ~= 1 or slots[1].slot.HasLockedVehicle ~= true then
            log(string.format("SKROT avvist: %s står på %d plasser, låst=%s", id, #slots,
                tostring(slots[1] and slots[1].slot.HasLockedVehicle)))
            flash("Nothing was done: could not find the exact spot for car " .. id:sub(1, 8) .. ".", 10)
            return
        end
        log("SKROT plass: " .. id .. " står på " .. slots[1].where)
        ids[#ids + 1] = id
        total = total + veh.VehicleInfoObject.BuyingPlayerPrice
    end
    table.sort(ids)
    -- Med trofé får hver bil sitt eget trofé. Alle bilene sjekkes før noe skjer.
    local plan, cost, ttype = ids, nil, ScrapOpt.TrofeType
    if ttype >= 0 then
        local crusher, result = trophyReady(gm, ttype)
        if not crusher then flash("Nothing was done: " .. result .. ".", 10); return end
        cost = result
        for _, id in ipairs(ids) do
            local info = cars[id].VehicleInfoObject
            if info.WasWreck ~= false then
                flash("Nothing was done: car " .. id:sub(1, 8) .. " is a wreck, and wrecks can't get a trophy here.", 10)
                return
            end
            local values, why = trophyValues(info)
            if not values then flash("Nothing was done: car " .. id:sub(1, 8) .. ": " .. why .. ".", 10); return end
            local locked = trophyLocked(gm, info, ttype)
            if locked then flash("Nothing was done: car " .. id:sub(1, 8) .. ": " .. locked .. ".", 10); return end
            log(string.format("TROFE forhåndssjekk %s: merke=%d modell=%d år=%d farge=%d type=%d pris=%.0f teller=%s", id:sub(1, 8),
                values.brand, values.model, values.year, values.color, ttype, cost, tostring((safeTrophyCount(gm, info)))))
        end
        if money() < cost * #ids then
            flash(string.format("Nothing was done: %d %s trophies cost $%.0f, and you have $%.0f.", #ids,
                TROPHY_NAMES[ttype], cost * #ids, money()), 10)
            return
        end
    end
    -- Bekreftelsen gjelder bare akkurat de bilene, den typen og den troféprisen som ble vist
    local key = table.concat(plan, ",") .. "|" .. table.concat(ids, ",") .. "|" .. tostring(ttype) .. "|" .. tostring(cost)

    if not confirming or key ~= wantedKey then
        if confirming then log("SKROT lasset er endret siden forrige trykk, viser det på nytt") end
        for _, id in ipairs(plan) do
            local info = cars[id].VehicleInfoObject
            log(string.format("SKROT forslag: %s %s kjøpt for=%.0f dealer=%s", id,
                cars[id]:GetClass():GetFName():ToString(), info.BuyingPlayerPrice, tostring(info.IsSpecialVehicle)))
        end
        crushPending.key, crushPending.untilTime = key, os.time() + 10
        if cost then
            flash(string.format("CRUSH ALL %d cars (bought for $%.0f) + %s TROPHY for each, $%.0f in all? CAN'T BE UNDONE. Wait 2 sec, then press F8 within 10 sec.",
                count, total, TROPHY_NAMES[ttype], cost * count), 10)
            return
        end
        flash(string.format("SCRAP ALL %d cars on the transporter, bought for $%.0f, NO TROPHY? CAN'T BE UNDONE. Wait 2 sec, then press F8 within 10 sec.",
            count, total), 10)
        return
    end

    local remaining = {}
    for _, id in ipairs(ids) do remaining[id] = true end
    -- Bare navn og CarId lagres. Lastebilen, spillmodusen og bilene som venter, hentes på nytt hvert sekund.
    crushJob = { phase = "next", since = now, started = now, queue = plan, remaining = remaining,
                 truckName = truck:GetFullName(), gmName = gm:GetFullName(),
                 done = 0, total = #plan, trophyCost = cost, trophyType = ttype }
    log(string.format("SKROT bekreftet: %d av %d biler, kjøpt for %.0f, trofé=%s, penger=%.0f", #plan, count, total,
        tostring(cost), money()))
    flash(string.format("Scrapping %d cars. Leave the transporter parked. F8 stops.", #plan), 10)
    local okAway, errAway = pcall(sendTruckAway, truck, #plan)
    if not okAway then
        log("TRANSPORTER feil: " .. tostring(errAway))
        pcall(setTruckShown, truck, true)
        truckAway = nil
    end
end

local function crushStep()
    local job = crushJob
    if not job then return end
    local waited = os.time() - job.since
    local trucks, gm = FindAllOf("BP_TowTruckBig_C") or {}, FindFirstOf("BP_GameMode_C")
    local truck = trucks[1]
    if #trucks ~= 1 or not isStill(truck, job.truckName) or not isStill(gm, job.gmName) then
        return stopCrush("the transporter or save changed. Check the game.")
    end
    -- Bare bilen som er i gang kan forsvinne fra transporteren, og ingen nye skal ha kommet til
    local cars, count = loadedCars(truck)
    for id in pairs(job.remaining) do
        if id ~= job.id and not cars[id] then return stopCrush("a waiting car left the transporter. Check the game.") end
    end
    for id in pairs(cars) do
        if not job.remaining[id] then return stopCrush("the cars on the transporter changed. Check the game.") end
    end

    if job.phase == "next" then
        if #job.queue == 0 then
            log(string.format("SKROT ferdig: %d av %d biler, %d igjen på transporteren, penger=%.0f", job.done, job.total, count, money()))
            crushJob = nil
            flash(string.format("Done! Scrapped %d cars. %d left on the transporter.", job.done, count), 15)
            return
        end
        if job.stop then return stopCrush("stopped with F8. " .. #job.queue .. " cars left.") end
        if waited < 2 then return end
        local busy = transporterBusy(truck)
        if busy then return stopCrush(busy .. ".") end
        local id = table.remove(job.queue, 1)
        local veh = cars[id]
        if not veh then return stopCrush("a waiting car is gone. Check the game.") end
        local why = cantScrap(gm, id, veh)
        if why then return stopCrush("car " .. id:sub(1, 8) .. " can't be scrapped because " .. why .. ".") end
        local slots = findSlots(truck, veh)
        if #slots ~= 1 or slots[1].slot.HasLockedVehicle ~= true then
            return stopCrush("could not find the exact spot for car " .. id:sub(1, 8) .. ".")
        end
        -- Kontroll: sjekken må finne bilen mens den finnes, ellers kan vi ikke stole på den etterpå
        local inWorld, worldCount = worldHasVehicle(gm, veh:GetFullName())
        if not inWorld then return stopCrush("could not find the car in the world list. It was not scrapped.") end
        log("SKROT kontroll: bilen finnes i verdenen (" .. worldCount .. " kjøretøy)")
        if job.trophyCost then
            local okTrophy, why = pcall(makeTrophy, gm, veh, job.trophyCost, job.trophyType)
            if not okTrophy then
                log("TROFE feil: " .. tostring(why))
                why = "trophy error. Don't save, reload your save"
            end
            if why then return stopCrush(why .. ". The car was not scrapped.") end
        end
        job.id, job.veh, job.slot = id, veh, slots[1].slot
        job.vehName, job.slotName = veh:GetFullName(), job.slot:GetFullName()
        job.phase, job.since = "released", os.time()
        log(string.format("SKROT bil %d av %d: %s, frigjør plassen på %s", job.done + 1, job.total, id, slots[1].where))
        truck:ReleaseSlotIfHolds(job.slot, veh)
        cars = loadedCars(truck)
        waited = 0
        -- Fortsetter rett under hvis plassen er frigjort med en gang, så bilen ikke rekker å flytte seg
    end

    if job.phase == "released" then
        if not isStill(job.slot, job.slotName) then return stopCrush("the car's spot changed. That car was not scrapped.") end
        if cars[job.id] or not slotIsEmpty(job.slot) then
            if waited > 3 then
                log(string.format("SKROT ikke frigjort: på lista=%s, tom plass=%s", tostring(cars[job.id] ~= nil),
                    tostring(slotIsEmpty(job.slot))))
                stopCrush("the transporter did not release the car properly. That car was not scrapped.")
            end
            return
        end
        if not isStill(job.veh, job.vehName) then return stopCrush("the car disappeared before it was scrapped. Check the game.") end
        if asString(job.veh.VehicleInfoObject.CarId) ~= job.id then return stopCrush("the car changed. It was not scrapped.") end
        job.phase, job.since = "destroy", os.time()
        local before = money()
        -- Samme argumenter som knuseren bruker: ikke midlertidig, og rydd opp i hendelser
        gm:DestroyVehicle(job.id, false, false)
        local after = money()
        log(string.format("SKROT DestroyVehicle kalt for %s, penger %.0f -> %.0f", job.id, before, after))
        if after ~= before then return stopCrush("your money changed. Check the game.") end
        return
    end

    if job.phase == "destroy" then
        local inWorld, worldCount = worldHasVehicle(gm, job.vehName)
        if not inWorld and not cars[job.id] then
            log(string.format("SKROT bilen er borte fra verdenen (%d kjøretøy igjen), referansen ser gyldig ut=%s",
                worldCount, tostring(isStill(job.veh, job.vehName))))
            job.remaining[job.id] = nil
            job.done = job.done + 1
            log(string.format("SKROT bil fjernet: %s, %d av %d", job.id, job.done, job.total))
            flash(string.format("Scrapped %d of %d cars.", job.done, job.total), 6)
            job.id, job.veh, job.slot, job.vehName, job.slotName = nil, nil, nil, nil, nil
            job.phase, job.since = "next", os.time()
        elseif waited > 10 then
            log(string.format("SKROT fortsatt der: i verdenen=%s, på lista=%s, referanse=%s", tostring(inWorld),
                tostring(cars[job.id] ~= nil), tostring(isStill(job.veh, job.vehName))))
            stopCrush("the car is still there. Check the game, don't try again.")
        end
    end
end

every(1000, "Skrot-løkke", function()
    local ok, err = pcall(crushStep)
    if not ok then
        log("SKROT feil: " .. tostring(err))
        stopCrush("unexpected error. Check the cars in the game.")
    end
    local okAway, errAway = pcall(truckAwayStep)
    if not okAway then
        log("TRANSPORTER feil: " .. tostring(errAway))
        if truckAway then pcall(truckBack, "error") end
        truckAway = nil
    end
end)

------------------------------------------------------------------
-- AUTOMATISK SALG I BUTIKKEN (AV som standard)
-- ON = start samtalen og godta full annonsepris. Starter bare når du er til fots (uansett avstand),
-- og når musepekeren er skjult.
-- Godtar bare fast pris og full annonsepris. Hvert salg og hver samtale prøves bare én gang.
------------------------------------------------------------------
local AutoSell = { AutoSelg = false }
local START_DISTANCE = 1e12 -- ingen grense: salg godtas uansett hvor man er (2. des. 2026). Var 30 m.
local sellState = { tried = {}, started = {}, seenKey = nil, seenAt = 0, waitKey = nil, waitAt = 0,
                    check = nil, startedAt = nil, blocked = nil, note = nil }

local function sellNote(note)
    if sellState.note ~= note then sellState.note = note; log("AUTOSALG " .. note) end
end

local function stopSell(message)
    sellState.blocked, sellState.check, sellState.startedAt = message, nil, nil
    log("AUTOSALG stoppet: " .. message)
    flash("Auto-sell stopped: " .. message, 15)
end

-- Leser hva kunden vil kjøpe. Returnerer nil hvis salget ikke er til fast pris eller typen er ukjent.
local function readClient(client)
    local offer = client.SelectedOffer
    if not (offer and offer:IsValid()) or offer.Negotiable ~= false then return nil end
    local info = offer.VehicleInfoObject
    if not (info and info:IsValid()) then return nil end
    local saleType = client.VehicleSaleType
    if saleType ~= 0 and saleType ~= 1 then return nil end -- 0 = trolig betaling nå, 1 = trolig avbetaling
    local carId = asString(info.CarId)
    if carId == "" or type(offer.OfferPrice) ~= "number" or offer.OfferPrice <= 0 then return nil end
    local price = offer.OfferPrice
    -- Dagens tilbud: spillet setter selv ned prisen ("NEW PRICE" på skiltet). Da er det den prisen som gjelder.
    -- 2. desember 2026: annonse 121 931, skilt og bud 103 642 (85 %).
    if info.bIsDailyDealSale == true then
        local deal = info.DailyDealPrice
        if type(deal) ~= "number" or deal < price * 0.5 or deal > price then return nil end
        price = deal
    end
    return { carId = carId, price = price, saleType = saleType, key = client:GetFullName() .. "|" .. carId }
end

-- Er samtalen åpen, og byr kunden full annonsepris på riktig bil?
local function readyToAccept(client, sale)
    local comp = client.BP_NegatiationComp
    if not (comp and comp:IsValid()) or comp.NegotiationEnded ~= false then return nil, "no open negotiation" end
    local widget = comp.NegotiationsSellWidgetNEW
    if not (widget and widget:IsValid() and widget:IsInViewport()) then return nil, "no sales window" end
    if comp.VehicleSaleType ~= sale.saleType then return nil, "sale type changed" end
    local car = comp.VehicleObject
    if not (car and car:IsValid()) or asString(car.CarId) ~= sale.carId then return nil, "wrong car" end
    if type(comp.NpcOffer) ~= "number" or comp.NpcOffer < sale.price - 0.5 then
        return nil, string.format("offer %s is below the price %.0f", tostring(comp.NpcOffer), sale.price)
    end
    if type(comp.CurrentValue) ~= "number" or comp.CurrentValue < sale.price - 0.5 then
        return nil, string.format("current price %s is below the price %.0f", tostring(comp.CurrentValue), sale.price)
    end
    return comp
end

-- Godtar hvis alt stemmer. Returnerer true hvis salget ble godtatt.
local function tryAccept(client, sale, now)
    local comp, why = readyToAccept(client, sale)
    if not comp then
        sellNote("godtar ikke " .. sale.carId .. ": " .. why)
        return false
    end
    sellState.tried[sale.key] = true -- settes før kallet, så det aldri prøves to ganger
    sellState.check = { carId = sale.carId, price = sale.price, saleType = sale.saleType, money = money(), at = now }
    log(string.format("AUTOSALG godtar %s for %.0f, type=%d", sale.carId, sale.price, sale.saleType))
    comp:ButtonAcceptNew()
    return true
end

local function autoSellCheck()
    local gm = FindFirstOf("BP_GameMode_C")
    if not (gm and gm:IsValid()) then
        sellState.check, sellState.startedAt, sellState.seenKey, sellState.waitKey = nil, nil, nil, nil
        return
    end
    local now = os.time()

    -- Sjekk forrige salg, også hvis valget er slått av i mellomtiden: annonsen skal være borte
    local check = sellState.check
    if check then
        if not getOffer(gm, check.carId) then
            log(string.format("AUTOSALG ferdig: %s for %.0f, type=%d, penger %.0f -> %.0f", check.carId, check.price,
                check.saleType, check.money, money()))
            flash(string.format("Sold for $%.0f%s.", check.price, check.saleType == 1 and " (installments)" or ""), 8)
            sellState.check, sellState.startedAt = nil, nil
        elseif now - check.at > 8 then
            stopSell("the ad is still there after accepting. Check the sale in the game.")
        end
        return
    end
    if not AutoSell.AutoSelg or sellState.blocked then
        sellState.seenKey, sellState.waitKey, sellState.startedAt = nil, nil, nil
        return
    end
    if crushJob then return end

    local talking, waiting = nil, nil
    for _, client in ipairs(FindAllOf("BP_ClientBase_C") or {}) do
        if client:IsValid() then
            if client.IsInNegotiation == true then
                local sale = readClient(client)
                -- Etter salget kan kunden fortsatt stå som i samtale, så hopp over salg som er prøvd
                if sale and not sellState.tried[sale.key] then talking = talking or { client = client, sale = sale } end
            elseif client.isWaitignForNegotiation == true and client.CanInteract == true then
                local sale = readClient(client)
                if sale and not sellState.started[sale.key] then waiting = waiting or { client = client, sale = sale } end
            end
        end
    end

    -- Salgsvinduet skal være oppe så kort som mulig (2. des. 2026): godta ved første sjekk der alt stemmer
    if talking and tryAccept(talking.client, talking.sale, now) then return end

    -- Modden startet en samtale, men kunne ikke godta den
    if sellState.startedAt then
        if now - sellState.startedAt > 8 then
            stopSell("the conversation started but could not be accepted. Finish it yourself.")
        end
        return
    end

    if talking or not waiting or menu.open or gameMenuOpen() then
        sellState.waitKey = nil
        return
    end
    local pc = FindFirstOf("BP_PlayerController_C")
    local pawn = pc and pc:IsValid() and pc.Pawn
    if not (pawn and pawn:IsValid()) or isVehicle(pawn) then sellState.waitKey = nil; return end
    local a, b = pawn:K2_GetActorLocation(), waiting.client:K2_GetActorLocation()
    if math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2) > START_DISTANCE then
        sellState.waitKey = nil
        sellNote("en kunde venter, men du er for langt unna")
        return
    end
    if sellState.waitKey ~= waiting.sale.key then
        sellState.waitKey, sellState.waitAt = waiting.sale.key, now
        return
    end
    if now - sellState.waitAt < 2 then return end -- var 3 s; ett sekund raskere (2. des. 2026)
    sellState.waitKey = nil
    sellState.started[waiting.sale.key] = true -- settes før kallet
    sellState.startedAt = now
    log(string.format("AUTOSALG starter samtale om %s, pris=%.0f", waiting.sale.carId, waiting.sale.price))
    waiting.client:Interact()
    -- Prøv å godta med en gang, før vinduet rekker å vises. Ellers tar neste runde (om 0,25 s) det.
    local client, sale = waiting.client, waiting.sale
    if client:IsValid() and client.IsInNegotiation == true and not sellState.tried[sale.key] then
        local again = readClient(client)
        if again and again.key == sale.key then tryAccept(client, again, now) end
    end
end

every(250, "Autosalg-løkke", function()
    local ok, err = pcall(autoSellCheck)
    if not ok then
        log("AUTOSALG feil: " .. tostring(err))
        if AutoSell.AutoSelg and not sellState.blocked then
            stopSell("unexpected error. Check the customer in the game.")
        end
    end
end)

-- Rad for et tall med nedre/øvre grense. key brukes i innstillingsfilen.
local function numRow(label, tbl, key, step, min, max, after)
    return {
        label = label, key = key, tbl = tbl, min = min, max = max, after = after,
        text = function() return string.format("%g", tbl[key]) end,
        change = function(dir)
            tbl[key] = math.max(min, math.min(max, tbl[key] + dir * step))
            if after then after() end
        end,
    }
end

local function resetRestockReports() lastRestockReport = {} end

local menuRows = {
    { label = "Sales boost", text = function() return onOff(os.time() < bonanzaUntil) end,
      change = function(dir)
          if dir > 0 then bonanzaUntil = os.time() + Config.BonanzaVarighetMinutter * 60 else bonanzaUntil = 0 end
      end },
    numRow("Normal: customers (x)",            Config,  "KundeMultiplikator",      0.5, 0.5, 5),
    numRow("Normal: extra customer slots",   Config,  "EkstraMaksKunder",        1,   0,   10),
    numRow("Boost: customers (x)",              Config,  "BonanzaMultiplikator",    0.5, 1,   10),
    numRow("Boost: extra customer slots",     Config,  "BonanzaEkstraMaksKunder", 1,   0,   10),
    numRow("Boost: duration (minutes)",     Config,  "BonanzaVarighetMinutter", 5,   5,   60),
    { label = "Restock alerts", key = "Aktiv", tbl = Restock,
      text = function() return onOff(Restock.Aktiv) end,
      change = function(dir) Restock.Aktiv = dir > 0; resetRestockReports() end },
    { label = "Restock: order automatically", key = "Bestill", tbl = Restock,
      text = function()
          if restockBlocked then return "STOPPED: " .. restockBlocked .. " (Left = reset)" end
          return onOff(Restock.Bestill)
      end,
      change = function(dir)
          Restock.Bestill = dir > 0
          if dir < 0 then restockBlocked = nil end
          resetRestockReports()
      end },
    numRow("Restock: alert when below",         Restock, "BestillNaarUnder",        5,   5,   95, resetRestockReports),
    numRow("Restock: amount to order",        Restock, "AntallAaBestille",        10,  10,  100, resetRestockReports),
    { label = "Fuel tank: refill automatically", key = "Fyll", tbl = FuelTank,
      text = function()
          if fuelTankBlocked then return "STOPPED: " .. fuelTankBlocked .. " (Left = reset)" end
          return onOff(FuelTank.Fyll)
      end,
      change = function(dir)
          FuelTank.Fyll = dir > 0
          if dir < 0 then fuelTankBlocked = nil end
          fuelTankNote = nil
      end },
    numRow("Fuel tank: refill when below (%)",  FuelTank, "UnderProsent",          5,   5,   95),
    numRow("Fuel tank: delivery fee ($)",       FuelTank, "Levering",              500, 0,   10000),
    numRow("Fluids: order when below (bottles)", Restock, "VaeskeUnder",           5,   0,   500, resetRestockReports),
    numRow("Fluids: bottles to order",          Restock, "VaeskeAntall",            5,   5,   100, resetRestockReports),
    { label = "Auto-list finished cars", key = "AutoUtlegging", tbl = AutoList,
      text = function()
          if autoState.blocked then return "STOPPED (Left, then Right = restart)" end
          if AutoList.AutoUtlegging and autoState.status then return "ON (" .. autoState.status .. ")" end
          return onOff(AutoList.AutoUtlegging)
      end,
      change = function(dir)
          AutoList.AutoUtlegging = dir > 0
          autoState.key, autoState.note, autoState.status = nil, nil, nil
          if dir < 0 then autoState.blocked = nil end
      end },
    { label = "Crushing (F8): trophy", key = "TrofeType", tbl = ScrapOpt, min = -1, max = 3,
      text = function() return TROPHY_NAMES[ScrapOpt.TrofeType] or "?" end,
      change = function(dir)
          ScrapOpt.TrofeType = math.max(-1, math.min(3, ScrapOpt.TrofeType + dir))
          crushPending.key = nil -- en gammel forhåndsvisning gjelder ikke lenger
      end },
    numRow("Crushing: transporter away (min)", ScrapOpt, "BortMinutter", 1, 0, 30),
    { label = "Auto-sell in store", key = "AutoSelg", tbl = AutoSell,
      text = function()
          if sellState.blocked then return "STOPPED (Left, then Right = restart)" end
          return onOff(AutoSell.AutoSelg)
      end,
      change = function(dir)
          -- Stoppet: pil venstre slår av og fjerner sperren, pil høyre slår på igjen
          if dir < 0 then AutoSell.AutoSelg, sellState.blocked = false, nil
          elseif not sellState.blocked then AutoSell.AutoSelg = true end
      end },
    { label = "Automation: wait for missing parts", key = "Vent", tbl = MechPause,
      text = function() return onOff(MechPause.Vent) end,
      change = function(dir) MechPause.Vent = dir > 0; partsCache.at = -100; mechNote = {} end },
    numRow("Inventory slots (25 = normal)",    Pockets, "Plasser",                 25,  25,  200),
    numRow("Warehouse space (x, 1 = normal)",  Storage, "Ganger",                  1,   1,   5),
    { label = "Text side", key = "TekstVenstre", tbl = Config,
      text = function() return Config.TekstVenstre and "LEFT" or "RIGHT" end,
      change = function(dir) Config.TekstVenstre = dir < 0; placeHud() end },
    numRow("Text height (% from top)",         Config,  "TekstHoydeProsent",       5,   0,   70, placeHud),
    { label = "Show status line", text = function() return onOff(not hud.hidden) end,
      change = function(dir) hud.hidden = dir < 0 end },
}

menu.render = function()
    local out = { "=== " .. MOD_NAME .. " v" .. VERSION .. " ===   (K closes)" ..
        (update.newer and ("   Update available: v" .. update.newer) or "") }
    for i, row in ipairs(menuRows) do
        local sel = (i == menu.index)
        out[#out + 1] = (sel and "> " or "   ") .. row.label .. ":  " ..
            (sel and "< " or "") .. row.text() .. (sel and " >" or "")
    end
    out[#out + 1] = "Up/Down = select   Left/Right = change (Left = OFF, Right = ON)"
    return table.concat(out, "\n")
end

-- Menyvalgene lagres i settings.txt ved siden av denne filen. Til og med v0.27 het den innstillinger.txt:
-- finnes ikke settings.txt, leses den gamle filen (den blir liggende urørt).
local settingsPath, oldSettingsPath = nil, nil
pcall(function()
    local src = debug.getinfo(1, "S").source
    local dir = src and src:gsub("^@", ""):match("^(.*[/\\])")
    if dir then settingsPath, oldSettingsPath = dir .. "settings.txt", dir .. "innstillinger.txt" end
end)

local function saveSettings()
    if not settingsPath then return end
    local f, err = io.open(settingsPath, "w")
    if not f then log("Kunne ikke lagre innstillinger: " .. tostring(err)); return end
    for _, row in ipairs(menuRows) do
        if row.key then f:write(row.key, "=", tostring(row.tbl[row.key]), "\n") end
    end
    f:close()
end

local function loadSettings()
    if not settingsPath then log("Fant ikke modmappen, så menyvalg lagres ikke."); return end
    local path = settingsPath
    local f = io.open(path, "r")
    if not f then
        path = oldSettingsPath
        f = io.open(path, "r")
    end
    if not f then return end -- ingen lagrede valg ennå
    local saved = {}
    for l in f:lines() do
        local k, v = l:match("^(%w+)=(%S+)")
        if k then saved[k] = v end
    end
    f:close()
    for _, row in ipairs(menuRows) do
        local v = row.key and saved[row.key]
        if v then
            if row.min then
                local n = tonumber(v)
                if n then row.tbl[row.key] = math.max(row.min, math.min(row.max, n)) end
            elseif v == "true" or v == "false" then
                row.tbl[row.key] = (v == "true")
            end
        end
    end
    log("Innstillinger lest fra " .. path)
end
loadSettings()

onKey(Config.MenyTast, "Meny-tast", function()
    menu.open = not menu.open
    log("Meny " .. (menu.open and "åpnet" or "lukket"))
    safeUpdateHud()
end)

local function menuKey(key, action)
    onKey(key, "Menyvalg", function()
        if not menu.open then return end
        local ok, err = pcall(action)
        if not ok then log("Menyfeil: " .. tostring(err)) end
        pcall(applyCustomers)
        safeUpdateHud()
    end)
end

local function menuChange(dir)
    menuRows[menu.index].change(dir)
    saveSettings()
end

menuKey(Key.UP_ARROW,    function() menu.index = (menu.index - 2) % #menuRows + 1 end)
menuKey(Key.DOWN_ARROW,  function() menu.index = menu.index % #menuRows + 1 end)
menuKey(Key.LEFT_ARROW,  function() menuChange(-1) end)
menuKey(Key.RIGHT_ARROW, function() menuChange(1) end)

startUpdateCheck()

log(MOD_NAME .. " v" .. VERSION .. " lastet. K = meny, F6 = statuslinje, Num 1 = salgsbonanza, F8 = skrot lasset, F9/F10 = dump.")
