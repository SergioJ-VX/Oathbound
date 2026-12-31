-- Oathbound: reparto en la banda.
--  · Maestro despojador (oficial): al abrir un cadáver se abre la ventana de Reparto junto al botín. "Pedir a la banda"
--    manda cada objeto a todos; cada uno contesta Principal / Segunda / Paso; la lista se ordena sola (tanques en piezas
--    de tanque, luego prioridad EP/GP) y el addon propone uno de los 4 motivos. "Entregar" da el objeto, lo apunta y lo anuncia.
--  · Resto de la banda: una ventana pequeña con cada objeto, lo que llevas puesto en esa ranura y tus botones.
-- Mensajes: LP (pedir), LR (respuesta), LE (entregado), LC (cerrar sesión).

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L
local UI = FL.UI

-- Decir algo por el chat del grupo. El cliente moderno lo tiene en C_ChatInfo y la función suelta de siempre puede
-- no estar; un fallo aquí no debe cortar el reparto.
local function Decir(texto, canal)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not f then return false end
  return pcall(f, texto, canal)
end

local sesion            -- la del maestro despojador
local peticiones = {}   -- las que me han llegado: [ses..idx] = { ses, idx, id, de, hasta, resp }

local RESP = {
  ms = { L["Principal"], "ff66d19e" }, os = { L["Segunda"], "ffffc44d" }, paso = { L["Paso"], "ffc0c8d2" }, nada = { L["Sin respuesta"], "ff666666" },
}

local function Banda()
  local nombre, tipo = FL.Instancia()
  if tipo == "raid" or tipo == "party" then return nombre end
end

-- ¿La banda en la que estoy va a dados y sin puntos? (las de 10, regla dados10)
local function ADados() return FL.BandaADados ~= nil and FL.BandaADados(Banda()) == true end
-- ¿Ensayo de puntos? Por la banda en la que estoy o, fuera de ella, por la banda del objeto.
local function Ensayo(id) return FL.BandaEnEnsayo(Banda()) or (Banda() == nil and id ~= nil and FL.ObjetoEnEnsayo(id)) or false end
FL.RepartoADados = ADados
-- ¿Estoy dentro de una de las bandas del addon? Fuera de ellas (mazmorras, mundo abierto, otras bandas) no hay puntos.
local function EnBandaConocida()
  local nombre, tipo = FL.Instancia()
  return tipo == "raid" and FL.BandaPorNombre ~= nil and FL.BandaPorNombre(nombre) ~= nil
end
-- Cómo se enseña la ventana «Botín del jefe»: "puntos" (orden por PR y coste), "dados" (banda a dados) o
-- "fuera" (mazmorra, mundo u otra banda: solo quién lo tiene en su lista, sin puntos de ninguna clase).
-- Con "fuera" la ventana no se abre: solo sale en las bandas cuyo botín lleva el addon.
-- aviso: llegó de un compañero; vale si voy en banda con él y aún no he entrado (muerto fuera, de camino)
-- y el objeto es de una de esas bandas.
local function ModoBotin(ids, aviso)
  if EnBandaConocida() then return ADados() and "dados" or "puntos" end
  local nombre, tipo = FL.Instancia()
  if tipo ~= "raid" and tipo ~= "party" and aviso and IsInRaid() then
    local o = ids[1] and FL.ObjetoBanda and FL.ObjetoBanda(ids[1])
    if o then return FL.BandaADados(o.banda) and "dados" or "puntos" end
  end
  return "fuera"
end

local function MiembrosBanda()
  local l = {}
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do
      local c = FL.ClaveUnidad("raid" .. i)
      if not c then local n = GetRaidRosterInfo(i); c = n and FL.Clave(n) end
      if c then l[#l + 1] = c end
      if i == 1 then local n = GetRaidRosterInfo(1); if n and not FL.Secreto(n) then FL.Diag("nombreBanda", n) end end
    end
  else
    l[1] = FL.Yo()
    for i = 1, 4 do
      local c = FL.ClaveUnidad("party" .. i)
      if c then l[#l + 1] = c end
    end
  end
  local set = {}
  for _, c in ipairs(l) do set[c] = true end
  FL.IndexarCortos(set)
  return l
end
FL.MiembrosBanda = MiembrosBanda

-- Clave del líder de mi banda (identifica el grupo cuando una banda se parte en dos). nil fuera de banda.
function FL.LiderBanda()
  if not IsInRaid() then return nil end
  for i = 1, GetNumGroupMembers() do
    local n, rango = GetRaidRosterInfo(i)
    if rango == 2 and n and not FL.Secreto(n) then
      return FL.ClaveUnidad("raid" .. i) or FL.Clave(n)
    end
  end
  if UnitIsGroupLeader("player") then return FL.Yo() end
  return nil
end


-- Clave del maestro despojador de la banda (nil si el reparto no es por maestro). Todos los clientes la ven igual.
local function MaestroDespojador()
  local metodo, raidID
  if C_PartyInfo and C_PartyInfo.GetLootMethod then
    local m, _, r = C_PartyInfo.GetLootMethod()
    if m == 2 then metodo, raidID = "master", r end
  elseif GetLootMethod then
    local m, _, r = GetLootMethod()
    if m == "master" then metodo, raidID = "master", r end
  end
  if metodo ~= "master" then return nil end
  if raidID then
    local c = FL.ClaveUnidad("raid" .. raidID)
    if not c then local n = GetRaidRosterInfo(raidID); c = n and FL.Clave(n) end
    return c
  end
  return FL.LiderBanda and FL.LiderBanda() or (UnitIsGroupLeader("player") and FL.Yo()) or nil
end
FL.MaestroDespojador = MaestroDespojador

local function SoyMaestroDespojador()
  return MaestroDespojador() == FL.Yo()
end
FL.SoyMaestroDespojador = SoyMaestroDespojador

-------------------------------------------------------------------------------
-- Botín del jefe para toda la banda: quien abre el cadáver manda la lista de objetos por el addon
-- y a todos se les abre una ventana con, en cada objeto, a quién le toca, el segundo y el tercero.
-- El orden lo calcula cada cliente del mismo libro y las mismas fichas, solo entre los presentes.
-------------------------------------------------------------------------------
local BJ
local filasBJ = {}
local ultimoBotin = { firma = nil, t = 0 }
local botinPendiente
local MAX_BJ = 12

-- Misma lista de objetos del mismo jefe en media hora: no se vuelve a abrir ni a mandar.
local function Firma(ids, jefe)
  local l = {}
  for _, id in ipairs(ids) do l[#l + 1] = id end
  table.sort(l)
  return (jefe or "") .. "|" .. table.concat(l, ",")
end

-------------------------------------------------------------------------------
-- Desempate con dados: si dos o más empatan del todo en el primer puesto de un objeto (misma
-- respuesta, misma prioridad de tanque y mismo PR), a ellos les sale un dado animado en su fila.
-- Cada uno tira (1-100), la tirada va a la banda por el addon (LD) y todos ven el resultado.
-- Si los dados también empatan, los empatados vuelven a tirar.
-------------------------------------------------------------------------------
local dados = {}   -- dados[id] = { lista = {clave...}, empatados = {clave=true}, tiradas = {clave=valor}, ganador, ronda }
FL.dados = dados

local function ClaveEmpate(x)
  -- el PR se compara como se enseña (2 decimales); el rol de tanque solo cuenta en piezas de tanque (grupo 1)
  return tostring(x.grupo or x.resp or "") .. "|" .. tostring(x.grupo == 1 and x.tanque or "") .. "|" .. tostring(x.prioridad or "") .. "|" .. (x.prTexto or (x.pr and FL.Num(x.pr, 2)) or "")   -- a igual prioridad, solo dados
end

-- Claves empatadas en el primer puesto (nil si no hay empate).
local function Empatados(l)
  if #l < 2 then return nil end
  local k, e = ClaveEmpate(l[1]), { l[1].clave }
  for i = 2, #l do if ClaveEmpate(l[i]) == k then e[#e + 1] = l[i].clave else break end end
  return #e >= 2 and e or nil
end

local function TextoDados(d)
  local t = {}
  for _, c in ipairs(d.lista) do
    local v = d.tiradas[c]
    t[#t + 1] = FL.Color(c) .. " " .. (v and UI.Color("ffffffff", tostring(v)) or UI.Color("ffb4bdc9", "?"))
  end
  local s = UI.Color("ffc0c8d2", L["Dados: "]) .. table.concat(t, UI.Color("ffc0c8d2", " · "))
  if d.ganador then s = s .. UI.Color("ffff8a3c", (L["  ·  Gana %s"]):format(FL.Color(d.ganador)))
  elseif d.ronda > 1 then s = s .. UI.Color("ffffaa00", L["  ·  empate: otra tirada"]) end
  return s
end

local PintarDados   -- (fila) definida más abajo, cuando existen las filas

local function ComprobarDados(id)
  local d = dados[id]
  if not d or d.ganador then return end
  local mejor, quienes = 0, {}
  for _, c in ipairs(d.lista) do
    local v = d.tiradas[c]
    if not v then return end   -- falta alguien
    if v > mejor then mejor, quienes = v, { c } elseif v == mejor then quienes[#quienes + 1] = c end
  end
  if #quienes == 1 then
    d.ganador = quienes[1]
  else
    -- empate en los dados: solo repiten los que empataron arriba
    d.lista, d.empatados, d.tiradas, d.ronda = quienes, {}, {}, d.ronda + 1
    for _, c in ipairs(quienes) do d.empatados[c] = true end
  end
end

function FL.RecibirDado(id, valor, de)
  local d = dados[id]
  if not d or not de or not d.empatados[de] or d.tiradas[de] or type(valor) ~= "number" then return end
  d.tiradas[de] = math.floor(valor)
  ComprobarDados(id)
  for _, f in ipairs(filasBJ) do if f:IsShown() and f.id == id then f.revelar = GetTime() + 1.2; C_Timer.After(1.3, function() PintarDados(f) end); PintarDados(f) end end
end

function FL.TirarDados(id)
  local d = dados[id]
  local yo = FL.Yo()
  if not d or not d.empatados[yo] or d.tiradas[yo] then return end
  local valor = math.random(1, 100)
  if not FL.modoPrueba then FL.Mandar("LD", id .. "^" .. valor, "RAID") end
  FL.RecibirDado(id, valor, yo)
  return valor
end

local function BotinActivo()
  return FL.op and FL.op.elegidos and FL.G() and (IsInRaid() or (IsInGroup and IsInGroup())) or false
end

local function ConstruirBotinJefe()
  if BJ then return BJ end
  BJ = UI.Marco("OathboundBotinJefe", 560, 300, L["Botín del jefe · Oathbound"])
  BJ.info = UI.Texto(BJ, "GameFontHighlightSmall", 470); BJ.info:SetPoint("TOPLEFT", 60, -34)
  BJ.pie = UI.Texto(BJ, "GameFontDisableSmall", 530); BJ.pie:SetPoint("BOTTOMLEFT", 12, 8)
  BJ:SetScript("OnUpdate", AnimarDados)
  BJ:Hide()
  return BJ
end

local function FilaBotinJefe(n)
  local f = filasBJ[n]
  if f then return f end
  f = CreateFrame("Button", nil, BJ.cuerpo); f:SetScript("OnClick", UI.ClicFila)
  f:SetSize(536, 54); f:SetPoint("TOPLEFT", 6, -6 - (n - 1) * 60)
  f.bg = UI.Fondo(f, 1, 1, 1, 0.04)
  f.icono = UI.IconoObjeto(f, 40); f.icono:SetPoint("LEFT", 4, 0)
  f.nombre = UI.Texto(f, "GameFontNormal", 340); f.nombre:SetPoint("TOPLEFT", 52, -7); f.nombre:SetWordWrap(false)
  f.coste = UI.Texto(f, "GameFontHighlightSmall", 130); f.coste:SetPoint("TOPRIGHT", -8, -8); f.coste:SetJustifyH("RIGHT")
  f.quien = UI.Texto(f, "GameFontHighlightSmall", 476); f.quien:SetPoint("TOPLEFT", 52, -31); f.quien:SetWordWrap(false)
  -- por puntos: los tres primeros en columnas (puesto, nombre y PR), en vez de una línea seguida
  f.cols = {}
  for i = 1, 3 do
    local c = {}
    c.n = UI.Texto(f, "GameFontHighlightSmall", 104); c.n:SetPoint("TOPLEFT", 52 + (i - 1) * 150, -31); c.n:SetWordWrap(false)
    c.pr = UI.Texto(f, "GameFontDisableSmall", 34); c.pr:SetPoint("TOPLEFT", 52 + (i - 1) * 150 + 106, -31); c.pr:SetJustifyH("LEFT"); c.pr:SetWordWrap(false)
    f.cols[i] = c
  end
  f.mas = UI.Texto(f, "GameFontDisableSmall", 34); f.mas:SetPoint("TOPRIGHT", -8, -31); f.mas:SetJustifyH("RIGHT")
  -- enCols = lista de { clave, resp, pr (texto), pintado } o nil para volver a la línea de texto
  function f.Columnas(lista)
    local hay = lista ~= nil and #lista > 0
    f.quien:SetShown(not hay)
    for i = 1, 3 do
      local c, x = f.cols[i], hay and lista[i]
      c.n:SetShown(x and true or false); c.pr:SetShown(x and true or false)
      if x then
        local nombre = x.pintado or FL.Color(x.clave)
        if x.resp == "os" and not x.pintado then
          -- un nombre largo se comería la marca de segunda: se acorta el nombre, no la marca
          local corto = FL.Corto(x.clave)
          if (strlenutf8 and strlenutf8(corto) or #corto) > 10 then
            local bytes, vistos = 0, 0
            for ch in corto:gmatch("[%z\1-\127\194-\244][\128-\191]*") do if vistos >= 9 then break end vistos = vistos + 1; bytes = bytes + #ch end
            nombre = "|c" .. FL.ColorClase(FL.ClaseDe(x.clave)) .. corto:sub(1, bytes) .. "…|r"
          end
        end
        c.n:SetText(UI.Color("ffff8a3c", tostring(i)) .. "  " .. nombre .. (x.resp == "os" and UI.Color("ff8a93a0", " " .. L["seg."]) or ""))
        c.pr:SetText(x.pr or "")
      end
    end
    f.mas:SetShown(hay and #lista > 3)
    if hay and #lista > 3 then f.mas:SetText("+" .. (#lista - 3)) end
  end
  -- al pasar el ratón por la fila sale la lista entera de los presentes que lo quieren (aquí solo caben tres o cuatro)
  f:SetScript("OnEnter", function(self)
    if not self.id then return end
    local hay = FL.TipQuienLoQuiere and FL.TipQuienLoQuiere(self, self.id, rawget(self, "presentes"))
    local detalle = rawget(self, "detalleCoste")
    if not detalle then return end
    if not hay then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(UI.NombreObjeto(self.id)) end
    GameTooltip:AddLine(detalle, 0.75, 0.78, 0.82, true)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- dado animado: solo lo ven los empatados en el primer puesto, y desaparece al tirar
  local b = CreateFrame("Button", nil, f)
  b:SetSize(40, 40); b:SetPoint("RIGHT", -8, 2)
  b.tex = b:CreateTexture(nil, "ARTWORK"); b.tex:SetAllPoints(); b.tex:SetTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Up")
  b:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Highlight", "ADD")
  b:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Down")
  b.num = UI.Texto(b, "GameFontNormalLarge", 40); b.num:SetPoint("CENTER", 0, 0); b.num:SetJustifyH("CENTER"); b.num:Hide()
  b.pista = UI.Texto(f, "GameFontNormalSmall", 90); b.pista:SetPoint("RIGHT", b, "LEFT", -4, 0); b.pista:SetJustifyH("RIGHT"); b.pista:SetText(UI.Color("ffff8a3c", L["Empate: tira"]))
  b:SetScript("OnClick", function() if f.id then FL.TirarDados(f.id) end end)
  b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:SetText(L["Empate total en el primer puesto"]); GameTooltip:AddLine(L["Tira los dados (1-100): lo ve toda la banda. Gana la tirada más alta."], 1, 1, 1, true); GameTooltip:Show() end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:Hide()
  f.dado = b
  filasBJ[n] = f
  return f
end

-- Qué enseña la fila de un objeto empatado: texto con las tiradas y, al empatado que aún no tiró, el dado.
PintarDados = function(f)
  local d = f.id and dados[f.id]
  local yo = FL.Yo()
  if not d or not f.textoEmpate then f.dado:Hide(); f.dado.pista:Hide(); return end
  f.Columnas(nil)
  f.quien:SetText(f.textoEmpate .. "  " .. TextoDados(d))
  local pendiente = d.empatados[yo] and not d.tiradas[yo] and not d.ganador
  local rodando = f.revelar and GetTime() < f.revelar
  f.dado:SetShown(pendiente or rodando)
  f.dado.pista:SetShown(pendiente and not rodando)
  f.dado:SetEnabled(pendiente and not rodando)
  f.dado.num:SetShown(rodando)
  UI.PintarFila(f.bg, d.ganador == yo or pendiente, 0.04)
end

-- Animación: el dado pendiente se balancea; mientras se revela una tirada, gira y pasa números.
local function AnimarDados()
  local t = GetTime()
  for _, f in ipairs(filasBJ) do
    if f:IsShown() and f.dado:IsShown() and f.dado.tex.SetRotation then
      if f.revelar and t < f.revelar then
        f.dado.tex:SetRotation((t * 14) % (2 * math.pi))
        f.dado.num:SetText(tostring(math.random(1, 100)))
      else
        f.dado.tex:SetRotation(math.sin(t * 5) * 0.3)
        local e = 1 + 0.08 * math.sin(t * 5)
        f.dado:SetSize(40 * e, 40 * e)
      end
    end
  end
end

-- Los tres primeros de un objeto entre los presentes: lista de { clave, resp } y cuántos quedan fuera de la banda.
local function Primeros(id, presentes)
  local l, fuera = {}, 0
  for _, x in ipairs(FL.QuienLoQuiere(id)) do if presentes[x.clave] then l[#l + 1] = x else fuera = fuera + 1 end end
  return l, fuera
end

-- Pinta la ventana. ids = lista de ids de objeto; jefe = nombre o ""; de = quién abrió el cadáver;
-- orden = (opcional) lo que calculó quien abrió el cadáver: orden[id] = { {clave, resp}, ... }.
-- Si mi libro da otro orden, mando el suyo (todos ven lo mismo) y pido ponerme al día.
-- Devuelve las filas pintadas (para las pruebas).
FL.botinDesfasado = false
-- muestra = (solo /ob ejemplo) muestra[n] = lista inventada de { clave, resp, prTexto, pintado } para el objeto n.º n.
function FL.MostrarBotinJefe(ids, jefe, de, orden, modo, muestra)
  ConstruirBotinJefe()
  FL.cuadro.quieren = nil
  local firma = Firma(ids, jefe)
  if BJ.firma ~= firma then BJ.firma = firma; for k in pairs(dados) do dados[k] = nil end end
  local presentes = {}
  for _, c in ipairs(MiembrosBanda()) do presentes[c] = true end
  local desfasado = false
  -- Banda de 10: se reparte a dados, así que la ventana solo informa de quién lo tiene en su lista (sin puestos ni PR).
  modo = modo or ModoBotin(ids, orden ~= nil)
  local fuera_ = modo == "fuera"
  local aDados = modo ~= "puntos"
  BJ.aDados = aDados; BJ.modo = modo
  local enGrupo = not IsInRaid()
  local n = 0
  for _, id in ipairs(ids) do
    if n >= MAX_BJ then break end
    n = n + 1
    local f = FilaBotinJefe(n)
    f.id = id; f.textoEmpate = nil; f.revelar = nil; f.presentes = presentes; f.detalleCoste = nil
    f.Columnas(nil)
    f.icono:Poner(id)
    f.nombre:SetText(UI.NombreObjeto(id))
    local info = FL.InfoObjeto(id)
    if info and info.ilvl and info.ranura and FL.RANURA[info.ranura] then
      f.coste:SetText(UI.Color("ffe0b483", (L["%s GP"]):format(FL.Num(FL.CosteGP(info.ilvl, info.ranura)))))
      if not aDados then f.detalleCoste = (L["Cuesta %s GP · para segunda especialización, %s GP"]):format(FL.Num(FL.CosteGP(info.ilvl, info.ranura)), FL.Num(FL.CosteGP(info.ilvl, info.ranura, true))) end
    else
      f.coste:SetText("")
    end
    local l, fuera = Primeros(id, presentes)
    if muestra then l, fuera = muestra[n] or {}, 0 end
    local suyo = not aDados and orden and orden[id]
    if aDados then f.coste:SetText(fuera_ and "" or UI.Color("ffe0b483", L["A dados · no cuesta puntos"])) end
    if suyo then
      for i = 1, 3 do
        local a, b = l[i], suyo[i]
        if (a and a.clave) ~= (b and b.clave) or (a and a.resp) ~= (b and b.resp) then desfasado = true end
      end
      if desfasado then
        local mios = {}
        for _, x in ipairs(l) do mios[x.clave] = x end
        l = {}
        for _, x in ipairs(suyo) do l[#l + 1] = { clave = x.clave, resp = x.resp, prTexto = x.prTexto, lista = mios[x.clave] and mios[x.clave].lista } end
      end
    end
    if #l == 0 then
      if enGrupo then
        f.quien:SetText(UI.Color("ffb4bdc9", L["Nadie del grupo lo tiene en su lista"]))
      else
        f.quien:SetText(UI.Color("ffb4bdc9", L["Nadie de la banda lo tiene en su lista"] .. (fuera > 0 and (L[" · %d fuera de la banda"]):format(fuera) or "")))
      end
    elseif aDados then
      -- quién lo quiere, sin orden de reparto: primero los de Principal, luego los de Segunda, por nombre
      table.sort(l, function(a, b)
        if (a.resp == "os") ~= (b.resp == "os") then return b.resp == "os" end
        return a.clave < b.clave
      end)
      local t = {}
      for i = 1, math.min(4, #l) do
        local x = l[i]
        t[#t + 1] = FL.Color(x.clave) .. (x.resp == "os" and UI.Color("ff8a93a0", " " .. L["seg."]) or "")
      end
      if #l > 4 then t[#t + 1] = UI.Color("ffc0c8d2", (L["+%d más"]):format(#l - 4)) end
      f.quien:SetText(UI.Color("ffc0c8d2", L["En su lista: "]) .. table.concat(t, UI.Color("ffc0c8d2", ", ")))
    else
      local t = {}
      for i = 1, math.min(3, #l) do
        local x = l[i]
        local pr = x.prTexto or FL.Num(FL.Jugador(x.clave).pr, 2)
        local sig = l[i + 1]
        t[#t + 1] = (L["%d.º %s"]):format(i, x.pintado or FL.Color(x.clave)) .. UI.Color("ffc0c8d2", " (" .. (x.resp == "os" and L["Segunda"] or L["Principal"]) .. ", PR " .. pr .. ")")
      end
      if #l > 3 then t[#t + 1] = UI.Color("ffc0c8d2", (L["+%d más"]):format(#l - 3)) end
      f.quien:SetText(table.concat(t, "  ·  "))
      local cols = {}
      for i, x in ipairs(l) do cols[i] = { clave = x.clave, resp = x.resp, pintado = x.pintado, pr = x.prTexto or FL.Num(FL.Jugador(x.clave).pr, 2) } end
      f.Columnas(cols)
      local e = not muestra and Empatados(l)
      if e then
        if not dados[id] then
          local d = { lista = e, empatados = {}, tiradas = {}, ronda = 1 }
          for _, c in ipairs(e) do d.empatados[c] = true end
          dados[id] = d
        end
        local nombres = {}
        for _, c in ipairs(e) do nombres[#nombres + 1] = FL.Color(c) end
        local x = l[1]
        f.textoEmpate = UI.Color("ffffaa00", L["Empate: "]) .. table.concat(nombres, ", ") .. UI.Color("ffc0c8d2", " (" .. (x.resp == "os" and L["Segunda"] or L["Principal"]) .. ", PR " .. (x.prTexto or FL.Num(FL.Jugador(x.clave).pr, 2)) .. ")")
      end
    end
    local mio = false
    if aDados then for _, x in ipairs(l) do if x.clave == FL.Yo() then mio = true end end else mio = #l > 0 and l[1].clave == FL.Yo() end
    UI.PintarFila(f.bg, mio, 0.04)   -- en brasa, lo que te toca a ti (a dados: lo que tienes en tu lista)
    PintarDados(f)
    f:Show()
  end
  for i = n + 1, #filasBJ do filasBJ[i]:Hide() end
  BJ.textos = {}
  for i = 1, n do BJ.textos[i] = filasBJ[i].quien:GetText() end
  -- con muchos objetos las filas se aprietan para que la ventana no se salga de la pantalla
  local paso = n > 6 and 56 or 62
  for i = 1, n do filasBJ[i]:ClearAllPoints(); filasBJ[i]:SetPoint("TOPLEFT", 6, -6 - (i - 1) * paso) end
  BJ:SetHeight(106 + n * paso)
  BJ.info:SetText(((jefe and jefe ~= "") and (jefe .. " · ") or "") .. (#ids == 1 and L["1 objeto"] or (L["%d objetos"]):format(#ids)) .. (de and (L[" · abrió el cadáver %s"]):format(FL.Color(de)) or ""))
  FL.botinDesfasado = desfasado
  if muestra then
    BJ.pie:SetText(UI.Color("ffff8a3c", L["EJEMPLO: jugadores y puntos inventados. No se envía ni se apunta nada."]))
  elseif fuera_ then
    BJ.pie:SetText(L["Solo informa de quién lo tiene en su lista, entre los presentes. Aquí no hay puntos: ni cuesta ni se apunta."])
  elseif aDados then
    BJ.pie:SetText(L["Quién lo tiene en su lista, entre los presentes. Se reparte a dados. «seg.» = segunda especialización."])
    -- la primera vez se aparta hacia abajo: arriba se abre la ventana de la tirada
    if rawget(BJ, "apartada") ~= true then BJ.apartada = true; BJ:ClearAllPoints(); BJ:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 150) end
  elseif desfasado then
    BJ.pie:SetText(UI.Color("ffffaa00", L["Tu libro va atrasado: se muestra el orden de quien abrió el cadáver y se pide la puesta al día."]))
    if FL.Hola then pcall(FL.Hola) end
  else
    BJ.pie:SetText(L["Orden por lista y PR, solo entre los presentes. «seg.» = segunda especialización. Pasa el ratón para ver a todos y el coste."])
  end
  BJ:Show()
  return n
end

local function AbrirBotinJefe(ids, jefe, de, firma, orden, modo)
  if ultimoBotin.firma == firma and time() - ultimoBotin.t < 1800 then return false end
  ultimoBotin.firma, ultimoBotin.t = firma, time()
  if (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) then
    botinPendiente = { ids = ids, jefe = jefe, de = de, orden = orden, modo = modo }
    return true
  end
  FL.MostrarBotinJefe(ids, jefe, de, orden, modo)
  return true
end
FL.Evento("PLAYER_REGEN_ENABLED", function()
  if botinPendiente then local p = botinPendiente; botinPendiente = nil; pcall(FL.MostrarBotinJefe, p.ids, p.jefe, p.de, p.orden, p.modo) end
end)

-- /ob ejemplo: la ventana «Botín del jefe» con dos objetos de banda, para verla sin esperar a que caiga nada.
-- Solo se abre en esta pantalla: no se manda a nadie ni se apunta nada.
function FL.ObjetosDeEjemplo()
  -- tres épicos de equipo del primer jefe de una banda por puntos (si todas van a dados, de la primera):
  -- así se ve como en una raid de verdad, con coste y orden donde los hay
  local banda
  for _, x in ipairs(FL.BANDAS or {}) do if not FL.BandaADados(x.nombre) then banda = x break end end
  banda = banda or (FL.BANDAS or {})[1]
  local ids = {}
  for _, j in ipairs(banda and banda.jefes or {}) do
    for _, o in ipairs(j.objetos) do
      if #ids < 3 and (o[4] or 0) >= 4 and FL.EsEquipo(o) then ids[#ids + 1] = o[1] end
    end
    if #ids >= 3 then break end
  end
  return ids, banda
end
function FL.EjemploBotin()
  if (InCombatLockdown and InCombatLockdown()) then FL.Msg(L["En combate no se puede abrir: prueba al salir."]) return end
  local ids, banda = FL.ObjetosDeEjemplo()
  if #ids == 0 then return end
  local dados_ = FL.BandaADados(banda.nombre)
  -- jugadores inventados: el primero con cinco interesados, el segundo con uno de segunda especialización, el tercero sin nadie
  local function J(nombre, clase, resp, pr) return { clave = nombre, resp = resp, prTexto = FL.Num(pr, 2), pintado = "|c" .. FL.ColorClase(clase) .. nombre .. "|r" } end
  local muestra = {
    { J("Thrakka", "WARRIOR", "ms", 3.42), J("Zulmara", "SHAMAN", "ms", 2.87), J("Borgrim", "HUNTER", "ms", 1.95), J("Nessa", "ROGUE", "os", 4.10), J("Okul", "DRUID", "os", 0.66) },
    { J("Velisa", "PRIEST", "ms", 2.31), J("Durnak", "MAGE", "os", 3.05) },
  }
  FL.MostrarBotinJefe(ids, (L["Ejemplo · %s"]):format(banda.nombre), nil, nil, dados_ and "dados" or "puntos", muestra)
  FL.Msg(L["Ventana de ejemplo con jugadores y puntos inventados. No se envía ni se apunta nada."])
end

-- Quien abre el cadáver: manda la lista a la banda (LB) y abre su ventana.
function FL.AnunciarBotinJefe()
  if not BotinActivo() or not GetNumLootItems or not EnBandaConocida() then return end
  -- a dados o fuera de banda la ventana solo informa de quién lo tiene en su lista: no viaja ningún orden
  local aDados = not EnBandaConocida() or ADados()
  local ids = {}
  for slot = 1, (GetNumLootItems() or 0) do
    local link = GetLootSlotLink(slot)
    local _, _, _, _, calidad = GetLootSlotInfo(slot)
    local id = link and tonumber(link:match("item:(%d+)"))
    if id and (calidad or 0) >= (FL.op.calidadMin or 4) then ids[#ids + 1] = id end
  end
  if #ids == 0 then return end
  local jefe = FL.ultimoJefe and GetTime() - FL.ultimoJefe.cuando < 1200 and FL.ultimoJefe.nombre or ""
  local firma = Firma(ids, jefe)
  if AbrirBotinJefe(ids, jefe, FL.Yo(), firma, nil, ModoBotin(ids, false)) and not FL.modoPrueba then
    -- con cada objeto van sus tres primeros según mi libro: id:clave/resp,clave/resp,...
    FL.cuadro.quieren = nil
    local presentes = {}
    for _, c in ipairs(MiembrosBanda()) do presentes[c] = true end
    local partes = {}
    for _, id in ipairs(ids) do
      local l = aDados and {} or Primeros(id, presentes)
      local t = {}
      for i = 1, math.min(3, #l) do t[#t + 1] = FL.Esc(l[i].clave) .. "/" .. l[i].resp .. "/" .. FL.Esc(FL.Num(FL.Jugador(l[i].clave).pr, 2)) end
      partes[#partes + 1] = id .. ":" .. table.concat(t, ",")
    end
    -- a dados va con otro nombre (LJ): una versión antigua, que no sabe de dados, enseñaría un orden por puntos
    FL.Mandar(aDados and "LJ" or "LB", table.concat({ FL.Esc(jefe), table.concat(partes, "~") }, "^"), "RAID")
  end
end
FL.Evento("LOOT_OPENED", function() pcall(FL.AnunciarBotinJefe) end)

function FL.RecibirBotinJefe(datos, de, tipo)
  if not BotinActivo() then return end
  local p = FL.Partir(datos, "^")
  local jefe = FL.Desesc(p[1] or "")
  local ids, orden = {}, {}
  for parte in (p[2] or ""):gmatch("[^~]+") do
    local id, resto = parte:match("^(%d+):?(.*)$")
    id = tonumber(id)
    if id then
      ids[#ids + 1] = id
      local l = {}
      for k, r, pr in resto:gmatch("([^,/]+)/(%a+)/?([^,]*)") do l[#l + 1] = { clave = FL.Desesc(k), resp = r, prTexto = pr ~= "" and FL.Desesc(pr) or nil } end
      orden[id] = l
    end
  end
  if #ids == 0 then return end
  local modo = ModoBotin(ids, true)
  if modo == "fuera" then return end   -- mazmorra, mundo abierto u otra banda: ahí no sale
  AbrirBotinJefe(ids, jefe, de, Firma(ids, jefe), modo == "puntos" and orden or nil, modo)
end

-------------------------------------------------------------------------------
-- Ventana del maestro despojador
-------------------------------------------------------------------------------
local V   -- ventana
local seleccion = { item = 1, cand = nil, motivo = nil }

local function ItemSel() return sesion and sesion.items[seleccion.item] end

-- Quién ha ganado ya esta noche (12 h) una pieza de principal en esta banda: a dados va detrás de los demás.
local function GanadoresDeHoy()
  local r, g = {}, FL.G()
  local banda = Banda()
  if not g then return r end
  local anuladas = {}
  for _, e in pairs(g.libro) do if e.k == "anula" and e.x then anuladas[e.x] = true end end
  for _, e in pairs(g.libro) do
    if e.k == "gp" and e.o == "ms" and e.r ~= "libre" and e.p and e.p[1] and not anuladas[e.id] and time() - (e.t or 0) < 43200 and (e.t or 0) >= FL.Corte()
      and (not banda or not e.b or FL.MismaBanda(e.b, banda)) then r[e.p[1]] = true end
  end
  return r
end

-- A dados: principal sin pieza esta noche, principal con pieza, segunda; dentro de cada grupo, la tirada más alta
-- (y, si empatan y vuelven a tirar, el desempate). Quien no ha tirado va al final de su grupo.
local function OrdenarADados(l, it)
  local gano = GanadoresDeHoy()
  for _, x in ipairs(l) do
    x.tirada = it.tiradas and it.tiradas[x.clave] or nil
    x.desempate = it.desempates and it.desempates[x.clave] or nil
    x.yaGano = gano[x.clave] == true
    x.grupoDados = (x.resp == "ms" and (x.yaGano and 2 or 1)) or (x.resp == "os" and 3) or 4
  end
  table.sort(l, function(a, b)
    if a.grupoDados ~= b.grupoDados then return a.grupoDados < b.grupoDados end
    if (a.tirada or -1) ~= (b.tirada or -1) then return (a.tirada or -1) > (b.tirada or -1) end
    if (a.desempate or -1) ~= (b.desempate or -1) then return (a.desempate or -1) > (b.desempate or -1) end
    return a.clave < b.clave
  end)
end

-- Los que empatan en cabeza (mismo grupo, misma tirada y mismo desempate), si son dos o más.
local function EmpateADados(l)
  local p = l[1]
  if not p or p.grupoDados > 3 or not p.tirada then return nil end
  local e = {}
  for _, x in ipairs(l) do
    if x.grupoDados == p.grupoDados and x.tirada == p.tirada and x.desempate == p.desempate then e[#e + 1] = x.clave end
  end
  return #e >= 2 and e or nil
end

local function Candidatos(it)
  if sesion and rawget(sesion, "ejemplo") then return rawget(it, "muestra") or {} end   -- /ob ejemplo reparto: gente inventada
  local l = {}
  local vistos = {}
  for clave, r in pairs(it.resp) do l[#l + 1] = { clave = clave, resp = r.resp, nota = r.nota }; vistos[clave] = true end
  local aDados = sesion and rawget(sesion, "dados") == true
  for _, clave in ipairs(MiembrosBanda()) do
    if aDados and not vistos[clave] then
      l[#l + 1] = { clave = clave, resp = it.pedido and "nada" or nil }   -- a dados la lista de deseos no cuenta: se tira
    elseif not vistos[clave] then
      -- Antes de pedir, lo que diga su lista de deseos sirve de respuesta provisional.
      local d = FL.DeseosDe(clave)[it.id]
      -- Mientras no conteste, vale lo que diga su lista de deseos: así el reparto ya propone a alguien nada más abrirse.
      l[#l + 1] = { clave = clave, resp = (d and d.r) or (it.pedido and "nada") or nil, deLista = d ~= nil }
    end
  end
  for _, x in ipairs(l) do local d = FL.DeseosDe(x.clave)[it.id]; x.lista = d and d.n end
  FL.OrdenarCandidatos(l, it.tanque)
  if aDados then OrdenarADados(l, it) return l end
  -- dos copias de lo mismo (dos fichas de set iguales): quien ya se ha llevado una va detrás del resto que la pide
  local tiene, hay = {}, false
  for _, x in ipairs(sesion and sesion.items or {}) do if x ~= it and x.id == it.id and x.ganador then tiene[x.ganador] = true; hay = true end end
  if hay then
    local piden, repiten, resto = {}, {}, {}
    for _, x in ipairs(l) do
      if x.resp ~= "ms" and x.resp ~= "os" then resto[#resto + 1] = x
      elseif tiene[x.clave] then x.repite = true; repiten[#repiten + 1] = x
      else piden[#piden + 1] = x end
    end
    for _, x in ipairs(repiten) do piden[#piden + 1] = x end
    for _, x in ipairs(resto) do piden[#piden + 1] = x end
    l = piden
  end
  return l
end

-- Una tirada del juego (/roll) vista en el chat: 1-100 es para principal y 1-99 para segunda. Vale la primera de cada
-- uno para el objeto que se está tirando; en un desempate, una más de cada empatado. Sirve igual con o sin addon.
function FL.RecibirTirada(nombre, valor, minimo, maximo)
  if not sesion or rawget(sesion, "dados") ~= true or not nombre or type(valor) ~= "number" then return false end
  if minimo ~= 1 or (maximo ~= 100 and maximo ~= 99) then return false end
  local it
  for _, x in ipairs(sesion.items) do if rawget(x, "tirando") == true and not x.ganador then it = x end end
  if not it then return false end
  -- Una tirada que llega nada más abrir el objeto es de alguien que iba tarde con el anterior: no se cuenta.
  if it.pedidoT and GetTime() - it.pedidoT < 3 then FL.Diag("tiradaTemprana", nombre); return false end
  local clave
  local buscada = FL.Clave(nombre)
  local miembros = MiembrosBanda()
  for _, c in ipairs(miembros) do if c == buscada or c == nombre or FL.Corto(c) == nombre then clave = c end end
  if not clave then
    -- por si el mensaje trae solo el nombre y no el apellido: vale si no hay dos en la banda que empiecen igual
    local n = 0
    for _, c in ipairs(miembros) do if FL.Corto(c):match("^(%S+)") == nombre then clave = c; n = n + 1 end end
    if n ~= 1 then clave = nil end
  end
  if not clave then return false end
  it.tiradas = it.tiradas or {}
  it.resp = it.resp or {}
  if it.tiradas[clave] == nil then
    it.tiradas[clave] = valor
    it.resp[clave] = { resp = maximo == 100 and "ms" or "os", nota = it.resp[clave] and it.resp[clave].nota }
  elseif rawget(it, "empatados") and it.empatados[clave] then
    -- desempate: una tirada más de cada empatado (si vuelven a empatar, otra, que pesa menos que la anterior)
    it.desempates = it.desempates or {}
    it.desempates[clave] = (it.desempates[clave] or 0) * 1000 + valor
    it.empatados[clave] = nil
  else return false end
  seleccion.cand = nil
  FL.RefrescarReparto()
  return true
end

do
  -- «%s tira los dados y obtiene %d (%d-%d)» en el idioma del cliente
  local patron = type(RANDOM_ROLL_RESULT) == "string" and RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
  -- (algunos idiomas numeran los huecos: %1$s, %2$d...)
  patron = patron:gsub("%%%d%$([sd])", "%%%1")
  patron = "^" .. patron:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
  FL.Evento("CHAT_MSG_SYSTEM", function(msg)
    if not sesion or FL.Secreto(msg) or type(msg) ~= "string" then return end
    local nombre, valor, minimo, maximo = msg:match(patron)
    if nombre then FL.RecibirTirada(nombre, tonumber(valor), tonumber(minimo), tonumber(maximo)) end
  end)
end

local function CanalGrupo() return IsInRaid() and "RAID" or (IsInGroup and IsInGroup() and "PARTY") or nil end
FL.CanalGrupo = CanalGrupo

local ajenas = {}        -- id de objeto -> { de, t }: otro oficial ya lo está repartiendo (me llegó su petición)
local ESPERA = 20        -- segundos tras preguntar en los que «Entregar» pide confirmación si falta gente por contestar

-- Quién de la banda no ha contestado todavía a este objeto (sin contarme a mí, que reparto).
local function Faltan(it)
  local l = {}
  if not it.pedido or (sesion and rawget(sesion, "ejemplo")) then return l end
  local yo = FL.Yo()
  for _, clave in ipairs(MiembrosBanda()) do
    if clave ~= yo and not (it.resp and it.resp[clave]) then l[#l + 1] = clave end
  end
  return l
end

-- Segundos que quedan de espera para este objeto (0 si ya han contestado todos o ha pasado el plazo).
local function EsperaDe(it)
  if not it.pedidoT or it.ganador then return 0 end
  local queda = ESPERA - (GetTime() - it.pedidoT)
  if queda <= 0 or #Faltan(it) == 0 then return 0 end
  return math.ceil(queda)
end

-- ¿Consta ya en el libro una entrega de este objeto en la última media hora? (otro oficial, o yo antes de recargar)
-- Las de esta misma sesión no cuentan: si han caído dos copias, la segunda es otra.
local function EntregaReciente(id)
  local g = FL.G()
  if not g then return nil end
  local anuladas, mejor = {}, nil
  for _, x in ipairs(sesion and sesion.items or {}) do if x.apunte then anuladas[x.apunte] = true end end
  for _, e in pairs(g.libro) do if e.k == "anula" and e.x then anuladas[e.x] = true end end
  for _, e in pairs(g.libro) do
    if e.k == "gp" and e.i == id and not anuladas[e.id] and math.abs(time() - (e.t or 0)) < 1800 and (e.t or 0) >= FL.Corte() and (not mejor or e.t > mejor.t) then mejor = e end
  end
  return mejor
end
FL.EntregaReciente = EntregaReciente

-- La línea que ve toda la banda al entregar: quién se lo lleva, por qué y quién iba detrás, con sus números.
-- cands = lista ya ordenada (con el PR de ANTES de cobrar el objeto); sel = la fila elegida. Un solo mensaje, corto.
-- Si el oficial se lo da a alguien que no iba primero, no se inventa un motivo: sale el que eligió y nada más.
-- Por qué se lo lleva esa persona y no otra, en pocas palabras: va al historial, a la ventana y al aviso.
-- Devuelve (detalle o nil, aMano): aMano = el oficial eligió a alguien que no iba el primero.
function FL.DetalleEntrega(sel, cands, motivo, sorteo)
  if not sel or motivo == "libre" or motivo == "otro" then return nil, false end
  local function pide(x) return x and (x.resp == "ms" or x.resp == "os") end
  local pos
  for i, x in ipairs(cands) do if x.clave == sel.clave then pos = i end end
  -- quién iba por delante pidiéndolo (la lista ya viene en el orden del reparto)
  local delante
  if pos then for i = 1, pos - 1 do if pide(cands[i]) then delante = delante or cands[i] end end end
  local partes = {}
  if motivo == "dados" then
    if sel.desempate then partes[#partes + 1] = (L["desempate %d"]):format(sel.desempate % 1000) end
    if pide(sel) and not sel.tirada then partes[#partes + 1] = L["sin tirada"] end
    if not delante then
      -- alguien sacó más pero iba detrás: ya lleva pieza de principal hoy, o lo pedía para segunda
      local mas
      for _, x in ipairs(cands) do
        if x.clave ~= sel.clave and pide(x) and x.tirada and sel.tirada and x.tirada > sel.tirada and (x.grupoDados or 0) > (sel.grupoDados or 0)
          and (not mas or x.tirada > mas.tirada) then mas = x end
      end
      if mas then
        partes[#partes + 1] = (mas.grupoDados == 2 and L["%s sacó %d, pero ya ganó una pieza de principal hoy"] or L["%s sacó %d, pero para segunda"]):format(FL.Corto(mas.clave), mas.tirada)
      elseif sel.yaGano and sel.resp == "ms" then
        partes[#partes + 1] = L["ya ganó una hoy, pero nadie más la pidió para principal"]
      end
    end
  else
    if pide(sel) and not delante then
      -- quien tenía más prioridad pero ya se llevó otra copia de este mismo objeto
      for _, x in ipairs(cands) do
        if x.clave ~= sel.clave and x.repite and pide(x) and (x.resp == sel.resp or x.resp == "ms") and (x.pr or 0) > (sel.pr or 0) then
          partes[#partes + 1] = (L["%s tenía más prioridad, pero ya se llevó una"]):format(FL.Corto(x.clave)) break
        end
      end
      local sig
      if pos then for i = pos + 1, #cands do if pide(cands[i]) then sig = cands[i] break end end end
      if sig and sig.grupo == sel.grupo and sig.prVista ~= nil and sig.prVista == sel.prVista and sig.prioridad == sel.prioridad and sig.resp == sel.resp then
        partes[#partes + 1] = (sorteo and L["empate con %s, decidido a dados"] or L["empate con %s"]):format(FL.Corto(sig.clave))
      end
    end
  end
  local aMano = delante ~= nil or not pide(sel)
  if delante then
    partes[#partes + 1] = (L["elegido a mano por el oficial; por delante iba %s"]):format(FL.Corto(delante.clave))
  elseif not pide(sel) then
    partes[#partes + 1] = L["elegido a mano por el oficial; no lo había pedido"]
  end
  if #partes == 0 then return nil, aMano end
  return table.concat(partes, " · "), aMano
end

function FL.TextoEntrega(sel, cands, motivo, enlace, gp, sorteo)
  local quien = FL.Corto(sel.clave)
  local function pide(x) return x and (x.resp == "ms" or x.resp == "os") end
  local pos, sig
  for i, x in ipairs(cands) do if x.clave == sel.clave then pos = i end end
  if pos then for i = pos + 1, #cands do if pide(cands[i]) then sig = cands[i] break end end end
  if motivo == "libre" then
    return (L["[Oathbound] %s: nadie lo pide, lo guarda %s para desencantar o para el banco (0 GP)"]):format(enlace, quien)
  end
  if motivo == "dados" then
    local t = (L["[Oathbound] %s gana %s a dados%s%s"]):format(quien, enlace, sel.tirada and (" (" .. sel.tirada .. ")") or "",
      sel.resp == "os" and L[" · secundaria"] or "")
    if not sel.tirada then
      if select(2, FL.DetalleEntrega(sel, cands, motivo, sorteo)) then t = t .. ". " .. L["Decisión del oficial"] end
      return t
    end
    -- alguien sacó más pero iba detrás: ya lleva pieza de principal hoy, o lo pedía para secundaria
    local mas
    for _, x in ipairs(cands) do
      if x.clave ~= sel.clave and pide(x) and x.tirada and x.tirada > sel.tirada and (x.grupoDados or 0) > (sel.grupoDados or 0)
        and (not mas or x.tirada > mas.tirada) then mas = x end
    end
    if mas then
      t = t .. ". " .. (mas.grupoDados == 2 and L["%s sacó %d, pero ya lleva pieza de principal hoy"] or L["%s sacó %d, pero para secundaria"]):format(FL.Corto(mas.clave), mas.tirada)
    end   -- quién iba detrás no se dice: solo quién lo recibe, el objeto y el motivo
    if select(2, FL.DetalleEntrega(sel, cands, motivo, sorteo)) then t = t .. ". " .. L["Decisión del oficial"] end
    return t
  end
  local nombreMotivo = FL.MOTIVO[motivo] and FL.MOTIVO[motivo].nombre or motivo
  local cola = " · " .. FL.Num(gp) .. " GP"
  local primero = pos == 1 or (pos and not pide(cands[pos - 1]))
  if pos then for i = 1, pos - 1 do if pide(cands[i]) then primero = false end end end
  if not primero or not pide(sel) or motivo == "otro" or (motivo ~= "puntos" and motivo ~= "tanque" and motivo ~= "segunda") then
    local aMano = motivo ~= "otro" and select(2, FL.DetalleEntrega(sel, cands, motivo, sorteo))
    return (L["[Oathbound] %s recibe %s · %s · %s GP"]):format(quien, enlace, nombreMotivo .. (aMano and (" · " .. L["decisión del oficial"]) or ""), FL.Num(gp))
  end
  local pr = FL.Num(sel.pr or 0, 2)
  local porque
  if sel.grupo == 1 and motivo == "tanque" then
    porque = sel.tanque == "mt" and L["por ser tanque principal"] or L["por ser tanque"]
  elseif sel.resp == "os" then
    porque = (L["para secundaria, nadie lo pidió de principal (prioridad %s)"]):format(pr)
  else
    porque = (L["por prioridad: %s"]):format(pr)
  end
  local detras
  if not sig then
    detras = L["Nadie más lo pidió"]
  elseif sig.grupo == sel.grupo and sig.prVista == sel.prVista and sig.prioridad == sel.prioridad and not (sel.grupo == 1 and sig.tanque ~= sel.tanque) then
    -- empate a dos decimales: lo deciden los dados
    if sorteo then detras = (L["Empate con %s: lo decidieron los dados"]):format(FL.Corto(sig.clave))
    else detras = (L["Empate con %s"]):format(FL.Corto(sig.clave)) end
  end   -- si había un segundo sin empate, no se nombra: el aviso dice quién lo recibe, el objeto y el motivo
  if not detras then return (L["[Oathbound] %s recibe %s %s%s"]):format(quien, enlace, porque, cola) end
  return (L["[Oathbound] %s recibe %s %s. %s%s"]):format(quien, enlace, porque, detras, cola)
end

local function TextoCoste(it, motivo)
  local info = FL.InfoObjeto(it.id)
  local v = FL.CostePorMotivo(info, motivo)
  return v, info
end

local filasCand = {}

local function FilaCandidato(n)
  local f = filasCand[n]
  if f then return f end
  f = CreateFrame("Button", nil, V.lista.contenido)
  f:SetSize(370, 30)
  f:SetPoint("TOPLEFT", 0, -(n - 1) * 31)
  f.bg = UI.Fondo(f, 1, 1, 1, 0.04)
  f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(22, 22); f.clase:SetPoint("LEFT", 4, 0)
  f.nombre = UI.Texto(f, "GameFontHighlight", 120); f.nombre:SetPoint("LEFT", 30, 8)
  f.sub = UI.Texto(f, "GameFontDisableSmall", 128); f.sub:SetPoint("LEFT", 30, -7); f.sub:SetWordWrap(false)
  f.resp = UI.Insignia(f); f.resp:SetPoint("CENTER", f, "LEFT", 209, 0)
  f.pr = UI.Texto(f, "GameFontNormal", 60); f.pr:SetPoint("LEFT", 262, 0); f.pr:SetJustifyH("CENTER")
  f.lleva1 = UI.IconoObjeto(f, 22); f.lleva1:SetPoint("LEFT", 326, 0)
  f.lleva2 = UI.IconoObjeto(f, 22); f.lleva2:SetPoint("LEFT", 349, 0)
  f:SetScript("OnClick", function(self)
    seleccion.cand = self.clave
    seleccion.motivo = nil
    FL.RefrescarReparto()
  end)
  f:SetScript("OnEnter", function(self)
    if not self.datos then return end
    local d = self.datos
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(FL.Color(d.clave))
    if sesion and rawget(sesion, "dados") == true then
      -- a dados no cuentan los puntos: la tirada y si ya lleva pieza de principal esta noche
      if d.tirada then GameTooltip:AddDoubleLine(L["Tirada"], tostring(d.tirada), 0.8, 0.8, 0.8, 1, 1, 1) end
      if d.yaGano then GameTooltip:AddLine(L["Ya lleva una pieza de principal esta noche: tira detrás."], 0.88, 0.71, 0.51, true) end
    else
      GameTooltip:AddDoubleLine(L["Prioridad"], FL.Num(d.pr, 2) .. (d.prioridad and "" or L[" (bajo el EP mínimo)"]), 0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:AddDoubleLine("EP / GP", FL.Num(d.ep, 1) .. " / " .. FL.Num(d.gp, 1), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    if d.tanque then GameTooltip:AddLine(d.tanque == "mt" and L["Tanque principal"] or L["Tanque secundario"], 0.45, 0.65, 1) end
    if d.nota and d.nota ~= "" then GameTooltip:AddLine(L["Nota: "] .. d.nota, 1, 1, 1, true) end
    local j = FL.Jugador(d.clave)
    if #j.objetos > 0 then
      local u = j.objetos[#j.objetos]
      GameTooltip:AddLine(L["Último objeto: "] .. UI.NombreObjeto(u.i) .. " (" .. FL.Hace(u.t) .. ")", 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  filasCand[n] = f
  return f
end

local function Lleva(clave, it)
  local g = FL.G()
  local f = g and g.fichas[clave]
  local info = FL.InfoObjeto(it.id)
  local casillas = info and info.ranura and FL.CASILLAS[info.ranura]
  if not f or not casillas then return nil, nil end
  local a = f.equipo[casillas[1]]
  local b = casillas[2] and f.equipo[casillas[2]]
  return a and a.id, b and b.id
end

-- Objetos que tengo a medias de repartir (cadáver abierto hace menos de media hora): los señalan el icono del minimapa
-- y la barra lateral.
function FL.BotinPendiente()
  if not sesion or rawget(sesion, "ejemplo") or FL.modoPrueba or not FL.EsOficial() or time() - (sesion.t or 0) > 1800 then return 0 end
  local n = 0
  for _, it in ipairs(sesion.items) do
    if not it.ganador and not it.ajeno and not rawget(it, "consta") then n = n + 1 end
  end
  return n
end
function FL.RepartoAbierto() return V ~= nil and V:IsShown() and true or false end

function FL.RefrescarReparto()
  if FL.PintarPendiente then FL.PintarPendiente() end
  if not V or not V:IsShown() or not sesion then return end
  -- lista de objetos
  for i, b in ipairs(V.objetos) do
    local it = sesion.items[i]
    if it then
      b:Show(); b.icono:Poner(it.id)
      b.sel:SetShown(i == seleccion.item)
      local estado
      if it.ganador then estado = UI.Color("ff66d19e", L["Entregado a "] .. FL.Corto(it.ganador))
      elseif it.pedido then
        local n = 0 for _ in pairs(it.resp) do n = n + 1 end
        estado = UI.Color("ffff8a3c", n == 1 and L["Pidiendo · 1 respuesta"] or (L["Pidiendo · %d respuestas"]):format(n))
      elseif it.ajeno then estado = UI.Color("ffffc44d", (L["Lo reparte %s"]):format(FL.Corto(it.ajeno)))
      elseif rawget(it, "consta") then estado = UI.Color("ffffc44d", L["Ya consta entregado"])
      elseif sesion.dados then estado = UI.Color("ffc0c8d2", L["En cola: se tira después"])
      else estado = UI.Color("ffc0c8d2", L["Sin pedir"]) end
      b.estado:SetText(estado)
      b.nombre:SetText(UI.NombreObjeto(it.id))
    else
      b:Hide()
    end
  end
  local it = ItemSel()
  V.vacio:SetShown(not it)
  if not it then V.detalle:Hide() return end
  V.detalle:Show()
  local info = FL.InfoObjeto(it.id)
  V.grande:Poner(it.id)
  V.nombre:SetText(UI.NombreObjeto(it.id))
  V.ranura:SetText((info and (info.ranuraTexto or info.subtipo) or "") .. (info and info.ilvl and (L[" · nivel "] .. info.ilvl) or "")
    .. (it.tanque and UI.Color("ff6fa8ff", L[" · pieza de tanque"]) or ""))
  V.tanque:SetChecked(it.tanque and true or false)
  V.tanque:SetShown(V.cambiando == true)
  V.pedir:SetText(it.pedido and L["Volver a pedir"] or L["Pedir a la banda"])
  V.pedir:SetEnabled(not it.ganador)
  -- lo mío lo pido aquí mismo: al oficial no le sale además la ventana pequeña
  local mia = it.resp and it.resp[FL.Yo()]
  for _, b in ipairs(V.mias) do b:Destacar(mia ~= nil and mia.resp == b.resp); b:SetEnabled(not it.ganador) end
  V.lista:SetHeight(V.cambiando == true and 176 or 248)
  local cands = Candidatos(it)
  if not seleccion.cand or it.ganador then
    local primero = cands[1]
    if primero and primero.resp and primero.resp ~= "paso" and primero.resp ~= "nada" then seleccion.cand = primero.clave end
  end
  for n, d in ipairs(cands) do
    local f = FilaCandidato(n)
    f.clave, f.datos = d.clave, d
    UI.PonerIconoClase(f.clase, d.clase or FL.ClaseDe(d.clave))
    f.nombre:SetText(d.pintado or FL.Color(d.clave))
    local sub = {}
    if d.tanque then sub[#sub + 1] = UI.Color("ff6fa8ff", d.tanque == "mt" and L["Tanque principal"] or L["Tanque secundario"]) end
    if d.fijo then sub[#sub + 1] = UI.Color("ff66d19e", L["Fijo"]) end
    if d.repite then sub[#sub + 1] = UI.Color("ffffc44d", L["ya lleva una"]) end
    if d.lista then sub[#sub + 1] = UI.Color("ffff8a3c", (L["lista n.º %d"]):format(d.lista)) end
    if d.nota and d.nota ~= "" then sub[#sub + 1] = d.nota end
    f.sub:SetText(table.concat(sub, " · "))
    local r = RESP[d.resp or "nada"] or RESP.nada
    -- sin contestar todavía: vale su lista, y se dice
    if d.resp or it.pedido then f.resp:Poner(r[1] .. (d.deLista and L[" (lista)"] or ""), r[2]) else f.resp:Hide() end
    f.pr:SetText(FL.Num(d.pr, 2))
    if sesion.dados then
      -- a dados: la tirada en vez de la prioridad, y quién va detrás por llevar ya una pieza de principal esta noche
      f.pr:SetText(d.tirada and (d.tirada .. (d.desempate and (" +" .. (d.desempate % 1000)) or "")) or "-")
      sub = {}
      if d.yaGano and d.resp == "ms" then sub[#sub + 1] = UI.Color("ffffc44d", L["ya ganó una hoy"]) end
      if it.empatados and it.empatados[d.clave] then sub[#sub + 1] = UI.Color("ffff7f50", L["empate: tira otra vez"]) end
      if d.nota and d.nota ~= "" then sub[#sub + 1] = d.nota end
      f.sub:SetText(table.concat(sub, " · "))
    end
    local a, b = Lleva(d.clave, it)
    f.lleva1:SetShown(a ~= nil); if a then f.lleva1:Poner(a) end
    f.lleva1:SetPoint("LEFT", b and 326 or 338, 0)   -- uno solo, centrado bajo «Lleva»
    f.lleva2:SetShown(b ~= nil); if b then f.lleva2:Poner(b) end
    UI.PintarFila(f.bg, d.clave == seleccion.cand, 0.04)
    f:Show()
  end
  for n = #cands + 1, #filasCand do filasCand[n]:Hide() end
  V.lista.contenido:SetSize(370, math.max(10, #cands * 31))
  -- motivo
  local candSel
  for _, d in ipairs(cands) do if d.clave == seleccion.cand then candSel = d end end
  local sugerido = FL.MotivoSugerido(candSel or cands[1])
  local motivo = seleccion.motivo or sugerido
  if sesion.dados then
    -- a dados no hay motivos que elegir: o se gana a dados, o no lo quiere nadie y alguien lo guarda
    local c = candSel or cands[1]
    sugerido = (c and (c.resp == "ms" or c.resp == "os")) and "dados" or "libre"
    motivo, V.cambiando = sugerido, false
  end
  if V.cols and V.cols[3] then V.cols[3]:SetText(sesion.dados and L["Tirada"] or L["Prioridad"]) end
  if motivo == "otro" then V.cambiando = true end   -- «Otro motivo» pide escribirlo: la casilla tiene que verse
  for _, b in ipairs(V.motivos) do
    local m = b.motivo
    b:SetText((m.clave == motivo and "» " or "") .. m.nombre .. (m.clave == sugerido and " *" or ""))
    b:Destacar(m.clave == motivo)
    b:SetShown(V.cambiando == true)
  end
  V.otro:SetShown(V.cambiando == true)
  V.cambiar:SetText(V.cambiando == true and L["Listo"] or L["Cambiar motivo"])
  V.cambiar:SetShown(not it.ganador and not sesion.dados)
  V.repetir:SetShown(not it.ganador and sesion.dados == true and it.pedido == true)
  local v = TextoCoste(it, motivo)
  if sesion.dados then v = 0 end
  local m = FL.MOTIVO[motivo]
  V.resumen:SetText(it.ganador and UI.Color("ff66d19e", L["Entregado."])
    or (candSel and (sesion.dados and (FL.Color(candSel.clave) .. " · " .. UI.Color(m.color, m.nombre) .. " · " .. L["no cuesta puntos"])
      or (L["%s · %s · %s GP"]):format(candSel.pintado or FL.Color(candSel.clave), UI.Color(m.color, m.nombre), v and FL.Num(v) or "?"))
      or L["Elige a quién en la lista."]))
  local faltan = it.ganador and {} or Faltan(it)
  local pie
  if #faltan > 0 then
    local nombres = {}
    for i = 1, math.min(4, #faltan) do nombres[i] = FL.Corto(faltan[i]) end
    pie = UI.Color("ffffc44d", (L["Sin contestar todavía (%d): %s"]):format(#faltan, table.concat(nombres, ", ") .. (#faltan > 4 and "..." or "")))
  elseif V.cambiando ~= true then
    pie = L["Para dárselo a otra persona, pulsa su nombre en la lista."]
  end
  local detalle = candSel and not it.ganador and FL.DetalleEntrega(candSel, cands, motivo, dados[it.id] and dados[it.id].ganador == candSel.clave)
  if detalle then
    -- el caso concreto manda sobre la frase general del motivo
    V.explica:SetText(UI.Color("ffffc44d", detalle:sub(1, 1):upper() .. detalle:sub(2) .. ".") .. (pie and ("\n" .. pie) or ""))
  else
    V.explica:SetText(m.texto .. ((motivo == sugerido and not sesion.dados) and L["  (* lo que propone el addon)"] or "") .. (pie and ("\n" .. pie) or ""))
  end
  if it.aviso and not it.ganador and it.confirmar and GetTime() - it.confirmar.t < 8 then
    -- el aviso ocupa el sitio del resumen; si trae segunda línea, va en el texto de debajo (que si no se quita, para que no se pisen)
    local titular, resto = it.aviso:match("^(.-)\n(.*)$")
    V.resumen:SetText(UI.Color("ffff7f50", titular or it.aviso))
    V.explica:SetText(resto or "")
  end
  local espera = EsperaDe(it)
  V.entregar:SetText(espera > 0 and (L["Entregar (%d s)"]):format(espera) or L["Entregar"])
  V.entregar:SetEnabled(candSel ~= nil and not it.ganador)
end

local function TextoPeticion(it, idx, segundos)
  return table.concat({ FL.Esc(sesion.id), idx, it.id, it.tanque and 1 or 0, segundos or 90, FL.Esc(sesion.jefe or ""), rawget(sesion, "dados") == true and "d" or "", rawget(it, "ronda") or 0 }, "^")
end

-- Alguien de la banda acaba de entrar, reconectar o recargar (LQ) y se ha perdido la pregunta: se le repite a él solo
-- lo que sigo preguntando. Lo que ya contestó se conserva; si contesta otra cosa, vale lo último.
local repetidas = {}   -- remitente -> momento de la última repetición
local function RepetirPeticiones(de)
  if not sesion or rawget(sesion, "ejemplo") or not FL.EsOficial() or de == FL.Yo() then return end
  local esta = false
  for _, c in ipairs(MiembrosBanda()) do if c == de then esta = true break end end
  if not esta then return end
  local ahora = GetTime()
  if repetidas[de] and ahora - repetidas[de] < 10 then return end
  repetidas[de] = ahora
  for i, it in ipairs(sesion.items) do
    if it.pedido and not it.ganador and not it.ajeno and (rawget(sesion, "dados") ~= true or it.tirando) then
      local queda = math.max(30, math.floor(90 - (ahora - (it.pedidoT or ahora))))
      FL.Mandar("LP", TextoPeticion(it, i, queda), "WHISPER", de)
    end
  end
end

local function Pedir(it, idx, callado)
  if rawget(sesion, "ejemplo") then FL.Msg(L["Ejemplo: aquí se preguntaría a la banda. No se envía nada."]) return end
  it.pedido = true
  it.pedidoT = GetTime()
  it.ajeno = nil
  it.resp = it.resp or {}
  -- (el 7.º campo dice que va a dados: las versiones anteriores lo ignoran)
  FL.Mandar("LP", TextoPeticion(it, idx), "RAID")
  if rawget(sesion, "dados") == true then
    -- las tiradas no dicen para qué objeto son: se tira un objeto cada vez, y este pasa a ser el que se está tirando
    for _, x in ipairs(sesion.items) do x.tirando = false end
    it.tirando = true
    it.tiradas = it.tiradas or {}
    local canal = CanalGrupo()
    if canal and not callado and not FL.modoPrueba then
      local info = FL.InfoObjeto(it.id)
      Decir(("[Oathbound] %s a dados: /roll 100 si es para tu principal, /roll 99 si es para secundaria."):format(info and info.link or UI.NombreObjeto(it.id)), canal)
    end
  end
  -- lo mío lo pido en esta misma ventana (botones «Tú») y no en otra encima
end

-- La línea de una entrega a la banda: aviso de banda si soy líder o ayudante (salvo las rezagadas), si no por el chat.
FL.entregasPendientes = {}   -- [id de apunte] = línea que saldrá al cerrarse el comercio
local avisados = {}          -- [id de apunte] = true: su aviso ya salió
-- Lo pendiente se guarda también con las variables del addon: si recargo la interfaz entre apuntar y comerciar, la
-- línea sigue esperando su comercio en vez de perderse.
local function Guardadas()
  if not FL.db then return nil end
  FL.db.entregas = FL.db.entregas or { pend = {}, avis = {} }
  FL.db.entregas.pend = FL.db.entregas.pend or {}; FL.db.entregas.avis = FL.db.entregas.avis or {}
  return FL.db.entregas
end
local function SoltarPendiente(id)
  local l = FL.entregasPendientes[id]
  FL.entregasPendientes[id] = nil
  local g = Guardadas()
  if g then g.pend[id] = nil end
  return l
end
local function ArmarPendiente(id, espera)
  C_Timer.After(espera, function()
    local l = SoltarPendiente(id)
    if l then
      FL.EntregaAvisada(id)
      FL.AnunciarEntrega(l, true)
    end
  end)
end
function FL.EntregaAvisada(id)
  avisados[id] = true
  local g = Guardadas()
  if g then g.avis[id] = time() end
end
function FL.EntregaPendiente(id, linea)
  FL.entregasPendientes[id] = linea
  local g = Guardadas()
  if g then g.pend[id] = { l = linea, t = time(), a = FL.Yo() } end
  ArmarPendiente(id, 180)
end
function FL.AnunciarEntrega(linea, discreta)
  if not IsInRaid() then
    if IsInGroup and IsInGroup() then Decir(linea, "PARTY") end
    return
  end
  local mando = UnitIsGroupLeader("player") or (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
  Decir(linea, (mando and not discreta) and "RAID_WARNING" or "RAID")
end
local ultimaEntrega = -10   -- momento de la última entrega: un doble clic no debe entregar también el objeto siguiente
FL.PedirObjeto = Pedir

local function Entregar()
  local it = ItemSel()
  if not it or not seleccion.cand then return end
  if rawget(sesion, "ejemplo") then
    -- de mentira: se marca en la ventana y nada más (ni libro, ni chat, ni maestro despojador)
    it.ganador = seleccion.cand; seleccion.cand = nil
    FL.Msg(L["Ejemplo: aquí se apuntaría en el libro y se avisaría a la banda. No se ha hecho nada."])
    FL.RefrescarReparto()
    return
  end
  if GetTime() - ultimaEntrega < 1.5 then return end
  local cands = Candidatos(it)
  local candSel
  for _, d in ipairs(cands) do if d.clave == seleccion.cand then candSel = d end end
  local motivo = seleccion.motivo or FL.MotivoSugerido(candSel)
  local v, info = TextoCoste(it, motivo)
  local aDados = sesion.dados == true
  if aDados then
    if not candSel then return end
    motivo = (candSel.resp == "ms" or candSel.resp == "os") and "dados" or "libre"
    v, info = 0, FL.InfoObjeto(it.id)
    -- ensayo de puntos: se entrega a dados igual, pero la pieza cobra su GP
    if motivo == "dados" and Ensayo(it.id) then v = info and FL.CosteGP(info.ilvl, info.ranura, candSel.resp == "os") end
  end
  if not v then FL.Msg(L["El juego aún no ha cargado ese objeto; vuelve a pulsar en un momento."]) return end
  -- Dos frenos, que se saltan pulsando otra vez: el objeto ya consta entregado hace poco (otro oficial, o yo antes de
  -- recargar: se cobraría dos veces), o falta gente por contestar y acabo de preguntar.
  -- (la confirmación tiene que ser un segundo clic de verdad, no el rebote de un doble clic)
  local desde = it.confirmar and GetTime() - it.confirmar.t
  if desde and desde < 0.7 then return end
  local confirmado = it.confirmar and desde < 8 and it.confirmar.cand == seleccion.cand
  if not confirmado then
    local aviso
    local previa = EntregaReciente(it.id)
    if previa then
      aviso = (L["Ojo: %s ya apuntó este objeto para %s hace %d min. Si es otra copia, pulsa «Entregar» otra vez."]):format(
        FL.Corto(previa.a), FL.Corto(previa.p and previa.p[1] or "?"), math.max(0, math.floor((time() - previa.t) / 60)))
    else
      local espera = EsperaDe(it)
      if espera > 0 then aviso = (L["Aún no han contestado %d. Espera %d s o pulsa «Entregar» otra vez para dárselo ya."]):format(#Faltan(it), espera) end
    end
    -- a dados, empate en cabeza: vuelven a tirar los empatados (se anuncia una vez)
    -- a dados: falta el desempate de alguien, o la persona elegida pidió con el botón de una versión anterior y no ha tirado
    if not aviso and aDados and motivo == "dados" then
      local pend = {}
      for c in pairs(it.empatados or {}) do pend[#pend + 1] = FL.Corto(c) end
      table.sort(pend)
      if #pend > 0 then
        aviso = (L["Falta la tirada de desempate de %s.\nPulsa «Entregar» otra vez solo si quieres dárselo ya a quien tienes elegido."]):format(table.concat(pend, ", "))
      elseif not candSel.tirada then
        aviso = (L["%s lo ha pedido pero no ha tirado.\nSu versión del addon no tira sola: que escriba /roll 100. Pulsa «Entregar» otra vez para dárselo sin tirada."]):format(FL.Corto(candSel.clave))
      end
    end
    local empate = not aviso and aDados and EmpateADados(cands)
    if empate then
      local nombres, pendiente = {}, false
      for _, c in ipairs(empate) do nombres[#nombres + 1] = FL.Corto(c); if it.empatados and it.empatados[c] then pendiente = true end end
      if not pendiente then
        it.empatados = {}
        for _, c in ipairs(empate) do it.empatados[c] = true end
        local canal = CanalGrupo()
        if canal and not FL.modoPrueba then
          Decir(("[Oathbound] Empate a %d entre %s: volved a tirar (/roll 100)."):format(cands[1].tirada, table.concat(nombres, ", ")), canal)
        end
      end
      aviso = (L["Empate entre %s: vuelven a tirar.\nPulsa «Entregar» otra vez solo si quieres dárselo ya a quien tienes elegido."]):format(table.concat(nombres, ", "))
    end
    if aviso then
      it.confirmar = { t = GetTime(), cand = seleccion.cand }
      it.aviso = aviso
      FL.RefrescarReparto()
      return
    end
  end
  it.confirmar, it.aviso = nil, nil
  local m = FL.MOTIVO[motivo]
  local texto = m.nombre .. (candSel and candSel.nota and candSel.nota ~= "" and (": " .. candSel.nota) or "")
  if motivo == "dados" then
    texto = m.nombre .. (candSel.resp == "os" and (" · " .. L["Segunda"]) or "") .. (candSel.tirada and (": " .. candSel.tirada) or "")
    if v > 0 then
      texto = L["Ensayo"] .. " · " .. texto
      -- a quién le habría tocado por puntos, entre los que lo pedían (solo lo ve quien reparte)
      local pide = {}
      for _, d in ipairs(cands) do if d.resp == "ms" or d.resp == "os" then pide[d.clave] = true end end
      for _, x in ipairs(FL.QuienLoQuiere(it.id)) do
        if pide[x.clave] then FL.Msg((L["Ensayo: por puntos le tocaría a %s."]):format(FL.Corto(x.clave))) break end
      end
    end
  end
  do
    local sorteo_ = dados[it.id] and dados[it.id].ganador == seleccion.cand
    local detalle = FL.DetalleEntrega(candSel, cands, motivo, sorteo_)
    if detalle then texto = texto .. " · " .. detalle end
  end
  if motivo == "otro" then
    local escrito = V.otro:GetText()
    if not escrito or escrito:gsub("%s", "") == "" then FL.Msg(L["Escribe el motivo en la casilla de «Otro motivo»."]) return end
    texto = escrito
  end
  local e, err = FL.Apuntar({ k = "gp", p = { seleccion.cand }, v = v, m = texto, i = it.id, l = info and info.ilvl, s = info and info.ranura,
    o = (motivo == "segunda" or (motivo == "dados" and candSel.resp == "os")) and "os" or "ms", r = motivo, b = Banda(), j = sesion.jefe })
  if not e then FL.Msg(err) return end
  it.ganador = seleccion.cand
  it.apunte = e.id
  ultimaEntrega = GetTime()
  -- dar el objeto si soy el maestro despojador y el cadáver sigue abierto
  local dado = false
  if it.slot and GiveMasterLoot and GetMasterLootCandidate then
    for i = 1, 40 do
      local n = GetMasterLootCandidate(it.slot, i)
      if n and FL.Clave(n) == seleccion.cand then pcall(GiveMasterLoot, it.slot, i); dado = true; break end
    end
  end
  if not dado then
    FL.Msg(motivo == "libre" and (L["Apuntado. %s guarda %s para desencantar o para el banco."]):format(FL.Corto(seleccion.cand), info and info.link or UI.NombreObjeto(it.id))
      or (L["Apuntado. Entrégale %s a %s por comercio."]):format(info and info.link or UI.NombreObjeto(it.id), FL.Corto(seleccion.cand)))
  end
  if not FL.modoPrueba then
    FL.Mandar("LE", table.concat({ FL.Esc(sesion.id), seleccion.item, FL.Esc(seleccion.cand), motivo }, "^"), "RAID")
    if IsInRaid() and FL.op.anunciar then
      local sorteo = dados[it.id] and dados[it.id].ganador == seleccion.cand
      local linea = FL.TextoEntrega(candSel or { clave = seleccion.cand }, cands, motivo, info and info.link or (info and info.nombre) or L["objeto"], v, sorteo)
      -- el chat corta a 255 bytes: si no cabe (nombres largos), sale la versión corta de siempre
      if #linea > 250 then linea = (L["[Oathbound] %s recibe %s · %s · %s GP"]):format(FL.Corto(seleccion.cand), info and info.link or (info and info.nombre) or L["objeto"], m.nombre, FL.Num(v)) end
      -- Un solo mensaje por objeto: si lo he dado ya (maestro despojador) o no hay que dárselo a nadie, sale ahora;
      -- si falta entregarlo por comercio, sale al cerrarse ese comercio (o a los 3 minutos, si no pasa por mis manos).
      if dado or motivo == "libre" or seleccion.cand == FL.Yo() then
        FL.EntregaAvisada(e.id)
        FL.AnunciarEntrega(linea)
      else
        FL.EntregaPendiente(e.id, linea)
      end
    end
  end
  seleccion.cand, seleccion.motivo = nil, nil
  V.cambiando = false
  -- pasar al siguiente objeto sin entregar
  for i, x in ipairs(sesion.items) do if not x.ganador then seleccion.item = i break end end
  -- a dados: se abre la tirada del siguiente objeto que quede
  if aDados then
    it.tirando = false
    for i, x in ipairs(sesion.items) do
      -- (un objeto añadido a mano que entretanto ya entregó otro oficial no se vuelve a preguntar)
      if not x.ganador and not x.slot and not x.pedido and EntregaReciente(x.id) then x.consta = true end
      if not x.ganador and not x.ajeno and not rawget(x, "consta") then seleccion.item = i; Pedir(x, i); break end
    end
  end
  FL.RefrescarReparto()
end

local function Construir()
  V = UI.Marco("OathboundReparto", 660, 540, L["Reparto de botín · Oathbound"], true)
  local c = V.cuerpo
  V.cambiando = false   -- motivos y «pieza de tanque» plegados: el addon ya los propone
  V.info = UI.Texto(V, "GameFontHighlightSmall", 560); V.info:SetPoint("TOPLEFT", 60, -34)
  -- columna de objetos
  V.objetos = {}
  for i = 1, 8 do
    local b = CreateFrame("Button", nil, c)
    b:SetSize(210, 44); b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 46)
    b.bg = UI.Fondo(b, 1, 1, 1, 0.04)
    b.sel = b:CreateTexture(nil, "ARTWORK"); b.sel:SetAllPoints(); b.sel:SetTexture("Interface\\Buttons\\WHITE8X8"); b.sel:SetVertexColor(1, 0.42, 0.12, 0.20)
    b.icono = UI.IconoObjeto(b, 36); b.icono:SetPoint("LEFT", 4, 0)
    b.icono.alClic = function() seleccion.item = i; seleccion.cand = nil; seleccion.motivo = nil; V.cambiando = false; FL.RefrescarReparto() end
    b.nombre = UI.Texto(b, "GameFontHighlightSmall", 160); b.nombre:SetPoint("TOPLEFT", 46, -7); b.nombre:SetWordWrap(false)
    b.estado = UI.Texto(b, "GameFontDisableSmall", 160); b.estado:SetPoint("TOPLEFT", 46, -24); b.estado:SetWordWrap(false)
    b:SetScript("OnClick", function(self) if UI.ClicFila(self) then return end; self.icono.alClic() end)
    V.objetos[i] = b
  end
  -- detalle
  local d = CreateFrame("Frame", nil, c)
  d:SetPoint("TOPLEFT", 224, -6); d:SetPoint("BOTTOMRIGHT", -6, 6)
  V.detalle = d
  V.vacio = UI.Texto(V, "GameFontHighlight", 380); V.vacio:SetPoint("TOPLEFT", 228, -70); V.vacio:SetSpacing(4)
  V.vacio:SetText(L["No hay nada por repartir."] .. "\n" .. UI.Color("ffb4bdc9", L["Abre el cadáver de un jefe y el botín sale aquí solo, o añade un objeto abajo."])); V.vacio:Hide()
  V.grande = UI.IconoObjeto(d, 40); V.grande:SetPoint("TOPLEFT", 0, 0)
  V.nombre = UI.Texto(d, "GameFontNormalLarge", 330); V.nombre:SetPoint("TOPLEFT", 48, -2)
  V.ranura = UI.Texto(d, "GameFontDisableSmall", 330); V.ranura:SetPoint("TOPLEFT", 48, -24)
  V.tanque = UI.Casilla(d, L["Pieza de tanque"], function(si) local it = ItemSel() if it then it.tanque = si; FL.RefrescarReparto() end end,
    L["Si está marcada, el tanque principal y el secundario que la pidan para su especialización principal van primero."])
  V.tanque:SetPoint("BOTTOMLEFT", 156, 0)
  V.pedir = UI.Boton(d, L["Pedir a la banda"], 130, 22, function() local it = ItemSel() if it then Pedir(it, seleccion.item); FL.RefrescarReparto() end end,
    L["A la banda ya se le ha preguntado al abrir el reparto. Esto vuelve a mandar la ventana con Principal, Segunda o Paso, por si alguien la cerró o acaba de entrar."])
  V.pedir:SetPoint("TOPLEFT", 280, -48)
  local tu = UI.Texto(d, "GameFontNormalSmall", 26); tu:SetPoint("TOPLEFT", 2, -53); tu:SetText(L["Tú:"])
  V.mias = {}
  for n, r in ipairs({ { "ms", L["Principal"] }, { "os", L["Segunda"] }, { "paso", L["Paso"] } }) do
    local b = UI.Boton(d, r[2], 76, 22, function()
      local it = ItemSel()
      if not it or it.ganador then return end
      if rawget(sesion, "ejemplo") then return end
      it.resp = it.resp or {}
      if sesion.dados and r[1] ~= "paso" then
        -- a dados también tira el oficial: la primera tirada es la que vale
        if it.tiradas and it.tiradas[FL.Yo()] then return end
        if not it.tirando then FL.Msg(L["Primero pide este objeto a la banda: las tiradas valen para el objeto que se está pidiendo."]) return end
        if RandomRoll then RandomRoll(1, r[1] == "ms" and 100 or 99) end
        return
      end
      it.resp[FL.Yo()] = { resp = r[1] }
      seleccion.cand = nil
      FL.RefrescarReparto()
    end, L["Tu propia respuesta a este objeto. Tú no recibes la ventana pequeña: la pides aquí."])
    b:SetPoint("TOPLEFT", 30 + (n - 1) * 80, -48)
    b.resp = r[1]
    V.mias[n] = b
  end
  V.cols = UI.Columnas(d, -76, { { L["Jugador"], 30, 120 }, { L["Respuesta"], 160, 98, "CENTER" }, { L["Prioridad"], 262, 60, "CENTER" }, { L["Lleva"], 328, 42, "CENTER" } }, 0, 370)
  V.lista = UI.Desplazable(d, "OathboundRepartoLista")
  V.lista:SetPoint("TOPLEFT", 0, -98); V.lista:SetSize(390, 184)
  -- motivos: los 4 de siempre + otro
  V.motivos = {}
  local lista = {}
  for _, m in ipairs(FL.MOTIVOS) do lista[#lista + 1] = m end
  lista[#lista + 1] = FL.MOTIVO_OTRO
  for n, m in ipairs(lista) do
    local b = UI.Boton(d, m.nombre, n <= 4 and 196 or 120, 22, function() seleccion.motivo = m.clave; FL.RefrescarReparto() end, m.texto)
    local col, fila = (n - 1) % 2, math.floor((n - 1) / 2)
    b:SetPoint("TOPLEFT", col * 200, -274 - fila * 24)
    b.motivo = m
    V.motivos[n] = b
  end
  V.otro = UI.Caja(d, 260, L["Motivo escrito para «Otro motivo»"]); V.otro:SetPoint("TOPLEFT", 130, -323)
  V.resumen = UI.Texto(d, "GameFontHighlight", 400); V.resumen:SetPoint("TOPLEFT", 0, -350)
  V.explica = UI.Texto(d, "GameFontDisableSmall", 400); V.explica:SetPoint("TOPLEFT", 0, -368)
  V.entregar = UI.Boton(d, L["Entregar"], 140, 26, Entregar, L["Apunta el objeto en el libro, lo da (si eres el maestro despojador) y lo anuncia en la banda."])
  V.entregar:Destacar(true)
  V.entregar:SetPoint("BOTTOMRIGHT", 0, 0)
  V.cambiar = UI.Boton(d, L["Cambiar motivo"], 150, 26, function() V.cambiando = not V.cambiando; FL.RefrescarReparto() end,
    L["El addon ya propone el motivo (marcado con *). Ábrelo solo si hay que cambiarlo: prioridad de tanque, segunda especialización, nadie lo quiere u otro motivo escrito."])
  V.cambiar:SetPoint("BOTTOMLEFT", 0, 0)
  -- a dados: borrar las tiradas de este objeto y pedirlas otra vez (alguien tiró para otro objeto, un lío con los desempates...)
  V.repetir = UI.Boton(d, L["Repetir tiradas"], 150, 26, function()
    local it = ItemSel()
    if not it or it.ganador or not sesion.dados then return end
    it.tiradas, it.desempates, it.empatados, it.confirmar, it.aviso = {}, nil, nil, nil, nil
    it.ronda = (it.ronda or 0) + 1   -- con la ronda nueva, a quien tiene el addon le vuelve a salir la ventana con los botones
    for clave, r in pairs(it.resp or {}) do if r.resp ~= "paso" then it.resp[clave] = nil end end
    seleccion.cand = nil
    local canal = FL.CanalGrupo and FL.CanalGrupo()
    if canal and not FL.modoPrueba then Decir("[Oathbound] Se repiten las tiradas de este objeto: las anteriores no valen.", canal) end
    FL.PedirObjeto(it, seleccion.item)
    FL.RefrescarReparto()
  end, L["Borra las tiradas de este objeto y vuelve a pedirlas a la banda. Para cuando alguien ha tirado tarde, para otro objeto o hay cualquier duda."])
  V.repetir:SetPoint("BOTTOMLEFT", 0, 0)
  -- añadir a mano (botín de grupo o comercio)
  V.mano = UI.Caja(V, 200, L["Mayús+clic en un objeto para añadirlo a mano (por ejemplo, si se reparte por comercio)"])
  V.mano:SetPoint("BOTTOMLEFT", 136, 4)
  local tm = UI.Texto(V, "GameFontDisableSmall", 124); tm:SetPoint("BOTTOMLEFT", 12, 9); tm:SetText(L["Añadir otro objeto:"])
  local anadir = UI.Boton(V, L["Añadir"], 70, 20, function()
    local i = FL.InfoObjeto(V.mano:GetText())
    if not i then FL.Msg(L["Pon un objeto (mayús+clic en su enlace)."]) return end
    if sesion and rawget(sesion, "ejemplo") then return end
    FL.AbrirReparto({ { id = i.id } })
    V.mano:SetText("")
  end)
  anadir:SetPoint("LEFT", V.mano, "RIGHT", 4, 0)
  C_Timer.NewTicker(1, function()
    if not V:IsShown() or not sesion then return end
    local it = ItemSel()
    if it and ((it.pedidoT and GetTime() - it.pedidoT < ESPERA + 2) or it.confirmar) then
      if it.confirmar and GetTime() - it.confirmar.t >= 8 then it.confirmar, it.aviso = nil, nil end
      FL.RefrescarReparto()
    end
  end)
  V:SetScript("OnHide", function()
    if sesion and rawget(sesion, "ejemplo") then sesion = nil   -- el ejemplo se va al cerrar: no deja nada a medias
    elseif sesion and not FL.modoPrueba then FL.Mandar("LC", FL.Esc(sesion.id), "RAID") end
    if FL.PintarPendiente then FL.PintarPendiente() end
  end)
end

-- Abre la ventana de reparto con los objetos dados (o los del cadáver abierto).
function FL.AbrirReparto(objetos)
  if not FL.EsOficial() then FL.Msg(L["El reparto lo llevan los oficiales."]) return end
  if not V then Construir() end
  if sesion and rawget(sesion, "ejemplo") then sesion = nil; V:Hide() end   -- un reparto de verdad sustituye al ejemplo
  local estabaOculta = not V:IsShown()
  local nuevos = objetos or {}
  if not objetos and GetNumLootItems then
    for slot = 1, GetNumLootItems() do
      local link = GetLootSlotLink(slot)
      local _, _, _, _, calidad = GetLootSlotInfo(slot)
      local id = link and tonumber(link:match("item:(%d+)"))
      if id and (calidad or 0) >= (FL.op.calidadMin or 4) then nuevos[#nuevos + 1] = { id = id, slot = slot } end
    end
  end
  local jefe = FL.ultimoJefe and GetTime() - FL.ultimoJefe.cuando < 1200 and FL.ultimoJefe.nombre or nil
  -- Volver a abrir el mismo cadáver no empieza una sesión nueva (se perderían las respuestas).
  local ids = {}
  for _, o in ipairs(nuevos) do ids[#ids + 1] = o.id end
  table.sort(ids)
  local firma = table.concat(ids, ",")
  -- (solo cuenta como «el mismo cadáver» lo que vino de un cadáver: una sesión de objetos añadidos a mano no tiene firma)
  if objetos ~= nil then firma = "" end
  local mismoCadaver = sesion and firma ~= "" and sesion.firma == firma and time() - sesion.t < 1800 and sesion.jefe == jefe
  -- con el identificador del cadáver se reconoce aunque ya se haya entregado parte del botín
  local guid = objetos == nil and nuevos[1] and GetLootSourceInfo and GetLootSourceInfo(nuevos[1].slot) or nil
  if type(guid) ~= "string" or FL.Secreto(guid) then guid = nil end
  if guid and sesion and sesion.guid then mismoCadaver = sesion.guid == guid and time() - sesion.t < 1800 end
  if not sesion or (objetos == nil and #nuevos > 0 and not mismoCadaver) or (not V:IsShown() and not mismoCadaver and time() - (sesion.t or 0) > 1800) then
    sesion = { id = FL.Yo() .. "#" .. time(), items = {}, jefe = jefe, t = time(), firma = firma, guid = guid,
      -- a dados dentro de la banda de 10, y también si se reparte después, fuera, algo que cayó allí
      dados = ADados() or (Banda() == nil and nuevos[1] ~= nil and FL.ObjetoADados ~= nil and FL.ObjetoADados(nuevos[1].id)) }
    seleccion.item, seleccion.cand, seleccion.motivo = 1, nil, nil
  end
  local usado = {}   -- dos copias de lo mismo son dos filas: cada hueco del cadáver, con la suya (primero las que faltan por entregar)
  for _, o in ipairs(nuevos) do
    local ya
    for paso = 1, 2 do
      for _, it in ipairs(sesion.items) do
        if not ya and not usado[it] and it.id == o.id and (mismoCadaver or it.slot == o.slot) and (paso == 2 or not it.ganador) then ya = it end
      end
    end
    if ya then
      usado[ya] = true
      ya.slot = o.slot or ya.slot
    elseif #sesion.items < 8 then
      sesion.items[#sesion.items + 1] = { id = o.id, slot = o.slot, resp = {}, tanque = FL.EsPiezaTanque(o.id) }
    elseif not sesion.avisoLleno then
      -- la ventana lleva 8 objetos: el resto no se pierde en silencio, se dice
      sesion.avisoLleno = true
      FL.Msg(L["La ventana de reparto lleva 8 objetos como mucho. Entrega alguno y añade el resto a mano con «Añadir otro objeto»."])
    end
  end
  -- La pregunta a la banda sale sola: nadie tiene que acordarse de pulsar «Pedir».
  -- Si otro oficial ya está preguntando por ese objeto, no se pregunta otra vez (a la banda le saldría doble).
  -- Al reabrir la ventana se repite la pregunta, porque al cerrarla se les cerró la suya (sus respuestas se conservan).
  -- A dados se tira un objeto cada vez (una tirada no dice para qué objeto es): se pregunta solo por el primero
  -- que quede, y al entregarlo se pasa al siguiente.
  local tirando
  if sesion.dados then for _, it in ipairs(sesion.items) do if it.tirando and not it.ganador then tirando = it end end end
  local otroTirando
  if sesion.dados then for _, o in pairs(ajenas) do if GetTime() - o.t < 600 then otroTirando = o.de end end end
  for i, it in ipairs(sesion.items) do
    if not it.ganador and sesion.dados then
      local otro = ajenas[it.id]
      if it.ajeno then
      elseif not it.pedido and otro and GetTime() - otro.t < 600 then it.ajeno = otro.de
      elseif not it.pedido and otroTirando then it.ajeno = otroTirando   -- otro oficial ya está tirando un objeto: dos a la vez liarían las tiradas
      elseif not it.pedido and objetos ~= nil and EntregaReciente(it.id) then it.consta = true
      elseif not tirando then tirando = it; seleccion.item = i; Pedir(it, i)
      elseif tirando == it and estabaOculta and objetos == nil then Pedir(it, i, true) end
    elseif not it.ganador then
      local otro = ajenas[it.id]
      if it.ajeno then                                  -- lo lleva otro oficial: solo se pregunta si pulso «Pedir»
      elseif not it.pedido and otro and GetTime() - otro.t < 600 then it.ajeno = otro.de
      elseif not it.pedido and objetos ~= nil and EntregaReciente(it.id) then
        it.consta = true                                -- añadido a mano algo que ya consta entregado: no se molesta a la banda
      elseif not it.pedido or (estabaOculta and objetos == nil) then Pedir(it, i) end   -- añadir un objeto a mano no vuelve a preguntar por los que quedaban
    end
  end
  local banda = Banda()
  V.info:SetText((L["%s%s · %d objetos%s"]):format(banda or L["Fuera de banda"], jefe and (" · " .. jefe) or "", #sesion.items,
    SoyMaestroDespojador() and L[" · eres el maestro despojador"] or L[" · no eres el maestro despojador: entrega por comercio"]))
  if FL.modoPrueba then V.info:SetText(UI.Color("ffffaa00", L["MODO DE PRUEBA · "]) .. V.info:GetText()) end
  if sesion.dados and Ensayo(sesion.items[1] and sesion.items[1].id) then V.info:SetText(UI.Color("ffffaa00", L["ENSAYO DE PUNTOS · "]) .. V.info:GetText()) end
  V:Show()
  if LootFrame and LootFrame:IsShown() then V:ClearAllPoints(); V:SetPoint("TOPLEFT", LootFrame, "TOPRIGHT", 10, 0) end
  FL.RefrescarReparto()
end

FL.Evento("LOOT_OPENED", function()
  if not FL.op or not FL.op.abrirReparto then return end
  local ml = MaestroDespojador()
  if IsInRaid() and EnBandaConocida() and FL.EsOficial() and (ml == FL.Yo() or (ml == nil and UnitIsGroupLeader and UnitIsGroupLeader("player"))) then
    local hay = false
    for slot = 1, (GetNumLootItems() or 0) do
      local _, _, _, _, calidad = GetLootSlotInfo(slot)
      if (calidad or 0) >= (FL.op.calidadMin or 4) then hay = true end
    end
    if hay then FL.AbrirReparto() end
  end
end)

-- /ob ejemplo reparto: la ventana de reparto del oficial con los mismos objetos que /ob ejemplo y gente inventada.
-- Todo se queda en esta pantalla: «Pedir» y «Entregar» solo lo dicen, sin enviar ni apuntar nada.
function FL.EjemploReparto()
  if not FL.EsOficial() then FL.Msg(L["El reparto lo llevan los oficiales."]) return end
  if (InCombatLockdown and InCombatLockdown()) then FL.Msg(L["En combate no se puede abrir: prueba al salir."]) return end
  if sesion and not rawget(sesion, "ejemplo") and FL.BotinPendiente() > 0 then FL.Msg(L["Tienes un reparto de verdad a medias: termínalo antes de abrir el ejemplo."]) return end
  local ids = FL.ObjetosDeEjemplo and FL.ObjetosDeEjemplo() or {}
  if #ids == 0 then return end
  if not V then Construir() end
  V:Hide()
  local function J(nombre, clase, resp, pr, lista, extra)
    local x = { clave = nombre, clase = clase, resp = resp, pr = pr, lista = lista, grupo = 2, pintado = "|c" .. FL.ColorClase(clase) .. nombre .. "|r" }
    for k, v in pairs(extra or {}) do x[k] = v end
    return x
  end
  local muestras = {
    { J("Thrakka", "WARRIOR", "ms", 3.42, 1), J("Zulmara", "SHAMAN", "ms", 2.87, 2), J("Borgrim", "HUNTER", "ms", 1.95, 4), J("Nessa", "ROGUE", "os", 4.10, 3), J("Okul", "DRUID", "os", 0.66),
      J("Velisa", "PRIEST", "paso", 2.31), J("Durnak", "MAGE", "paso", 3.05), J("Hagra", "WARLOCK", "paso", 1.20) },
    { J("Velisa", "PRIEST", "ms", 2.31, 2), J("Durnak", "MAGE", "os", 3.05, 5), J("Thrakka", "WARRIOR", "paso", 3.42), J("Zulmara", "SHAMAN", "paso", 2.87), J("Borgrim", "HUNTER", "paso", 1.95),
      J("Nessa", "ROGUE", "paso", 4.10), J("Okul", "DRUID", "paso", 0.66), J("Hagra", "WARLOCK", "paso", 1.20) },
    { J("Nessa", "ROGUE", "paso", 4.10), J("Thrakka", "WARRIOR", "paso", 3.42), J("Durnak", "MAGE", "paso", 3.05), J("Zulmara", "SHAMAN", "paso", 2.87), J("Velisa", "PRIEST", "paso", 2.31),
      J("Borgrim", "HUNTER", "paso", 1.95), J("Hagra", "WARLOCK", "paso", 1.20), J("Okul", "DRUID", "paso", 0.66) },
  }
  sesion = { id = "ejemplo#" .. time(), items = {}, jefe = L["Ejemplo"], t = time(), firma = "", ejemplo = true, dados = false }
  for n, id in ipairs(ids) do
    local it = { id = id, resp = {}, pedido = true, tanque = false, muestra = muestras[n] or {} }
    for _, x in ipairs(it.muestra) do it.resp[x.clave] = { resp = x.resp } end
    sesion.items[n] = it
  end
  seleccion.item, seleccion.cand, seleccion.motivo = 1, nil, nil
  V.cambiando = false
  V.info:SetText(UI.Color("ffff8a3c", L["EJEMPLO · jugadores y puntos inventados · no se envía ni se apunta nada"]))
  V:Show()
  FL.RefrescarReparto()
end

-------------------------------------------------------------------------------
-- Ventana de petición (todos)
-------------------------------------------------------------------------------
local P
local filasPet = {}

local function MiPuestoEnBanda()
  local l = {}
  for _, c in ipairs(MiembrosBanda()) do l[#l + 1] = { clave = c, resp = "ms" } end
  FL.OrdenarCandidatos(l, false)
  for i, x in ipairs(l) do if x.clave == FL.Yo() then return i, #l, x.pr end end
end

local function Responder(k, resp)
  local p = peticiones[k]
  if not p then return end
  p.resp = resp
  local nota = p.fila and p.fila.nota:GetText() or ""
  -- banda a dados: el botón tira por ti (1-100 principal, 1-99 segunda); el oficial lee la tirada del chat
  -- (solo si quien reparte lo ha pedido a dados: con un oficial en una versión anterior, que reparte por puntos, no se tira)
  if p.dados and resp ~= "paso" and not p.tirado and RandomRoll then
    p.tirado = true
    -- quien reparte no cuenta las tiradas de los 3 primeros segundos (serían de rezagados del objeto anterior):
    -- si pulsas muy rápido, la tirada sale en cuanto pasa ese margen
    local falta = 3.5 - (GetTime() - (p.recibida or 0))
    local maximo = resp == "ms" and 100 or 99
    if falta > 0 then C_Timer.After(falta, function() RandomRoll(1, maximo) end) else RandomRoll(1, maximo) end
  end
  if p.de == FL.Yo() then
    FL.RespuestaRecibida(p.ses, p.idx, FL.Yo(), resp, nota)
  else
    FL.Mandar("LR", table.concat({ FL.Esc(p.ses), p.idx, resp, FL.Esc(nota) }, "^"), "WHISPER", p.de)
  end
  FL.RefrescarPeticiones()
end

local function FilaPeticion(n)
  local f = filasPet[n]
  if f then return f end
  f = CreateFrame("Button", nil, P); f:SetScript("OnClick", UI.ClicFila)
  f:SetSize(400, 64); f:SetPoint("TOPLEFT", 10, -28 - (n - 1) * 68)
  UI.Fondo(f, 1, 1, 1, 0.04)
  f.icono = UI.IconoObjeto(f, 40); f.icono:SetPoint("TOPLEFT", 4, -4)
  f.nombre = UI.Texto(f, "GameFontNormal", 220); f.nombre:SetPoint("TOPLEFT", 50, -4)
  f.info = UI.Texto(f, "GameFontDisableSmall", 220); f.info:SetPoint("TOPLEFT", 50, -20)
  f.llevaT = UI.Texto(f, "GameFontDisableSmall"); f.llevaT:SetPoint("TOPRIGHT", -58, -6); f.llevaT:SetText(L["Llevas:"])
  f.lleva1 = UI.IconoObjeto(f, 24); f.lleva1:SetPoint("TOPRIGHT", -30, -2)
  f.lleva2 = UI.IconoObjeto(f, 24); f.lleva2:SetPoint("TOPRIGHT", -4, -2)
  f.ms = UI.Boton(f, L["Principal"], 80, 20, function() Responder(f.k, "ms") end, L["Lo quiero para mi especialización principal."])
  f.ms:SetPoint("BOTTOMLEFT", 50, 4)
  f.os = UI.Boton(f, L["Segunda"], 74, 20, function() Responder(f.k, "os") end, L["Lo quiero para mi segunda especialización (cuesta menos y va detrás)."])
  f.os:SetPoint("LEFT", f.ms, "RIGHT", 2, 0)
  f.paso = UI.Boton(f, L["Paso"], 54, 20, function() Responder(f.k, "paso") end)
  f.paso:SetPoint("LEFT", f.os, "RIGHT", 2, 0)
  f.nota = UI.Caja(f, 110, L["Nota opcional para el oficial (por ejemplo: «es mejora de 12 niveles»)"]); f.nota:Pista(L["Nota"])
  f.nota:SetPoint("LEFT", f.paso, "RIGHT", 8, 0)
  f.hecho = UI.Texto(f, "GameFontHighlight", 300); f.hecho:SetPoint("BOTTOMLEFT", 50, 7)
  filasPet[n] = f
  return f
end

function FL.RefrescarPeticiones()
  if not P then return end
  local l = {}
  local ahora = GetTime()
  for k, p in pairs(peticiones) do
    if p.hasta > ahora - 30 and not p.cerrada then l[#l + 1] = p; p.k = k end
  end
  table.sort(l, function(a, b) if a.ses ~= b.ses then return a.ses < b.ses end return a.idx < b.idx end)
  if #l == 0 then P:Hide() return end
  local puesto, total, pr = MiPuestoEnBanda()
  P.titulo:SetText((L["Botín en reparto · tu prioridad %s%s"]):format(FL.Num(pr or 0, 2),
    puesto and (" (" .. puesto .. ".ª de " .. total .. L[" en la banda)"]) or ""))
  if l[1] and l[1].dados then P.titulo:SetText(L["Botín a dados · el botón tira por ti"]) end
  for n, p in ipairs(l) do
    if n > 6 then break end
    local f = FilaPeticion(n)
    f.k = p.k; p.fila = f
    f.icono:Poner(p.id)
    local info = FL.InfoObjeto(p.id)
    f.nombre:SetText(UI.NombreObjeto(p.id))
    f.info:SetText((info and (info.ranuraTexto or info.subtipo) or "") .. (p.tanque and UI.Color("ff6fa8ff", L[" · pieza de tanque"]) or ""))
    local casillas = info and info.ranura and FL.CASILLAS[info.ranura]
    local a = casillas and GetInventoryItemLink("player", casillas[1])
    local b = casillas and casillas[2] and GetInventoryItemLink("player", casillas[2])
    local ida, idb = a and tonumber(a:match("item:(%d+)")), b and tonumber(b:match("item:(%d+)"))
    f.lleva1:SetShown(ida ~= nil); if ida then f.lleva1:Poner(ida) end
    f.lleva2:SetShown(idb ~= nil); if idb then f.lleva2:Poner(idb) end
    f.llevaT:SetShown(ida ~= nil)
    local respondida = p.resp ~= nil
    f.ms:SetShown(not respondida); f.os:SetShown(not respondida); f.paso:SetShown(not respondida); f.nota:SetShown(not respondida)
    f.hecho:SetShown(respondida)
    if respondida then
      local r = RESP[p.resp]
      f.hecho:SetText(p.ganador and (L["Entregado a "] .. FL.Color(p.ganador) .. " · " .. (FL.MOTIVO[p.motivo or ""] and FL.MOTIVO[p.motivo].nombre or ""))
        or (L["Has pedido: "] .. UI.Color(r[2], r[1]) .. L[" · espera al oficial"]))
    elseif p.ganador then
      f.hecho:SetShown(true); f.ms:Hide(); f.os:Hide(); f.paso:Hide(); f.nota:Hide()
      f.hecho:SetText(L["Entregado a "] .. FL.Color(p.ganador))
    end
    f:Show()
  end
  for n = math.min(#l, 6) + 1, #filasPet do filasPet[n]:Hide() end
  P:SetHeight(36 + math.min(#l, 6) * 68)
  P:Show()
end

local function MomentoSesion(ses) return tonumber((ses or ""):match("#(%d+)$")) or 0 end

function FL.RecibirPeticion(ses, idx, id, de, segundos, tanque, dados, ronda)
  if de ~= FL.Yo() then ajenas[id] = { de = de, t = GetTime(), ses = ses, idx = idx } end
  if not FL.op.pedirBotin then return end
  -- Si el oficial recargó y vuelve a repartir, su sesión anterior se cierra (si no, cada objeto saldría dos veces).
  -- Y una petición de una sesión más vieja que llega con retraso no reabre nada.
  local mia = MomentoSesion(ses)
  for _, p in pairs(peticiones) do
    if p.de == de and p.ses ~= ses and not p.cerrada then
      if MomentoSesion(p.ses) > mia then return end
      if not p.ganador then p.cerrada = true end
    end
  end
  if not P then
    P = UI.Dialogo("OathboundPeticion", 420, 110, L["Botín en reparto"])
    P:SetPoint("TOP", 0, -140)
  end
  local nueva = not peticiones[ses .. "#" .. idx] or peticiones[ses .. "#" .. idx].cerrada
  peticiones[ses .. "#" .. idx] = peticiones[ses .. "#" .. idx] or { ses = ses, idx = idx, id = id, de = de, tanque = tanque }
  local p = peticiones[ses .. "#" .. idx]
  p.dados = dados == true
  -- se repiten las tiradas: lo contestado antes ya no vale y los botones vuelven a salir
  local ronda0 = p.ronda or 0
  if (ronda or 0) ~= (p.ronda or 0) then p.ronda = ronda or 0; p.resp, p.tirado, p.recibida = nil, nil, nil end
  p.recibida = p.recibida or GetTime()
  p.hasta = GetTime() + (segundos or 90)
  p.cerrada = nil
  FL.RefrescarPeticiones()
  if (nueva or (ronda or 0) ~= ronda0) and PlaySound and SOUNDKIT and SOUNDKIT.UI_EPICLOOT_TOAST then pcall(PlaySound, SOUNDKIT.UI_EPICLOOT_TOAST) end
end

-- Para diagnóstico y pruebas: la sesión de reparto en curso y las peticiones que tengo abiertas.
function FL.SesionReparto() return sesion end
function FL.CandidatosDe(it) return Candidatos(it) end
function FL.FilasCandidato() return filasCand end
function FL.PeticionesAbiertas()
  local l, ahora = {}, GetTime()
  for _, p in pairs(peticiones) do
    if p.hasta > ahora - 30 and not p.cerrada then l[#l + 1] = { id = p.id, ses = p.ses, idx = p.idx, de = p.de, resp = p.resp, ganador = p.ganador } end
  end
  return l
end

function FL.RespuestaRecibida(ses, idx, de, resp, nota)
  if not sesion or sesion.id ~= ses then return end
  local it = sesion.items[idx]
  if not it or it.ganador then return end
  local esta = false
  for _, c in ipairs(MiembrosBanda()) do if c == de then esta = true break end end
  if not esta then return end   -- un susurro de alguien que no está en el grupo no pide nada
  if resp ~= "ms" and resp ~= "os" and resp ~= "paso" then return end
  -- a dados manda la tirada: quien ya tiró no cambia de principal a segunda con el botón (sí puede retirarse)
  if sesion.dados and it.tiradas and it.tiradas[de] and resp ~= "paso" then resp = it.resp[de] and it.resp[de].resp or resp end
  it.resp[de] = { resp = resp, nota = nota }
  FL.RefrescarReparto()
end

function FL.MensajeReparto(tipo, datos, de)
  local p = FL.Partir(datos, "^")
  if tipo == "LP" then
    if not FL.EsOficial(de) then return end
    FL.RecibirPeticion(FL.Desesc(p[1]), tonumber(p[2]), tonumber(p[3]), de, tonumber(p[5]), p[4] == "1", p[7] == "d", tonumber(p[8]))
  elseif tipo == "LR" then
    FL.RespuestaRecibida(FL.Desesc(p[1]), tonumber(p[2]), de, p[3], FL.Desesc(p[4] or ""):sub(1, 60))
  elseif tipo == "LE" then
    local k = FL.Desesc(p[1]) .. "#" .. (p[2] or "")
    local pet = peticiones[k]
    if pet then pet.ganador = FL.Desesc(p[3] or ""); pet.motivo = p[4]; pet.resp = pet.resp or "paso"; pet.hasta = GetTime() + 8 end
    -- ese objeto ya no lo «lleva» nadie: si vuelve a caer, se pregunta con normalidad
    for id, a in pairs(ajenas) do if a.ses == FL.Desesc(p[1]) and tostring(a.idx) == (p[2] or "") then ajenas[id] = nil end end
    FL.RefrescarPeticiones()
  elseif tipo == "LB" or tipo == "LJ" then
    FL.RecibirBotinJefe(datos, de, tipo)
  elseif tipo == "LD" then
    FL.RecibirDado(tonumber(p[1]), tonumber(p[2]), de)
  elseif tipo == "LQ" then
    RepetirPeticiones(de)
  elseif tipo == "LC" then
    local ses = FL.Desesc(p[1])
    for _, pet in pairs(peticiones) do if pet.ses == ses then pet.cerrada = true end end
    for id, a in pairs(ajenas) do if a.ses == ses then ajenas[id] = nil end end
    FL.RefrescarPeticiones()
  end
end

C_Timer.NewTicker(5, function() if P and P:IsShown() then FL.RefrescarPeticiones() end end)

-- Al entrar al mundo estando en banda (reconexión, /reload, cambio de zona tras caerse): por si hay un reparto abierto
-- cuya pregunta me he perdido, pido que me la repitan. Un mensaje; si no hay reparto, nadie contesta.
FL.Evento("PLAYER_ENTERING_WORLD", function()
  C_Timer.After(5, function()
    if IsInRaid() and next(peticiones) == nil then FL.Mandar("LQ", "", "RAID") end
  end)
end)

-------------------------------------------------------------------------------
-- Aviso al entregar por comercio: cuando se cierra bien un comercio en el que doy un objeto del reparto a quien lo
-- tiene apuntado, la banda lo ve con el enlace («entregado a X»). Como aviso de banda si soy líder o ayudante; si no,
-- por el chat de banda. Solo objetos apuntados con Oathbound en las últimas 3 horas, una vez por apunte; un comercio
-- cancelado o de otra cosa no dice nada. Con maestro despojador no hay comercio: vale la línea de la entrega.
-------------------------------------------------------------------------------
local comercio          -- { con = clave, items = { {id, enlace}, ... } } del comercio abierto
-- Tras recargar: lo que quedó pendiente de comercio vuelve a esperar (lo que le quede de sus 3 minutos) y lo ya avisado
-- no se repite. Lo de hace más de 3 horas se tira.
FL.Evento("PLAYER_LOGIN", function()
  local g = Guardadas()
  if not g then return end
  local ahora, yo = time(), FL.Yo()
  for id, t in pairs(g.avis) do
    if type(t) ~= "number" or ahora - t > 10800 or ahora < t - 600 then g.avis[id] = nil else avisados[id] = true end
  end
  for id, x in pairs(g.pend) do
    if type(x) ~= "table" or type(x.l) ~= "string" or type(x.t) ~= "number" or ahora - x.t > 10800 or ahora < x.t - 600 then g.pend[id] = nil
    elseif x.a == yo then
      FL.entregasPendientes[id] = x.l
      ArmarPendiente(id, math.max(20, 180 - (ahora - x.t)))
    end
  end
end)
local function ConQuienComercio()
  local n, r = UnitName("NPC")
  if not n and TradeFrameRecipientNameText and TradeFrameRecipientNameText.GetText then n = TradeFrameRecipientNameText:GetText() end
  if not n or n == "" then return nil end
  return FL.Clave(r and r ~= "" and (n .. "-" .. r) or n)
end
FL.Evento("TRADE_SHOW", function() comercio = { con = ConQuienComercio(), items = {} } end)
FL.Evento("TRADE_ACCEPT_UPDATE", function()
  comercio = comercio or { items = {} }
  comercio.con = ConQuienComercio() or comercio.con
  comercio.items = {}
  if not GetTradePlayerItemLink then return end
  for i = 1, 6 do
    local enlace = GetTradePlayerItemLink(i)
    local id = enlace and tonumber(tostring(enlace):match("item:(%d+)"))
    if id then comercio.items[#comercio.items + 1] = { id, enlace } end
  end
end)
FL.Evento("TRADE_CLOSED", function() C_Timer.After(2, function() comercio = nil end) end)   -- el «completado» llega antes o justo después
FL.Evento("UI_INFO_MESSAGE", function(_, texto)
  if texto ~= ERR_TRADE_COMPLETE or not comercio then return end
  local c = comercio
  comercio = nil
  if not c.con or #c.items == 0 or FL.modoPrueba or not FL.G() then return end
  local calc = FL.Calcular()
  local corte = FL.Corte()
  for _, x in ipairs(c.items) do
    local mejor
    for _, e in ipairs(calc.lista) do
      if e.k == "gp" and e.i == x[1] and e.p and e.p[1] == c.con and not calc.anuladas[e.id] and not avisados[e.id]
        and time() - (e.t or 0) < 10800 and (e.t or 0) >= corte and (not mejor or e.t > mejor.t) then mejor = e end
    end
    if mejor then
      FL.EntregaAvisada(mejor.id)
      local linea = SoltarPendiente(mejor.id)      -- la línea de la entrega, que esperaba a este comercio
      if linea then
        FL.AnunciarEntrega(linea)
      elseif time() - (mejor.t or 0) < 170 and mejor.a == FL.Yo() then
        -- ya salió (o no se anuncia): nada
      else
        -- apuntado por otro oficial o antes de recargar: aviso corto
        linea = (L["[Oathbound] %s entregado a %s"]):format(x[2], FL.Corto(c.con))
        if FL.op.anunciar and (IsInRaid() or (IsInGroup and IsInGroup())) then FL.AnunciarEntrega(linea)
        else FL.Msg((L["%s entregado a %s."]):format(x[2], FL.Corto(c.con))) end
      end
    end
  end
end)
