-- Oathbound: ficha automática de cada personaje.
-- Clase, raza, nivel, talentos (puntos por árbol y talentos elegidos), papel, profesiones, equipo y lista de deseos.
-- Cada uno manda la suya a la hermandad al entrar, al cambiar de equipo o talentos y al tocar su lista de deseos.

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L

local RANURAS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
FL.RANURAS = RANURAS
FL.NOMBRE_RANURA = {
  [1] = L["Cabeza"], [2] = L["Cuello"], [3] = L["Hombros"], [15] = L["Espalda"], [5] = L["Pecho"], [9] = L["Muñecas"], [10] = L["Manos"],
  [6] = L["Cintura"], [7] = L["Piernas"], [8] = L["Pies"], [11] = L["Anillo"], [12] = L["Anillo"], [13] = L["Abalorio"],
  [14] = L["Abalorio"], [16] = L["Mano derecha"], [17] = L["Mano izquierda"], [18] = L["A distancia"],
}
-- Ranura del juego -> casillas del personaje, para comparar un objeto con lo que lleva puesto.
FL.CASILLAS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CLOAK = { 15 }, INVTYPE_CHEST = { 5 },
  INVTYPE_ROBE = { 5 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
  INVTYPE_FEET = { 8 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_2HWEAPON = { 16 },
  INVTYPE_WEAPON = { 16, 17 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
  INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

FL.NOMBRE_PAPEL = { tank = L["Tanque"], heal = L["Sanador"], dps = L["Daño"] }
local ARBOL_PAPEL = {
  Protection = "tank", ["Protección"] = "tank",
  Holy = "heal", ["Sagrado"] = "heal", Discipline = "heal", ["Disciplina"] = "heal", Restoration = "heal", ["Restauración"] = "heal",
}

-------------------------------------------------------------------------------
-- Talentos: Forever usa árboles de rasgos (C_Traits) con tres grupos por clase.
-------------------------------------------------------------------------------
local function ConfigActiva()
  local id
  if C_ClassTalents and C_ClassTalents.GetActiveConfigID then id = C_ClassTalents.GetActiveConfigID() end
  if not id and C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup and C_SpecializationInfo.GetActiveSpecGroup then
    id = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup())
  end
  return id
end

local function LeerTalentos()
  local arboles, elegidos = {}, {}
  local ok = pcall(function()
    local cfg = ConfigActiva()
    if not cfg or not C_Traits then return end
    local info = C_Traits.GetConfigInfo(cfg)
    local arbol = info and info.treeIDs and info.treeIDs[1]
    if not arbol then return end
    local grupos, ids = C_Traits.GetGroupDisplayInfoByTreeID(arbol) or {}, {}
    for _, d in ipairs(grupos) do ids[#ids + 1] = d.groupID end
    local gastos = {}
    for _, gi in ipairs(C_Traits.GetGroupCurrencyInfo(cfg, ids) or {}) do
      local ci = gi.currencyInfos and gi.currencyInfos[1]
      gastos[gi.traitNodeGroupID] = ci and ci.spent or 0
    end
    for _, d in ipairs(grupos) do
      arboles[#arboles + 1] = { nombre = d.displayName or "?", puntos = gastos[d.groupID] or 0, icono = d.icon }
    end
    for _, nodo in ipairs(C_Traits.GetTreeNodes(arbol) or {}) do
      local ni = C_Traits.GetNodeInfo(cfg, nodo)
      if ni and (ni.activeRank or 0) > 0 and ni.activeEntry then
        local ei = C_Traits.GetEntryInfo(cfg, ni.activeEntry.entryID)
        local di = ei and ei.definitionID and C_Traits.GetDefinitionInfo(ei.definitionID)
        if di and di.spellID then elegidos[#elegidos + 1] = { di.spellID, ni.activeRank, ni.maxRanks or ni.activeRank } end
      end
    end
  end)
  if not ok or #arboles == 0 then
    -- Plan B: la API clásica, por si este cliente la tiene.
    pcall(function()
      for tab = 1, (GetNumTalentTabs() or 0) do
        local a, b, c, d, e = GetTalentTabInfo(tab)
        local nombre = type(b) == "string" and b or a
        local puntos = tonumber(e) or tonumber(c) or 0
        arboles[#arboles + 1] = { nombre = tostring(nombre or tab), puntos = puntos }
      end
    end)
  end
  return arboles, elegidos
end

local function Papel(arboles)
  local asignado = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
  if asignado == "TANK" then return "tank" elseif asignado == "HEALER" then return "heal" elseif asignado == "DAMAGER" then return "dps" end
  local mejor
  for _, a in ipairs(arboles) do if not mejor or a.puntos > mejor.puntos then mejor = a end end
  return mejor and ARBOL_PAPEL[mejor.nombre] or "dps"
end

local function Profesiones()
  local ok, r = pcall(function()
    local l = {}
    if GetProfessions and GetProfessionInfo then
      local a, b = GetProfessions()
      for _, idx in ipairs({ a, b }) do
        if idx then
          local nombre, _, rango = GetProfessionInfo(idx)
          if nombre then l[#l + 1] = nombre .. " " .. tostring(rango or 0) end
        end
      end
      if #l > 0 then return table.concat(l, ", ") end
    end
    local enProf = false
    for i = 1, (GetNumSkillLines() or 0) do
      local nombre, cabecera, _, rango, _, _, maximo = GetSkillLineInfo(i)
      if cabecera then
        enProf = (nombre == "Professions" or nombre == "Profesiones" or nombre == "Secondary Skills" or nombre == "Habilidades secundarias")
      elseif enProf and nombre then
        l[#l + 1] = nombre .. " " .. tostring(rango or 0)
      end
    end
    return table.concat(l, ", ")
  end)
  return ok and r or nil
end

local function NivelObjeto(enlace)
  if C_Item and C_Item.GetDetailedItemLevelInfo then
    local ok, n = pcall(C_Item.GetDetailedItemLevelInfo, enlace)
    if ok and n then return n end
  end
  local i = FL.InfoObjeto(enlace)
  return i and i.ilvl
end

function FL.MiFicha()
  local _, clase = UnitClass("player")
  local raza, razaArchivo = UnitRace("player")
  local arboles, elegidos = LeerTalentos()
  local f = { clave = FL.Yo(), t = time(), clase = clase, raza = raza, razaArchivo = razaArchivo, nivel = UnitLevel("player"),
    arboles = arboles, elegidos = elegidos, papel = Papel(arboles), prof = Profesiones(), equipo = {}, version = FL.VersionRed(),
    deseos = {} }
  for id, v in pairs(FL.MisDeseos()) do f.deseos[id] = { r = v.r, n = v.n } end
  local suma, n = 0, 0
  for _, s in ipairs(RANURAS) do
    local enlace = GetInventoryItemLink("player", s)
    local id = enlace and tonumber(enlace:match("item:(%d+)"))
    if id then
      local il = NivelObjeto(enlace)
      f.equipo[s] = { id = id, l = il }
      if il then suma = suma + il; n = n + 1 end
    end
  end
  f.ilvl = n > 0 and suma / n or nil
  -- La hora de la ficha es la de su último cambio, no la de ahora: si no ha cambiado nada, los demás ya la tienen
  -- y no hay que volver a pasársela a nadie.
  local g = FL.G()
  local mia = g and g.fichas[f.clave]
  if mia and mia.t and mia.t <= f.t and not rawget(mia, "via") then
    local t = f.t
    f.t = mia.t
    local ok, igual = pcall(function() return FL.SerializarFicha(f) == FL.SerializarFicha(mia) end)
    if not (ok and igual) then f.t = t end
  end
  return f
end

function FL.TextoTalentos(f)
  if not f or not f.arboles or #f.arboles == 0 then return "?" end
  local l = {}
  for _, a in ipairs(f.arboles) do l[#l + 1] = a.puntos end
  return table.concat(l, "/")
end

function FL.ArbolPrincipal(f)
  local mejor
  for _, a in ipairs(f and f.arboles or {}) do if a.puntos > 0 and (not mejor or a.puntos > mejor.puntos) then mejor = a end end
  return mejor
end

-------------------------------------------------------------------------------
-- Formato: campos separados por ^
-- 1 clave · 2 t · 3 clase · 4 raza · 5 nivel · 6 árboles (nombre:puntos~) · 7 ilvl · 8 profesiones · 9 versión
-- 16 iconos de los árboles (uno por árbol, en su orden, ~)
-- 10 equipo (ranura:id:ilvl~) · 11 papel · 12 talentos elegidos (hechizo:rango:máx~) · 13 deseos (id:ms|os:orden~) · 14 raza (archivo) · 15 banda de la lista
-------------------------------------------------------------------------------
function FL.SerializarFicha(f)
  local eq, ar, el, de, ic = {}, {}, {}, {}, {}
  for _, a in ipairs(f.arboles or {}) do ic[#ic + 1] = tostring(a.icono or ""):gsub("[%^~]", "") end
  for _, s in ipairs(RANURAS) do
    local o = f.equipo[s]
    if o then eq[#eq + 1] = s .. ":" .. o.id .. ":" .. (o.l and math.floor(o.l + 0.5) or "") end
  end
  for _, a in ipairs(f.arboles or {}) do ar[#ar + 1] = FL.Esc(a.nombre) .. ":" .. (a.puntos or 0) end
  for _, x in ipairs(f.elegidos or {}) do el[#el + 1] = x[1] .. ":" .. x[2] .. ":" .. x[3] end
  for id, v in pairs(f.deseos or {}) do de[#de + 1] = id .. ":" .. v.r .. ":" .. (v.n or 99) end
  table.sort(de)
  return table.concat({ FL.Esc(f.clave), f.t, FL.Esc(f.clase), FL.Esc(f.raza), f.nivel or "", table.concat(ar, "~"),
    f.ilvl and string.format("%.1f", f.ilvl) or "", FL.Esc(f.prof or ""), FL.Esc(f.version or ""), table.concat(eq, "~"),
    FL.Esc(f.papel or ""), table.concat(el, "~"), table.concat(de, "~"), FL.Esc(f.razaArchivo or ""), FL.Esc(f.listaBanda or ""),
    table.concat(ic, "~") }, "^") .. (f.mas and ("^" .. f.mas) or "")   -- campos de una versión posterior: tal cual llegaron
end

function FL.DeserializarFicha(s)
  local p = FL.Partir(s, "^")
  if #p < 10 then return nil end
  local f = { clave = FL.Desesc(p[1]), t = tonumber(p[2]), clase = FL.Desesc(p[3]), raza = FL.Desesc(p[4]), nivel = tonumber(p[5]),
    ilvl = tonumber(p[7]), prof = FL.Desesc(p[8]), version = FL.Desesc(p[9]), equipo = {}, arboles = {}, elegidos = {}, deseos = {},
    papel = p[11] and FL.Desesc(p[11]) or nil, razaArchivo = p[14] and FL.Desesc(p[14]) or nil,
    listaBanda = p[15] and p[15] ~= "" and FL.Desesc(p[15]) or nil }
  for _, a in ipairs(FL.Partir(p[6], "~")) do
    local n, pts = a:match("^(.*):(%d+)$")
    if n then f.arboles[#f.arboles + 1] = { nombre = FL.Desesc(n), puntos = tonumber(pts) } end
  end
  -- el icono de cada árbol: solo un número de textura o una ruta de Interface\Icons (nada más se pinta)
  local nIc = 0
  for ic in ((p[16] or "") .. "~"):gmatch("([^~]*)~") do
    nIc = nIc + 1
    local a = f.arboles[nIc]
    if a and ic ~= "" then
      if ic:match("^%d+$") then a.icono = tonumber(ic)
      elseif ic:match("^[Ii]nterface[\\/][Ii]cons[\\/][%w_%-]+$") then a.icono = ic end
    end
  end
  for _, o in ipairs(FL.Partir(p[10], "~")) do
    local s, id, l = o:match("^(%d+):(%d+):(%d*)$")
    if s then f.equipo[tonumber(s)] = { id = tonumber(id), l = tonumber(l) } end
  end
  for _, o in ipairs(FL.Partir(p[12] or "", "~")) do
    local sp, r, m = o:match("^(%d+):(%d+):(%d+)$")
    if sp then f.elegidos[#f.elegidos + 1] = { tonumber(sp), tonumber(r), tonumber(m) } end
  end
  for _, o in ipairs(FL.Partir(p[13] or "", "~")) do
    local id, v, n = o:match("^(%d+):(%a+):?(%d*)$")
    if id and (v == "ms" or v == "os") then f.deseos[tonumber(id)] = { r = v, n = tonumber(n) or 99 } end
  end
  if not f.clave or f.clave == "" or not f.t then return nil end
  -- campos de más (de una versión posterior): no se leen, pero se guardan para pasar la ficha entera a quien sí los entienda
  if #p > 16 then
    local resto = {}
    for i = 17, #p do resto[#resto + 1] = p[i] end
    local mas = table.concat(resto, "^")
    if #mas <= 400 then f.mas = mas end
  end
  return f
end

-- Los árboles de una ficha, listos para enseñar. Una ficha de una versión anterior llega sin iconos y con los nombres
-- en el idioma de quien la mandó: se completan, por posición, con otra ficha de la misma clase que sí los traiga
-- (la mía la primera: así los nombres salen además en mi idioma).
function FL.ArbolesDe(f)
  local l = {}
  if not f or not f.arboles then return l end
  local g = FL.G()
  local mia = g and g.fichas[FL.Yo()]
  local modelo
  local function Vale(o) return o and o ~= f and o.clase == f.clase and o.arboles and #o.arboles == #f.arboles and o.arboles[1] and o.arboles[1].icono end
  if Vale(mia) then modelo = mia end
  local falta
  for _, a in ipairs(f.arboles) do if not a.icono then falta = true end end
  if not modelo and falta and g then
    for _, o in pairs(g.fichas) do if Vale(o) then modelo = o break end end
  end
  for i, a in ipairs(f.arboles) do
    local m = modelo and modelo.arboles[i]
    l[i] = { nombre = (modelo == mia and m and m.nombre) or a.nombre, puntos = a.puntos, icono = a.icono or (m and m.icono) }
  end
  return l
end

-- La ficha que manda su dueño entra siempre; la que pasa otro, solo si es más reciente que la guardada.
local directas = {}   -- clave -> true si en esta sesión me la ha mandado su dueño
FL.fichasDirectas = directas
function FL.GuardarFicha(f, remitente)
  local g = FL.G()
  if not g or not f then return false end
  if remitente and f.clave ~= remitente then FL.Diag("fichaAjena", remitente .. " -> " .. f.clave); return false end
  -- Una ficha con hora del futuro (reloj mal puesto en versiones viejas) taparía para siempre a las buenas.
  local ahora = time()
  if f.t > ahora + 300 then f.t = ahora end
  local vieja = g.fichas[f.clave]
  if f.clave == FL.Yo() and not remitente then
    -- la mía la escribo yo: entra siempre
  elseif remitente then
    -- De su dueño: manda siempre. Si la que yo tenía me la pasó otro y decía ser más nueva que la del propio dueño,
    -- esa no la escribió él: se apunta quién la pasó.
    if vieja and rawget(vieja, "via") and vieja.t and vieja.t > f.t and vieja.t <= ahora + 300 and FL.ListaFalsa then
      FL.ListaFalsa(f.clave, vieja.via, vieja.t)
    end
    directas[f.clave] = true
  else
    if vieja and vieja.t and vieja.t >= f.t and vieja.t <= ahora + 300 then return false end
    -- Si en esta sesión ya me la ha mandado su dueño y sigue conectado, lo que cambie me llegará de su mano: no se
    -- sustituye por la que pase otro. (Quien acaba de entrar aún no ha oído al dueño y sí acepta la que le pasen.)
    if vieja and directas[f.clave] and FL.Conectado and FL.Conectado(f.clave) then return false end
  end
  g.fichas[f.clave] = f
  if FL.Refrescar then FL.Refrescar() end
  return true
end

local pendiente
local ultimaEnviada, ultimoEnvio = nil, 0
-- Solo se manda si algo cambió (sin contar la hora) o si hace más de 30 min del último envío.
function FL.ActualizarFicha(enviar)
  if not FL.G() then return end
  local f = FL.MiFicha()
  FL.GuardarFicha(f)
  if enviar and FL.EnviarFicha and not FL.modoPrueba then
    local firma = FL.SerializarFicha(f):gsub("^([^%^]*)%^[^%^]*", "%1^")
    if firma ~= ultimaEnviada or time() - ultimoEnvio > 1800 then
      ultimaEnviada, ultimoEnvio = firma, time()
      FL.EnviarFicha(f)
    end
  end
end

function FL.ProgramarFicha(seg)
  if pendiente then return end
  pendiente = true
  C_Timer.After(seg, function()
    pendiente = false
    FL.ActualizarFicha(true)
  end)
end

FL.Evento("PLAYER_ENTERING_WORLD", function() FL.ProgramarFicha(15) end)
FL.Evento("PLAYER_EQUIPMENT_CHANGED", function() FL.ProgramarFicha(20) end)
FL.Evento("PLAYER_LEVEL_UP", function() FL.ProgramarFicha(5) end)
-- Al entrar en la hermandad con el juego ya abierto: sin esto la ficha no salía hasta volver a entrar.
FL.Evento("PLAYER_GUILD_UPDATE", function() FL.ProgramarFicha(20) end)
FL.Evento("TRAIT_CONFIG_UPDATED", function() FL.ProgramarFicha(10) end)
FL.Evento("ACTIVE_TALENT_GROUP_CHANGED", function() FL.ProgramarFicha(10) end)
