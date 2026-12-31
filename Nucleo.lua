-- Oathbound: núcleo (datos guardados, nombres, hermandad, roles, utilidades, eventos y /ob).

local _, FL = ...
local L = FL.L
_G.Oathbound = FL
-- La hora sale del servidor, igual para todos: con la del PC, un reloj mal puesto desordenaba el libro (y uno adelantado
-- una semana hacía decaer los puntos de toda la hermandad). Con argumento es la time() de siempre.
function FL.Tiempo(t)
  if t then return time(t) end
  local s = GetServerTime and GetServerTime()
  return s and s > 1e9 and s or time()
end
local time = FL.Tiempo
FL.VERSION = "1.0.0"
-- Revisión interna: el número que se ve se queda en 1.0.0 (decisión de la casa), así que cada entrega nueva sube
-- este. Viaja entre addons como «1.0.0.N» para poder avisar de que hay una copia más reciente; no se enseña.
FL.REVISION = 36
FL.VERSION_RED = FL.VERSION .. "." .. FL.REVISION
function FL.VersionRed() return FL.VERSION .. "." .. FL.REVISION end
-- Lo que se enseña de una versión recibida: sin la revisión («1.0.0.3» -> «1.0.0»).
function FL.VersionVisible(v)
  v = tostring(v or "")
  return v:match("^(%d+%.%d+%.%d+)%.%d+$") or v
end
-- La versión con su revisión a la vista: "1.0.0.34" -> "1.0.0 · r34". Así se distingue quién lleva la última copia.
function FL.VersionCompleta(v)
  v = tostring(v or FL.VersionRed())
  local base, rev = v:match("^(%d+%.%d+%.%d+)%.(%d+)$")
  return base and (base .. " · r" .. rev) or v
end
FL.PREFIJO = "Oathbound"   -- prefijo de los mensajes de addon. Hasta la revisión 26 era otro: aquellas versiones no se entienden con esta
FL.ADDON = "Oathbound"   -- nombre de la carpeta

-- Administradores fijos (clave corta del personaje). Vacío en la versión publicada: el maestro de hermandad (rango 0)
-- es administrador y nombra a los demás desde la pestaña Administración.
FL.ADMIN_INICIAL = {}

local eventos = CreateFrame("Frame")
local manejadores = {}

function FL.Evento(ev, fn)
  manejadores[ev] = manejadores[ev] or {}
  table.insert(manejadores[ev], fn)
  -- Un evento que este cliente no conoce no debe romper la carga del addon.
  local ok = pcall(eventos.RegisterEvent, eventos, ev)
  if not ok then manejadores[ev] = nil end
end

-- Como FL.Evento, pero solo para el propio jugador: el juego ni siquiera nos llama por lo que hacen los demás
-- (en banda son decenas de avisos por segundo).
function FL.EventoPropio(ev, fn)
  local ok, puesto = pcall(eventos.RegisterUnitEvent, eventos, ev, "player")
  if not (ok and puesto) then FL.Evento(ev, fn) return end
  manejadores[ev] = manejadores[ev] or {}
  table.insert(manejadores[ev], fn)
end

eventos:SetScript("OnEvent", function(_, ev, ...)
  for _, fn in ipairs(manejadores[ev] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then FL.Diag("error:" .. ev, tostring(err)) end
  end
end)

-------------------------------------------------------------------------------
-- Utilidades
-------------------------------------------------------------------------------
function FL.Msg(texto)
  DEFAULT_CHAT_FRAME:AddMessage(L["|cff66d19eOathbound|r: "] .. tostring(texto))
end

function FL.Diag(clave, valor)
  if not FL.db then return end
  local d = FL.db.diag
  d.cuentas[clave] = (d.cuentas[clave] or 0) + 1
  if valor then d.ultimo[clave] = valor end
end

function FL.Num(n, dec)
  if not n then return "-" end
  local s = string.format("%." .. (dec or 0) .. "f", n)
  s = s:gsub("%.", ",")
  return s
end

function FL.LeerNum(s)
  s = tostring(s or ""):gsub("%s", ""):gsub(",", ".")
  return tonumber(s)
end

local DIAS = { L["domingo"], L["lunes"], L["martes"], L["miércoles"], L["jueves"], L["viernes"], L["sábado"] }
function FL.Fecha(t, corto)
  if not t then return "?" end
  return date(corto and "%d/%m" or L["%d/%m %H:%M"], t)
end
function FL.DiaSemana(t) return DIAS[tonumber(date("%w", t)) + 1] end
local MESES = { L["enero"], L["febrero"], L["marzo"], L["abril"], L["mayo"], L["junio"], L["julio"], L["agosto"], L["septiembre"], L["octubre"], L["noviembre"], L["diciembre"] }
function FL.NombreMes(m) return MESES[m] or tostring(m) end

function FL.Hace(t)
  local s = time() - (t or 0)
  if s < 90 then return L["hace un momento"] end
  if s < 3600 then return (L["hace %d min"]):format(s / 60) end
  if s < 86400 then return (L["hace %d h"]):format(s / 3600) end
  return (L["hace %d días"]):format(s / 86400)
end

-- Escapado para mensajes y libro: los separadores nunca viajan tal cual.
-- ¿a < b? Versiones "x.y.z".
function FL.VersionMenor(a, b)
  local pa, pb = {}, {}
  for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
  for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then return x < y end
  end
  return false
end

function FL.Esc(s)
  s = tostring(s or "")
  return (s:gsub("[%%%^~`;,|:%c]", function(c) return string.format("%%%02X", c:byte()) end))
end

function FL.Desesc(s)
  return (tostring(s or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function FL.Partir(s, sep)
  local r = {}
  if s == nil or s == "" then return r end
  local desde = 1
  while true do
    local i = string.find(s, sep, desde, true)
    if not i then r[#r + 1] = string.sub(s, desde); break end
    r[#r + 1] = string.sub(s, desde, i - 1)
    desde = i + #sep
  end
  return r
end

function FL.Huella(s, h)
  h = h or 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
  return h
end

function FL.Secreto(v)
  return issecretvalue and issecretvalue(v) or false
end

-------------------------------------------------------------------------------
-- Nombres. En Forever los nombres llevan espacios ("Nombre Apellido") y el reino puede venir vacío
-- (comprobado el 21-dic: GetNormalizedRealmName no da nada y UnitFullName parte el nombre por el espacio).
-- La clave es el nombre tal cual, y solo se le añade "-Reino" cuando el juego da un reino de verdad.
-------------------------------------------------------------------------------
local reinoCache
local vacioHasta = 0   -- en Forever no hay reino: se vuelve a preguntar cada medio minuto, no en cada nombre
function FL.Reino()
  if reinoCache then return reinoCache end
  if GetTime() < vacioHasta then return "" end
  local r = GetNormalizedRealmName and GetNormalizedRealmName()
  if (not r or r == "") and GetRealmName then r = (GetRealmName() or ""):gsub("[%s%-]", "") end
  r = r or ""
  if r ~= "" then reinoCache = r elseif FL.rosterListo then vacioHasta = GetTime() + 30 end
  return r
end

-- COMPROBADO con datos reales (22-dic): en Forever el apellido viaja en el hueco del reino. UnitName("player") da
-- ("Nombre", "Apellido"), el remitente de CHAT_MSG_ADDON llega como "Nombre Apellido" y la hermandad/banda
-- pueden dar "Nombre-Apellido". La clave canónica es "Nombre Apellido" (con espacio). Con un reino de verdad
-- (GetNormalizedRealmName no vacío) se sigue usando "Nombre-Reino".
FL.porNombreCorto = {}    -- "Nombre" -> "Nombre Apellido" (false si hay dos con el mismo nombre)

function FL.Clave(nombre, sufijo)
  if not nombre or nombre == "" or FL.Secreto(nombre) then return nil end
  if sufijo and FL.Secreto(sufijo) then sufijo = nil end
  nombre = nombre:gsub("^%s+", ""):gsub("[%s%-]+$", "")
  if nombre == "" then return nil end
  local r = FL.Reino()
  if r == "" then
    -- sin reino: el segundo valor es el apellido, y los guiones son apellidos escritos a la antigua
    nombre = nombre:gsub("%-", " "):gsub("%s+", " ")
    if sufijo and sufijo ~= "" then nombre = nombre .. " " .. sufijo:gsub("^%s+", ""):gsub("%s+$", "") end
    if not nombre:find(" ", 1, true) then
      local largo = FL.porNombreCorto[nombre]
      if largo then return largo end
    end
    return nombre
  end
  if sufijo and sufijo ~= "" then return nombre .. "-" .. sufijo end
  if string.find(nombre, "-", 1, true) then return nombre end
  return nombre .. "-" .. r
end

-- Clave de una unidad del juego (player, raid3, party1, target...)
function FL.ClaveUnidad(unidad)
  local n, s = UnitName(unidad)
  if not n or FL.Secreto(n) then return nil end
  return FL.Clave(n, s)
end

local yoCache
function FL.Yo()
  if yoCache then return yoCache end
  local c = FL.ClaveUnidad("player")
  if c and c:find(" ", 1, true) or (c and FL.Reino() ~= "") then yoCache = c end
  return c or "?"
end

-- Índice nombre corto -> clave entera, con la hermandad y la banda (para GetMasterLootCandidate y similares).
function FL.IndexarCortos(claves)
  for clave in pairs(claves) do
    local corto = clave:match("^(%S+) ") or clave:match("^([^%-]+)%-")
    if corto then
      local ya = FL.porNombreCorto[corto]
      if ya == nil or ya == clave then FL.porNombreCorto[corto] = clave
      elseif ya ~= false then FL.porNombreCorto[corto] = false end
    end
  end
end

function FL.Corto(clave)
  if not clave then return "?" end
  return clave:match("^(.*)%-[^%-]+$") or clave
end

-------------------------------------------------------------------------------
-- Hermandad
-------------------------------------------------------------------------------
FL.roster = {}
FL.rosterListo = false
local rosterPendiente = false   -- la lista cambió en combate y aún no se ha vuelto a leer

-- El juego avisa de la lista cada pocos segundos (alguien entra o sale, otro addon la pide...). Se reaprovechan las
-- mismas tablas y solo se repite la cuenta del libro si ha cambiado quién está o su rango, que es lo que le afecta.
local pasada = 0
local function LeerRoster()
  rosterPendiente = false
  if not IsInGuild() then
    if next(FL.roster) then wipe(FL.roster); if FL.Sucio then FL.Sucio() end end
    FL.rosterListo = false
    return
  end
  local n = GetNumGuildMembers()
  if not n or n == 0 then return end
  pasada = pasada + 1
  local gente, datos, vista = not FL.rosterListo, false, false   -- qué ha cambiado: quién o rango · clase o nivel · conexión
  for i = 1, n do
    local nombre, rangoNombre, rango, nivel, _, _, _, _, conectado, _, clase = GetGuildRosterInfo(i)
    local c = FL.Clave(nombre)
    if c then
      local m = FL.roster[c]
      if not m then m = {}; FL.roster[c] = m; gente = true end
      if m.rango ~= rango then m.rango = rango; gente = true end
      if m.clase ~= clase or m.nivel ~= nivel then m.clase, m.nivel = clase, nivel; datos = true end
      if m.conectado ~= conectado or m.rangoNombre ~= rangoNombre then m.conectado, m.rangoNombre = conectado, rangoNombre; vista = true end
      m.pasada = pasada
    end
    if i == 1 and nombre and not FL.Secreto(nombre) then FL.Diag("nombreRoster", nombre) end
  end
  for c, m in pairs(FL.roster) do if m.pasada ~= pasada then FL.roster[c] = nil; gente = true end end
  if gente then FL.IndexarCortos(FL.roster) end
  -- fichas guardadas con la clave corta de versiones anteriores ("Nombre"): sobran si ya hay clave entera
  local g = FL.G and FL.G()
  if gente and g and g.fichas then
    for k in pairs(g.fichas) do
      if not k:find("[ %-]") and FL.porNombreCorto[k] then g.fichas[k] = nil end
    end
  end
  FL.rosterListo = true
  -- foto de la hermandad (clase, nivel, rango) en los datos guardados: sirve para revisar el roster fuera del juego
  if g then
    if gente or datos or not g.foto then
      local foto = { gente = {} }
      for k, m in pairs(FL.roster) do foto.gente[k] = { clase = m.clase, nivel = m.nivel, rango = m.rango } end
      g.foto = foto
    end
    g.foto.t = time()
  end
  if gente and FL.Sucio then FL.Sucio() end   -- los roles por rango dependen de la hermandad
  if FL.AlActualizarRoster then FL.AlActualizarRoster() end
  if (gente or datos or vista) and FL.Refrescar then FL.Refrescar() end
end

-- En combate no se lee: se apunta y se lee al salir, o antes si alguien pregunta por un rango o por si está conectado.
local function AlDia() if rosterPendiente then LeerRoster() end end
local function AlCambiarRoster()
  if FL.rosterListo and InCombatLockdown() then rosterPendiente = true return end
  LeerRoster()
end

-- ¿Sigue en la hermandad? Mientras la lista de la hermandad no se ha leído, nadie se da por ido.
-- Quien se va deja de salir en las listas; sus apuntes siguen en el libro por si vuelve.
function FL.EnHermandad(clave)
  if not FL.rosterListo or not clave then return true end
  if FL.roster[clave] or clave == FL.Yo() then return true end
  return false
end

function FL.PedirRoster()
  if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
end

function FL.Rango(clave)
  AlDia()
  local m = FL.roster[clave or FL.Yo()]
  return m and m.rango
end

function FL.Conectado(clave)
  AlDia()
  local m = FL.roster[clave]
  return m and m.conectado
end

function FL.ClaseDe(clave)
  local m = FL.roster[clave]
  if m and m.clase then return m.clase end
  local g = FL.G()
  local f = g and g.fichas[clave]
  return f and f.clase
end

function FL.ColorClase(clase)
  if clase == "SHAMAN" then return "ff409eff" end   -- el azul del juego se pierde sobre el fondo oscuro
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[clase or ""]
  if c then return string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) end
  return "ffffffff"
end

function FL.Color(clave)
  return "|c" .. FL.ColorClase(FL.ClaseDe(clave)) .. FL.Corto(clave) .. "|r"
end

-------------------------------------------------------------------------------
-- Roles: admin > oficial > miembro.
--  admin: personajes de arranque, el maestro de la hermandad y quien nombre un admin.
--  oficial: quien nombre un admin, o los rangos 0..rangoOficial de la hermandad.
-- Los nombramientos son apuntes del libro (tipo "rol"), así quedan a la vista.
-------------------------------------------------------------------------------
function FL.Rol(clave)
  clave = clave or FL.Yo()
  if FL.ADMIN_INICIAL[FL.Corto(clave)] then return "admin" end
  -- quien ya no está en la hermandad no tiene cargo, aunque el libro diga que se le nombró: si no, un oficial expulsado
  -- podría seguir mandando puntos por susurro
  if FL.rosterListo and clave ~= FL.Yo() and FL.Rango(clave) == nil then return "miembro" end
  local c = FL.G() and FL.Cargos()
  local asignado = c and c.roles[clave]
  if asignado == "admin" then return "admin" end
  local r = FL.Rango(clave)
  if r == 0 then return "admin" end
  if asignado == "oficial" then return "oficial" end
  if asignado == "miembro" then return "miembro" end
  if r and r <= (FL.Reglas().rangoOficial or 1) then return "oficial" end
  return "miembro"
end

function FL.EsAdmin(clave) return FL.Rol(clave) == "admin" end
function FL.EsOficial(clave) local r = FL.Rol(clave) return r == "admin" or r == "oficial" end

FL.NOMBRE_ROL = { admin = L["Administrador"], oficial = L["Oficial"], miembro = L["Miembro"] }

function FL.Tanque(clave)
  local c = FL.G() and FL.Cargos()
  return c and c.tanques[clave]
end

-------------------------------------------------------------------------------
-- Datos guardados: un libro por hermandad, y un libro aparte para el modo de prueba
-------------------------------------------------------------------------------
function FL.ClaveGremio()
  local nombre = GetGuildInfo("player")
  if not nombre or FL.Secreto(nombre) then return nil end
  local r = FL.Reino()
  if r == "" then return nombre end
  return nombre .. "-" .. r
end

function FL.G()
  local db = FL.db
  if not db then return nil end
  local k = FL.ClaveGremio()
  if not k then return nil end
  local g = db.gremios[k]
  if not g then
    g = { libro = {}, fichas = {}, sec = 0, rendimiento = {} }
    db.gremios[k] = g
  end
  g.rendimiento = g.rendimiento or {}
  if FL.modoPrueba then
    g.prueba = g.prueba or { libro = {}, fichas = g.fichas, sec = 0, rendimiento = g.rendimiento }
    g.prueba.fichas = g.fichas
    g.prueba.rendimiento = g.rendimiento
    return g.prueba
  end
  return g
end

-- El libro de práctica arranca como copia del real: así las pruebas parten de los puntos de verdad y nada de lo que se haga afecta.
function FL.PonerModoPrueba(si)
  if si then
    local g = FL.modoPrueba and nil or FL.G()
    if g then
      local copia = {}
      for k, e in pairs(g.libro) do copia[k] = e end
      g.prueba = { libro = copia, fichas = g.fichas, sec = g.sec or 0, rendimiento = g.rendimiento, desde = time() }
    end
  end
  FL.modoPrueba = si and true or nil
  if FL.Sucio then FL.Sucio() end
  FL.Msg(si and L["|cffffaa00Modo de prueba ACTIVADO|r: lo que apuntes va a un libro de práctica, no se manda a nadie y no cuenta."]
    or L["Modo de prueba desactivado: vuelves al libro real de la hermandad."])
end

-- Vuelve a copiar el libro real en el de práctica (o lo quita si no se está en modo de prueba).
function FL.BorrarPrueba()
  local db = FL.db
  local k = FL.ClaveGremio()
  if db and k and db.gremios[k] then db.gremios[k].prueba = nil end
  if FL.modoPrueba then FL.modoPrueba = nil; FL.PonerModoPrueba(true) return end
  if FL.Sucio then FL.Sucio() end
end

local function CopiaProfunda(t)
  if type(t) ~= "table" then return t end
  local r = {}
  for k, v in pairs(t) do r[k] = CopiaProfunda(v) end
  return r
end

local function Iniciar()
  OathboundDB = OathboundDB or {}
  local db = OathboundDB
  db.gremios = db.gremios or {}
  -- La 0.1.x guardaba la hermandad como «Nombre-» cuando el juego no da reino: se funde con la clave buena.
  local viejas = {}
  for k in pairs(db.gremios) do if k:match("%-$") then viejas[#viejas + 1] = k end end
  for _, k in ipairs(viejas) do
    local g, bueno = db.gremios[k], k:gsub("%-+$", "")
    if bueno ~= "" then
      local d = db.gremios[bueno]
      if not d then
        g.fichas = {}           -- las fichas viejas llevan claves con guion: se piden de nuevo
        db.gremios[bueno] = g
      else
        for id, e in pairs(g.libro or {}) do if d.libro[id] == nil then d.libro[id] = e end end
        if (g.sec or 0) > (d.sec or 0) then d.sec = g.sec end
      end
    end
    db.gremios[k] = nil
  end
  db.op = db.op or {}
  local op = db.op
  if op.minimapa == nil then op.minimapa = true end
  if op.angulo == nil then op.angulo = 210 end
  if op.avisoJefe == nil then op.avisoJefe = true end
  if op.anunciar == nil then op.anunciar = true end
  op.avisarHermandad = nil   -- ya no se escribe nada en el chat de hermandad (0.12.5)
  if op.elegidos == nil then op.elegidos = true end
  if op.pedirBotin == nil then op.pedirBotin = true end
  if op.abrirReparto == nil then op.abrirReparto = true end
  if op.calidadMin == nil then op.calidadMin = 4 end
  op.icono = nil; op.iconoReiniciado = nil   -- el selector de iconos de las 0.5.1-0.5.8 ya no existe: siempre el logo
  db.deseos = db.deseos or {}          -- por personaje: [clave] = { [itemID] = { r = "ms" | "os", n = orden } }
  db.consumo = {}                      -- ya no se guardan informes para mandar después (se vacía lo que quedara)
  db.diag = db.diag or {}
  db.diag.cuentas = db.diag.cuentas or {}
  db.diag.ultimo = db.diag.ultimo or {}
  db.version = FL.VERSION
  FL.db = db
  FL.op = op
end

FL.Evento("ADDON_LOADED", function(nombre)
  if nombre == FL.ADDON then Iniciar() end
end)

FL.Evento("PLAYER_LOGIN", function()
  if not FL.db then Iniciar() end
  local n, s = UnitName("player")
  FL.Diag("nombreYo", tostring(n) .. " | " .. tostring(s) .. " | reino=" .. FL.Reino() .. " -> " .. FL.Yo())
  -- las versiones anteriores guardaban la clave corta ("Nombre"): la lista de deseos pasa a la clave entera
  local yo = FL.Yo()
  local corto = yo:match("^(%S+) ")
  if corto and FL.db.deseos[corto] and not FL.db.deseos[yo] then FL.db.deseos[yo] = FL.db.deseos[corto]; FL.db.deseos[corto] = nil end
  local g0 = FL.G()
  if corto and g0 and g0.fichas and g0.fichas[corto] then g0.fichas[corto] = nil end
  FL.PedirRoster()
  C_Timer.After(3, FL.PedirRoster)
  C_Timer.NewTicker(120, FL.PedirRoster)
end)

FL.Evento("GUILD_ROSTER_UPDATE", AlCambiarRoster)
FL.Evento("PLAYER_REGEN_ENABLED", AlDia)
FL.Evento("PLAYER_GUILD_UPDATE", function() FL.PedirRoster() end)

-------------------------------------------------------------------------------
-- /ob
-------------------------------------------------------------------------------
SLASH_OATHBOUND1 = "/ob"
SLASH_OATHBOUND2 = "/oathbound"
SlashCmdList.OATHBOUND = function(txt)
  txt = (txt or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, resto = txt:match("^(%S*)%s*(.*)$")
  cmd = (cmd or ""):lower()
  if cmd == "" then FL.Alternar()
  elseif cmd == "puntos" then FL.Mostrar("clasif")
  elseif cmd == "historial" then FL.Mostrar("historial")
  elseif cmd == "botin" or cmd == "botín" then FL.Mostrar("botin")
  elseif cmd == "reglas" then FL.Mostrar("reglas")
  elseif cmd == "ficha" then FL.VerFicha(resto ~= "" and FL.Clave(resto) or FL.Yo())
  elseif cmd == "reparto" then FL.AbrirReparto()
  elseif cmd == "admin" then FL.Mostrar("admin")
  elseif cmd == "bandas" then FL.Mostrar("bandas")
  elseif cmd == "calendario" then FL.Mostrar("calendario")
  elseif cmd == "opciones" then FL.AbrirOpciones()
  elseif cmd == "registro" then FL.AbrirRegistro(true)
  elseif cmd == "prueba" then FL.PonerModoPrueba(not FL.modoPrueba); FL.Refrescar()
  elseif cmd == "ejemplo" and (resto or ""):lower():find("repart") then FL.EjemploReparto()
  elseif cmd == "ejemplo" then FL.EjemploBotin()
  elseif cmd == "sync" then FL.Hola(); FL.Msg(L["Comparando el libro con la hermandad."])
  elseif cmd == "jefes" then FL.UI.HojaJefes()
  elseif cmd == "estado" then
    local g = FL.G()
    local n = 0
    if g then for _ in pairs(g.libro) do n = n + 1 end end
    FL.Msg((L["versión %s · %s · %s · %d apuntes · hermandad: %s%s"]):format(FL.VersionCompleta(), FL.Yo(), FL.NOMBRE_ROL[FL.Rol()] or "?", n,
      FL.ClaveGremio() or "ninguna", FL.modoPrueba and L[" · MODO DE PRUEBA"] or ""))
  else
    FL.Msg("/ob · /ob puntos · /ob historial · /ob botin · /ob bandas · /ob calendario · /ob reglas · /ob ficha [nombre] · /ob reparto · /ob registro · /ob opciones · /ob prueba · /ob ejemplo · /ob sync · /ob estado")
  end
end

function Oathbound_Compartimento(_, boton) FL.ClicIcono(boton) end

-------------------------------------------------------------------------------
-- Consumo del addon según el medidor del propio juego (C_AddOnProfiler). Solo se lee al acabar cada jefe y al salir, y se
-- guarda en este ordenador (FL.db.consumo, las últimas sesiones): no corre nada más mientras se juega ni se envía a nadie.
-------------------------------------------------------------------------------
local jefes = {}
local function Medida(nombre)
  local E = Enum and Enum.AddOnProfilerMetric
  local cual = E and E[nombre]
  if not cual or not C_AddOnProfiler or not C_AddOnProfiler.GetAddOnMetric then return nil end
  local ok, v = pcall(C_AddOnProfiler.GetAddOnMetric, FL.ADDON, cual)
  if ok and type(v) == "number" and not FL.Secreto(v) then return math.floor(v * 10000 + 0.5) / 10000 end
end
FL.Evento("ENCOUNTER_END", function(_, jefe)
  C_Timer.After(3, function()
    local m = Medida("EncounterAverageTime")
    if m and #jefes < 40 then jefes[#jefes + 1] = { jefe = not FL.Secreto(jefe) and jefe or "?", media = m, ultimos = Medida("RecentAverageTime"), pico = Medida("PeakTime") } end
  end)
end)
FL.Evento("PLAYER_LOGOUT", function()
  if not FL.db then return end
  local r = { t = time(), rev = FL.REVISION, dur = math.floor(GetTime() - (FL.entrada or GetTime())), jefes = jefes }
  for _, n in ipairs({ "SessionAverageTime", "PeakTime", "CountTimeOver1Ms", "CountTimeOver5Ms", "CountTimeOver10Ms", "CountTimeOver50Ms", "CountTimeOver100Ms" }) do r[n] = Medida(n) end
  if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
    pcall(function() UpdateAddOnMemoryUsage(); r.memoriaKB = math.floor(GetAddOnMemoryUsage(FL.ADDON) or 0) end)
  end
  local l = FL.db.consumo or {}
  table.insert(l, 1, r)
  while #l > 10 do table.remove(l) end
  FL.db.consumo = l
end)
FL.entrada = GetTime()
