--[[
  Wrasko Tweaks – UE4SS Lua-mod for Car Dealer Simulator  (mappe: CDSTweaks)
  https://wrasko.com
  Krever UE4SS v4.0.0. Se README.md for installasjon, taster og advarsler.

  Ta sikkerhetskopi av lagringene først. Modden kan lage annonser og godta salg.
  Auto-utlegging og autosalg er AV til du slår dem på.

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


    VisStatuslinje          = true,
    StatusTast              = Key.F6, -- skjul/vis statuslinja
    MenyTast                = Key.K,  -- åpne/lukke menyen (styres med piltastene)
    TekstVenstre            = false,  -- true = venstre kant, false = høyre kant (kan endres i menyen)
    TekstHoydeProsent       = 5,      -- 0 = øverst på skjermen, 50 = midten (kan endres i menyen)
    TekstAvstandKant        = 30.0,   -- avstand fra kanten
}

------------------------------------------------------------------
local MOD_NAME = "Wrasko Tweaks"
local VERSION = "0.24"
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
-- TRANSPORTER
------------------------------------------------------------------
local function isVehicle(a)
    if not (a and a:IsValid()) then return false end
    local VehicleBaseClass = StaticFindObject("/Game/CarDealerSim/Core/Vehicle/BP_VehicleBase.BP_VehicleBase_C")
    if VehicleBaseClass and VehicleBaseClass:IsValid() then return a:IsA(VehicleBaseClass) end
    return false -- ukjent: regn den aldri som en bil
end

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
-- AUTO-PÅFYLL AV FORBRUKSVARER  (v0.4: kun PRØVEMODUS – bestiller ingenting ennå)
------------------------------------------------------------------
local Restock = {
    Aktiv            = true,
    Provemodus       = true,  -- true = skriv bare hva som ville blitt bestilt
    BestillNaarUnder = 25,    -- bestill når antall av valgt variant er under dette
    AntallAaBestille = 50,
    SjekkSekunder    = 30,
}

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

local function restockCheck()
    if not Restock.Aktiv then return end
    local cms = FindFirstOf("BP_ConsumableMaterialsSub_C")
    if not (cms and cms:IsValid()) then return end
    if not washTypes or #washTypes == 0 then
        washTypes = enumEntries(SUB .. ":GetSelectedVariant", "WashType")
        variants  = enumEntries(SUB .. ":GetConsumableQuantity", "Variant")
        for _, v in ipairs(variants) do variantNames[v.value] = v.name end
    end
    for _, wt in ipairs(washTypes) do
        if not wt.name:find("MAX") and not wt.name:find("None") then
            pcall(function()
                local sel = cms:GetSelectedVariant(wt.value)
                local selName = variantNames[sel] or tostring(sel)
                if sel ~= 0 and not selName:find("None") then
                    local q = cms:GetConsumableQuantity(wt.value, sel)
                    local key = wt.name .. "/" .. selName
                    local report = string.format("%s (%s): %s left", wt.name, selName, tostring(q))
                    if type(q) == "number" and q < Restock.BestillNaarUnder then
                        report = report .. string.format(" -> WOULD ORDER %d", Restock.AntallAaBestille)
                    end
                    if lastRestockReport[key] ~= report then
                        lastRestockReport[key] = report
                        log("PÅFYLL " .. report)
                        if report:find("WOULD ORDER") then flash("Restock (test): " .. report, 8) end
                    end
                end
            end)
        end
    end
end

every(Restock.SjekkSekunder * 1000, "Påfyll-løkke", restockCheck)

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
    local base = readValue(info)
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

-- Finner en ferdig bil, enten vanlig bil eller dealerbil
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
            if info.CapturedPointsInOffer ~= 0 then return skip("photos already in an ad") end
            if getOffer(gm, id) then return skip("already listed") end
            local tScore, tDrive = {}, {}
            info:GetTechnicalCondition(tScore, tDrive)
            if type(tScore.Score) ~= "number" or tScore.Score < 0.9999 then return skip("not 100%") end
            if tDrive.IsDrivable ~= true or veh:CanDriveVehicle(false) ~= true then return skip("not drivable") end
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

local function money()
    local eco = FindFirstOf("BP_EconomySystem_C")
    if not (eco and eco:IsValid()) then error("economy system not found") end
    return eco.PlayerMoney
end

------------------------------------------------------------------
-- AUTOMATISK SALG I BUTIKKEN (AV som standard)
-- ON = start samtalen og godta full annonsepris. Starter bare når du er til fots, innen 30 meter,
-- og når musepekeren er skjult.
-- Godtar bare fast pris og full annonsepris. Hvert salg og hver samtale prøves bare én gang.
------------------------------------------------------------------
local AutoSell = { AutoSelg = false }
local START_DISTANCE = 3000 -- 30 meter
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
    return { carId = carId, price = offer.OfferPrice, saleType = saleType, key = client:GetFullName() .. "|" .. carId }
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

    if talking then
        local sale = talking.sale
        local comp, why = readyToAccept(talking.client, sale)
        if not comp then
            sellState.seenKey = nil
            sellNote("godtar ikke " .. sale.carId .. ": " .. why)
        elseif sellState.seenKey ~= sale.key then
            -- Må være likt ved to sjekker på rad
            sellState.seenKey, sellState.seenAt = sale.key, now
        elseif now - sellState.seenAt >= 1 then
            sellState.seenKey = nil
            sellState.tried[sale.key] = true -- settes før kallet, så det aldri prøves to ganger
            sellState.check = { carId = sale.carId, price = sale.price, saleType = sale.saleType, money = money(), at = now }
            log(string.format("AUTOSALG godtar %s for %.0f, type=%d", sale.carId, sale.price, sale.saleType))
            comp:ButtonAcceptNew()
            return
        end
    else
        sellState.seenKey = nil
    end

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
        sellNote("en kunde venter, men du er mer enn 30 meter unna")
        return
    end
    if sellState.waitKey ~= waiting.sale.key then
        sellState.waitKey, sellState.waitAt = waiting.sale.key, now
        return
    end
    if now - sellState.waitAt < 3 then return end
    sellState.waitKey = nil
    sellState.started[waiting.sale.key] = true -- settes før kallet
    sellState.startedAt = now
    log("AUTOSALG starter samtale om " .. waiting.sale.carId)
    waiting.client:Interact()
end

every(1000, "Autosalg-løkke", function()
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
    { label = "Restock alerts (test mode)", key = "Aktiv", tbl = Restock,
      text = function() return onOff(Restock.Aktiv) end,
      change = function(dir) Restock.Aktiv = dir > 0; resetRestockReports() end },
    numRow("Restock: alert when below",         Restock, "BestillNaarUnder",        5,   5,   95, resetRestockReports),
    numRow("Restock: amount to order",        Restock, "AntallAaBestille",        10,  10,  100, resetRestockReports),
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
    { label = "Text side", key = "TekstVenstre", tbl = Config,
      text = function() return Config.TekstVenstre and "LEFT" or "RIGHT" end,
      change = function(dir) Config.TekstVenstre = dir < 0; placeHud() end },
    numRow("Text height (% from top)",         Config,  "TekstHoydeProsent",       5,   0,   70, placeHud),
    { label = "Show status line", text = function() return onOff(not hud.hidden) end,
      change = function(dir) hud.hidden = dir < 0 end },
}

menu.render = function()
    local out = { "=== " .. MOD_NAME .. " v" .. VERSION .. " ===   (K closes)" }
    for i, row in ipairs(menuRows) do
        local sel = (i == menu.index)
        out[#out + 1] = (sel and "> " or "   ") .. row.label .. ":  " ..
            (sel and "< " or "") .. row.text() .. (sel and " >" or "")
    end
    out[#out + 1] = "Up/Down = select   Left/Right = change (Left = OFF, Right = ON)"
    return table.concat(out, "\n")
end

-- Menyvalgene lagres i innstillinger.txt ved siden av denne filen
local settingsPath = nil
pcall(function()
    local src = debug.getinfo(1, "S").source
    local dir = src and src:gsub("^@", ""):match("^(.*[/\\])")
    if dir then settingsPath = dir .. "innstillinger.txt" end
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
    local f = io.open(settingsPath, "r")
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
    log("Innstillinger lest fra " .. settingsPath)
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

log(MOD_NAME .. " v" .. VERSION .. " lastet. K = meny, F6 = statuslinje, Num 1 = salgsbonanza, F9/F10 = dump.")
