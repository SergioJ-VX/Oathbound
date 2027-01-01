-- Oathbound: datos de rendimiento para el panel oculto de administración.
--  · Consumibles: cada jugador mide los suyos (fuera de combate por lanzamiento de objeto; en combate por lo que falta en las bolsas)
--    y manda el resumen de cada jefe a los administradores conectados.
--  · Medidor del juego (C_DamageMeter): oficiales y administradores en la banda copian daño, sanación, interrupciones,
--    disipaciones, daño recibido y muertes de cada jefe al salir de combate, y lo mandan a los administradores.
-- En Forever los addons no reciben el registro de combate y los valores en combate son secretos: todo se lee al terminar.

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L

local TIPOS_MEDIDOR = { d = 0, h = 2, i = 5, di = 6, dt = 7, m = 9 }   -- Enum.DamageMeterType
if Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone then
  local E = Enum.DamageMeterType
  TIPOS_MEDIDOR = { d = E.DamageDone, h = E.HealingDone, i = E.Interrupts, di = E.Dispels, dt = E.DamageTaken, m = E.Deaths }
end
-- Absorciones (cuentan como sanación, igual que en Warcraft Logs) y daño evitable, solo si el cliente los ofrece.
if Enum and Enum.DamageMeterType then
  local E = Enum.DamageMeterType
  if rawget(E, "Absorbs") then TIPOS_MEDIDOR.ab = E.Absorbs end
  if rawget(E, "AvoidableDamageTaken") then TIPOS_MEDIDOR.ev = E.AvoidableDamageTaken end
end
FL.NOMBRE_MEDIDA = { d = L["Daño"], h = L["Sanación"], i = L["Interrupciones"], di = L["Disipaciones"], dt = L["Daño recibido"], m = L["Muertes"] }

-- Quién puede quitar qué (clásico): interrupciones y disipaciones, para no pedírselo a quien no puede.
FL.PUEDE_INTERRUMPIR = { WARRIOR = true, ROGUE = true, SHAMAN = true, MAGE = true }
FL.PUEDE_DISIPAR = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true, MAGE = true }

local usos = {}            -- lista de { t, id } de consumibles gastados desde el último jefe
local antesCombate         -- recuento de consumibles al entrar en combate
local hechizoObjeto = {}   -- spellID -> itemID de los consumibles que llevo
local ultimoCorte = time()

-------------------------------------------------------------------------------
-- Consumibles propios
-------------------------------------------------------------------------------
-- Solo hace falta dentro de una mazmorra o banda (lo gastado fuera se descarta al entrar): en la ciudad, mover cosas
-- por las bolsas no pone a leerlas enteras cada vez.
local function EnInstancia()
  local _, tipo = GetInstanceInfo()
  return tipo == "raid" or tipo == "party"
end

local clases = {}   -- [id] = es consumible (no cambia nunca)
local function EsConsumible(id)
  if clases[id] ~= nil then return clases[id] end
  if not (C_Item and C_Item.GetItemInfoInstant) then return false end
  local _, _, _, _, _, clase = C_Item.GetItemInfoInstant(id)
  if clase ~= nil then clases[id] = clase == 0 end
  return clase == 0
end

local function Bolsas()
  local r = {}
  if not (C_Container and C_Container.GetContainerNumSlots) then return r end
  for b = 0, (NUM_BAG_SLOTS or 4) do
    for s = 1, (C_Container.GetContainerNumSlots(b) or 0) do
      local info = C_Container.GetContainerItemInfo(b, s)
      local id = info and info.itemID
      if id and not FL.Secreto(id) and EsConsumible(id) then r[id] = (r[id] or 0) + (info.stackCount or 1) end
    end
  end
  return r
end

local conHechizo = {}   -- objetos cuyo hechizo ya está en el mapa
local function MapaHechizos(cuenta)
  if not (C_Item and C_Item.GetItemSpell) then return end
  for id in pairs(cuenta) do
    if not conHechizo[id] then
      local _, sp = C_Item.GetItemSpell(id)
      if sp then hechizoObjeto[sp] = id; conHechizo[id] = true end
    end
  end
end

FL.Evento("PLAYER_REGEN_DISABLED", function()
  antesCombate = EnInstancia() and Bolsas() or nil
end)

FL.Evento("PLAYER_REGEN_ENABLED", function()
  if FL.CapturarPendiente then FL.CapturarPendiente() end
  if not antesCombate then return end
  C_Timer.After(0.3, function()
    local ahora = Bolsas()
    if antesCombate then
      for id, n in pairs(antesCombate) do
        local falta = n - (ahora[id] or 0)
        for _ = 1, math.max(0, math.min(falta, 20)) do usos[#usos + 1] = { t = time(), id = id } end
      end
    end
    antesCombate = nil
    MapaHechizos(ahora)
    if FL.CapturarPendiente then FL.CapturarPendiente() end
  end)
end)

FL.EventoPropio("UNIT_SPELLCAST_SUCCEEDED", function(unidad, _, hechizo)
  if unidad ~= "player" or InCombatLockdown() or FL.Secreto(hechizo) then return end
  local id = hechizoObjeto[hechizo]
  if id then usos[#usos + 1] = { t = time(), id = id } end
end)

FL.Evento("PLAYER_ENTERING_WORLD", function()
  C_Timer.After(5, function() if not InCombatLockdown() then MapaHechizos(Bolsas()) end end)
  local _, tipo = GetInstanceInfo()
  if tipo == "raid" or tipo == "party" then ultimoCorte = time(); wipe(usos) end
end)
FL.Evento("BAG_UPDATE_DELAYED", function()
  if not InCombatLockdown() and EnInstancia() then MapaHechizos(Bolsas()) end
end)

-------------------------------------------------------------------------------
-- Jefes: al terminar, cerrar el tramo de consumibles y copiar el medidor
-------------------------------------------------------------------------------
local pendiente   -- { clave, jefe, banda, t, inicio, exito, intentos }

local function ClaveEncuentro(jefe, inicio)
  return (jefe or "?") .. "@" .. math.floor((inicio or time()) / 60)
end

-- Quién está en el grupo: por GUID y por nombre, con el papel asignado (tanque/sanador/daño) si lo hay.
-- Solo se cuentan fuentes del grupo: así ni el jefe ni los bichos ni las mascotas salen como jugadores.
local function MapaGUID()
  local m, nombres, papeles = {}, {}, {}
  local function Poner(u)
    local c = FL.ClaveUnidad(u)
    if not c then return end
    local g = UnitGUID(u)
    if g and not FL.Secreto(g) then m[g] = c end
    nombres[c] = true
    local n = UnitName(u)
    if n and not FL.Secreto(n) then nombres[FL.Clave(n)] = c end
    local r = UnitGroupRolesAssigned and UnitGroupRolesAssigned(u)
    if r == "TANK" then papeles[c] = "tank" elseif r == "HEALER" then papeles[c] = "heal" elseif r == "DAMAGER" then papeles[c] = "dps" end
  end
  Poner("player")
  if IsInRaid() then for i = 1, GetNumGroupMembers() do Poner("raid" .. i) end
  else for i = 1, 4 do Poner("party" .. i) end end
  return m, nombres, papeles
end

local function LeerMedidor(enc)
  if not (C_DamageMeter and C_DamageMeter.GetAvailableCombatSessions) then return false end
  local sesiones = C_DamageMeter.GetAvailableCombatSessions()
  if not sesiones or #sesiones == 0 then return false end
  local ult
  for _, s in ipairs(sesiones) do
    if FL.Secreto(s.sessionID) then return false end
    if not ult or s.sessionID > ult.sessionID then ult = s end
  end
  local guids, nombres, papeles = MapaGUID()
  local por = {}
  for campo, tipo in pairs(TIPOS_MEDIDOR) do
    local ok, ses = pcall(C_DamageMeter.GetCombatSessionFromID, ult.sessionID, tipo)
    if ok and ses and ses.combatSources then
      for _, src in ipairs(ses.combatSources) do
        if FL.Secreto(src.totalAmount) then return false end
        local clave
        if src.isLocalPlayer then clave = FL.Yo()
        elseif src.sourceGUID and not FL.Secreto(src.sourceGUID) then clave = guids[src.sourceGUID] end
        if not clave and src.name and not FL.Secreto(src.name) then
          local k = FL.Clave(src.name)
          if nombres[k] == true then clave = k elseif type(nombres[k]) == "string" then clave = nombres[k] end
        end
        if clave then
          local x = por[clave] or { clase = src.classFilename, rol = papeles[clave] }
          x[campo] = (x[campo] or 0) + (src.totalAmount or 0)
          por[clave] = x
        end
      end
    end
  end
  local dur = ult.durationSeconds
  if dur == nil or FL.Secreto(dur) then dur = math.max(1, time() - (FL.inicioJefe or time())) end
  enc.dur = dur
  enc.por = por
  return true
end

local function GuardarEncuentro(enc, deQuien)
  local g = FL.G()
  if not g then return end
  g.rendimiento.enc = g.rendimiento.enc or {}
  local e = g.rendimiento.enc[enc.clave]
  if not e then
    -- El mismo jefe visto por otro jugador puede llegar con otra clave (relojes distintos): unir si está a menos de 3 min.
    for _, x in pairs(g.rendimiento.enc) do
      if x.jefe == enc.jefe and math.abs((x.t or 0) - (enc.t or 0)) < 180 and (not x.q or not enc.q or x.q == enc.q) then e = x break end
    end
  end
  if not e then
    e = { clave = enc.clave, jefe = enc.jefe, banda = enc.banda, t = enc.t, exito = enc.exito, por = {}, cons = {}, q = enc.q }
    g.rendimiento.enc[enc.clave] = e
  end
  if enc.por and (not e.dur or (enc.dur or 0) > (e.dur or 0)) then e.por = enc.por; e.dur = enc.dur; e.fuente = deQuien; e.pap = nil end
  if enc.q and not e.q then e.q = enc.q end
  if enc.cons then for clave, l in pairs(enc.cons) do e.cons[clave] = l end end
  -- Se guardan 120 días: los percentiles necesitan historial.
  local limite = time() - 120 * 86400
  for k, x in pairs(g.rendimiento.enc) do if (x.t or 0) < limite then g.rendimiento.enc[k] = nil end end
  if FL.Refrescar then FL.Refrescar() end
end
FL.GuardarEncuentro = GuardarEncuentro

function FL.EncuentroGuardado(enc)
  local g = FL.G()
  if not g or not g.rendimiento.enc then return nil end
  if g.rendimiento.enc[enc.clave] then return g.rendimiento.enc[enc.clave] end
  for _, x in pairs(g.rendimiento.enc) do
    if x.jefe == enc.jefe and math.abs((x.t or 0) - (enc.t or 0)) < 180 and (not x.q or not enc.q or x.q == enc.q) then return x end
  end
end

local function MisConsumos(desde)
  local c = {}
  for _, u in ipairs(usos) do if u.t >= desde then c[u.id] = (c[u.id] or 0) + 1 end end
  return c
end

function FL.CapturarPendiente()
  local p = pendiente
  if not p or InCombatLockdown() then return end
  -- 1) el medidor, cuanto antes (otros addons lo borran poco después del combate)
  if p.medir and not p.medido then
    local leido = {}
    if LeerMedidor(leido) then
      p.por, p.dur, p.medido = leido.por, leido.dur, true
    else
      p.intentos = (p.intentos or 0) + 1
      if p.intentos < 20 then C_Timer.After(0.5, FL.CapturarPendiente) return end
      p.medido = true
      FL.Diag("medidorSinDatos", p.clave)
    end
  end
  -- 2) esperar a que se haya contado lo que falta en las bolsas
  if antesCombate then return end
  pendiente = nil
  local enc = { clave = p.clave, jefe = p.jefe, banda = p.banda, t = p.t, exito = p.exito, por = p.por, dur = p.dur, q = p.q }
  enc.cons = { [FL.Yo()] = MisConsumos(p.desde) }
  if p.exito then
    wipe(usos)
    ultimoCorte = p.t
  end
  if FL.modoPrueba then return end
  if FL.EsOficial() then GuardarEncuentro(enc, FL.Yo()) end
  -- solo las bandas viajan a los administradores: lo de mazmorra se queda en local (sirve para probar el panel)
  if p.enBanda and FL.EnviarRendimiento then FL.EnviarRendimiento(enc) end
  -- y el resumen público ("lo mejor de cada uno") a toda la hermandad, si otro oficial no lo ha mandado ya
  if p.enBanda and enc.por and FL.PublicarRendimiento then
    C_Timer.After(math.random(2, 9), function()
      local g = FL.G()
      if g and g.rendimiento.pub and g.rendimiento.pub[enc.clave] and g.rendimiento.pub[enc.clave].de ~= FL.Yo() then return end
      -- lo guardado ya lleva los consumibles que han mandado los demás en estos segundos
      local guardado = g and g.rendimiento.enc and FL.EncuentroGuardado and FL.EncuentroGuardado(enc)
      FL.PublicarRendimiento(guardado and guardado.por and guardado or enc)
    end)
  end
end

FL.Evento("ENCOUNTER_START", function(_, nombre)
  FL.inicioJefe = time()
end)

FL.Evento("ENCOUNTER_END", function(id, nombre, _, _, exito)
  if FL.Secreto(nombre) then nombre = nil end
  if FL.Secreto(exito) then exito = nil end
  nombre = FL.NombreJefe(id, nombre)
  local banda, tipo = FL.Instancia()
  if tipo ~= "raid" and tipo ~= "party" then return end
  local inicio = FL.inicioJefe or time()
  pendiente = {
    clave = ClaveEncuentro(nombre, inicio), jefe = nombre or L["Jefe"], banda = banda, t = time(), desde = ultimoCorte,
    exito = (exito == 1 or exito == true), medir = FL.EsOficial(), enBanda = tipo == "raid", q = FL.LiderBanda and FL.LiderBanda() or nil,
  }
  C_Timer.After(0.2, FL.CapturarPendiente)
end)

-- Details y otros medidores borran las sesiones poco después del combate: copiar antes del borrado.
if C_DamageMeter and C_DamageMeter.ResetAllCombatSessions then
  local original = C_DamageMeter.ResetAllCombatSessions
  C_DamageMeter.ResetAllCombatSessions = function(...)
    if pendiente and not InCombatLockdown() then pcall(FL.CapturarPendiente) end
    return original(...)
  end
end

-------------------------------------------------------------------------------
-- Valoración "lógica según la clase" de cada jugador en un encuentro
-------------------------------------------------------------------------------
local function Mediana(l)
  if #l == 0 then return nil end
  table.sort(l)
  local m = math.floor((#l + 1) / 2)
  if #l % 2 == 0 then return (l[m] + l[m + 1]) / 2 end
  return l[m]
end

-- Papel de partida de alguien, sin mirar el combate: el asignado en el grupo, si no su plaza en el roster (la pone
-- un oficial), si no la ficha (talentos), si no el rol de tanque de la hermandad.
local function PapelBase(clave, x, banda)
  if x and x.rol and FL.NOMBRE_PAPEL[x.rol] then return x.rol end
  local pl = FL.PlazaDe and FL.PlazaDe(clave)
  if banda and pl and pl.papelGrupo and FL.NOMBRE_PAPEL[pl.papelGrupo] then      -- en una banda de 10 manda su papel «En 10»
    local _, b = FL.BandaPorNombre(banda)
    if b and (b.tam or 20) <= 10 then return pl.papelGrupo end
  end
  if pl and pl.papel and FL.NOMBRE_PAPEL[pl.papel] then return pl.papel end
  local g = FL.G()
  local f = g and g.fichas[clave]
  if f and f.papel and FL.NOMBRE_PAPEL[f.papel] then return f.papel end
  if FL.Tanque(clave) then return "tank" end
  return nil
end

-- Papeles de todos en un combate. El papel de partida se corrige con lo que pasó de verdad, porque el papel
-- asignado miente a menudo (visto en datos reales: un druida marcado «daño» que tanqueó toda la mazmorra y un
-- segundo «tanque» al que casi no pegaron):
--  · sanador = quien sana mucho más de lo que pega; quien figura de sanador pero solo pegó, cuenta como daño;
--  · un «tanque» al que apenas pegan (menos del 15 % de los golpes y de un tercio de lo del que más) cuenta como daño;
--  · si no queda ningún tanque y alguien se lleva el 40 % de los golpes y un 30 % más que el siguiente, ese es el tanque.
-- Se calcula una vez y se guarda con el combate (e.pap): así el historial compara siempre con el mismo criterio.
function FL.Papeles(e)
  if not e or not e.por then return {} end
  if e.pap then return e.pap end
  local pap, totalDT, totalH = {}, 0, 0
  for _, x in pairs(e.por) do totalDT = totalDT + (x.dt or 0); totalH = totalH + (x.h or 0) + (x.ab or 0) end
  local topDT, topClave, segundoDT = 0, nil, 0
  for clave, x in pairs(e.por) do
    local dt = x.dt or 0
    if dt > topDT or (dt == topDT and topClave and clave < topClave) then segundoDT = topDT; topDT = dt; topClave = clave
    elseif dt > segundoDT then segundoDT = dt end
  end
  local hayTanque = false
  for clave, x in pairs(e.por) do
    local p = PapelBase(clave, x, e.banda)
    local d, h, dt = x.d or 0, (x.h or 0) + (x.ab or 0), x.dt or 0
    if p ~= "heal" and h > d * 2 and totalH > 0 and h >= totalH * 0.25 then p = "heal"
    elseif p == "heal" and d > h * 3 then p = "dps"
    elseif not p then p = (h > d * 1.5 and h > 0) and "heal" or "dps" end
    if p == "tank" and totalDT > 0 and dt < totalDT * 0.15 and dt * 3 < topDT then p = "dps" end
    if p == "tank" then hayTanque = true end
    pap[clave] = p
  end
  if not hayTanque and topClave and totalDT > 0 and topDT >= totalDT * 0.4 and topDT >= segundoDT * 1.3 and pap[topClave] ~= "heal" then
    pap[topClave] = "tank"
  end
  e.pap = pap
  return pap
end

-- Papel de alguien en un combate (e) o, sin combate, su papel de partida.
function FL.PapelDe(clave, x, e)
  if e and e.por and e.por[clave] then return FL.Papeles(e)[clave] or "dps" end
  local p = PapelBase(clave, x)
  if p then return p end
  if x and (x.h or 0) > (x.d or 0) * 1.5 then return "heal" end
  return "dps"
end

-- El papel con el que alguien va a una raid de tantas plazas: en las de 10 manda el de «En 10» del Roster, si lo tiene.
function FL.PapelEnRaid(clave, plazas)
  if (tonumber(plazas) or 20) <= 10 then
    local pl = FL.PlazaDe and FL.PlazaDe(clave)
    if pl and pl.papelGrupo and FL.NOMBRE_PAPEL[pl.papelGrupo] then return pl.papelGrupo end
  end
  return FL.PapelDe(clave)
end

-- Devuelve filas { clave, papel, x, cons, notas = { texto, nivel } } con notas solo donde tienen sentido para su clase y papel.
function FL.Valorar(e)
  local filas, porPapel = {}, { tank = {}, heal = {}, dps = {} }
  local interrumpe, disipa = 0, 0
  local claves = {}
  for clave in pairs(e.por or {}) do claves[clave] = true end
  for clave in pairs(e.cons or {}) do claves[clave] = true end
  for clave in pairs(claves) do
    local x = (e.por or {})[clave] or {}
    local papel = FL.PapelDe(clave, x, e)
    local f = { clave = clave, papel = papel, x = x, cons = (e.cons or {})[clave], notas = {}, clase = x.clase or FL.ClaseDe(clave) }
    filas[#filas + 1] = f
    local medida = papel == "heal" and x.h or (papel == "tank" and x.dt) or x.d
    if medida then table.insert(porPapel[papel], medida) end
    interrumpe = interrumpe + (x.i or 0)
    disipa = disipa + (x.di or 0)
  end
  local med = { tank = Mediana(porPapel.tank), heal = Mediana(porPapel.heal), dps = Mediana(porPapel.dps) }
  for _, f in ipairs(filas) do
    local x = f.x
    if f.papel == "dps" and med.dps and med.dps > 0 and x.d then
      local r = x.d / med.dps
      f.relativo = r
      if r < 0.6 then table.insert(f.notas, { (L["Daño al %d %% de la mediana de los de daño"]):format(r * 100), 2 }) end
      if r > 1.3 then table.insert(f.notas, { (L["Daño al %d %% de la mediana"]):format(r * 100), 0 }) end
    elseif f.papel == "heal" and med.heal and med.heal > 0 and x.h then
      local r = x.h / med.heal
      f.relativo = r
      if r < 0.6 then table.insert(f.notas, { (L["Sanación al %d %% de la mediana de sanadores"]):format(r * 100), 2 }) end
    elseif f.papel == "tank" then
      -- al tanque no se le mide el daño: se le reconoce lo que aguanta
      f.relativo = nil
      local total = 0
      for _, y in pairs(e.por or {}) do total = total + (y.dt or 0) end
      if total > 0 and (x.dt or 0) > 0 then
        f.aguanta = x.dt / total
        table.insert(f.notas, { (L["Aguantó el %d %% del daño recibido por el grupo"]):format(f.aguanta * 100), 0 })
      end
    end
    if FL.PUEDE_INTERRUMPIR[f.clase or ""] and interrumpe > 0 and (x.i or 0) == 0 and f.papel ~= "heal" then
      table.insert(f.notas, { L["No interrumpió (su clase puede y otros sí lo hicieron)"], 1 })
    end
    if FL.PUEDE_DISIPAR[f.clase or ""] and f.papel == "heal" and disipa > 0 and (x.di or 0) == 0 then
      table.insert(f.notas, { L["No disipó (sanador que puede disipar; otros sí lo hicieron)"], 1 })
    end
    if (x.m or 0) > 0 then table.insert(f.notas, { (L["Murió %d %s"]):format(x.m, x.m == 1 and "vez" or "veces"), 1 }) end
    if f.cons then
      local n = 0
      for _, c in pairs(f.cons) do n = n + c end
      f.nCons = n
      if n == 0 then table.insert(f.notas, { L["Sin consumibles en este jefe"], 1 }) end
    else
      f.nCons = nil
    end
  end
  FL.Clasificar(filas)
  return filas, med
end

-- Ordena como clasificación: daño, sanadores y tanques, cada grupo de mejor a peor, con puesto dentro de su papel.
function FL.Clasificar(filas)
  local orden = { dps = 1, heal = 2, tank = 3 }
  local function medida(d) return (d.papel == "heal" and d.x.h) or (d.papel == "tank" and d.x.dt) or d.x.d or 0 end
  table.sort(filas, function(a, b)
    local oa, ob = orden[a.papel] or 9, orden[b.papel] or 9
    if oa ~= ob then return oa < ob end
    local ma, mb = medida(a), medida(b)
    if ma ~= mb then return ma > mb end
    return a.clave < b.clave
  end)
  local n = {}
  for _, d in ipairs(filas) do n[d.papel] = (n[d.papel] or 0) + 1; d.puesto = n[d.papel] end
  return filas
end

-- "Lo mejor de cada uno": lo que se puede enseñar a todos. Sin cifras, sin muertes, sin notas malas:
-- papel, podio (1-3), % sobre la mediana solo si está por encima, interrupciones y disipaciones.
function FL.FilasPublicas(e)
  local filas = FL.Valorar(e)
  local pub = {}
  for _, f in ipairs(filas) do
    local notas = {}
    for _, n in ipairs(f.notas) do if n[2] == 0 then notas[#notas + 1] = n end end
    pub[#pub + 1] = { clave = f.clave, clase = f.clase, papel = f.papel, publico = true,
      puesto = f.puesto <= 3 and f.puesto or nil, relativo = (f.relativo and f.relativo >= 1) and f.relativo or nil,
      x = { i = (f.x.i or 0) > 0 and f.x.i or nil, di = (f.x.di or 0) > 0 and f.x.di or nil }, notas = notas }
  end
  return pub
end

-- Resumen público recibido (o hecho aquí): se guarda aparte del medidor completo.
function FL.GuardarPublico(res)
  local g = FL.G()
  if not g or not res or not res.clave then return end
  g.rendimiento.pub = g.rendimiento.pub or {}
  local ya = g.rendimiento.pub[res.clave]
  if not ya then
    for k, x in pairs(g.rendimiento.pub) do
      if x.jefe == res.jefe and math.abs((x.t or 0) - (res.t or 0)) < 180 and (not x.q or not res.q or x.q == res.q) then
        -- ya hay resumen de ese combate: se queda el primero, salvo que el nuevo traiga menciones y el viejo no
        if x.menc or not res.menc then return end
        g.rendimiento.pub[k] = nil
        break
      end
    end
  end
  if ya and ya.t and res.t and ya.t <= res.t and #(ya.filas or {}) >= #(res.filas or {}) and (ya.menc or not res.menc) then return end
  g.rendimiento.pub[res.clave] = res
  local limite = time() - 120 * 86400
  for k, x in pairs(g.rendimiento.pub) do if (x.t or 0) < limite then g.rendimiento.pub[k] = nil end end
  if FL.Refrescar then FL.Refrescar() end
end

-- Filas de un combate para quien mira, según su nivel: 2 = tabla completa, 1 = lo mejor de cada uno, 0 = nada.
-- Devuelve filas, nivel, completo (true si son las del medidor completo).
function FL.FilasParaMi(clave)
  local g = FL.G()
  local nivel = FL.NivelRend()
  if nivel == 0 or not g then return {}, nivel, false end
  local e = g.rendimiento.enc and g.rendimiento.enc[clave]
  if nivel == 2 and e and e.por then return FL.Valorar(e), 2, true end
  if nivel == 2 and e and e.cons and not e.por then return FL.Valorar(e), 2, true end
  if e and e.por then return FL.FilasPublicas(e), 1, false end
  local p = g.rendimiento.pub and g.rendimiento.pub[clave]
  if p then
    local l = {}
    for _, f in ipairs(p.filas or {}) do l[#l + 1] = { clave = f.clave, clase = f.clase, papel = f.papel, publico = true, puesto = f.puesto, relativo = f.relativo, x = { i = f.i, di = f.di }, notas = {} } end
    return l, nivel, false
  end
  return {}, nivel, false
end

-------------------------------------------------------------------------------
-- Menciones: reconocimientos en positivo, con la lógica de Warcraft Logs adaptada a lo que Forever deja leer.
--  · Se compara el RITMO (daño o sanación por segundo de combate), no el total: un combate largo no premia a nadie.
--  · Solo cuentan los jefes muertos, como en Warcraft Logs.
--  · Las absorciones cuentan como sanación.
--  · El percentil compara con el historial de la hermandad en ese mismo jefe, misma clase y mismo papel
--    (Warcraft Logs compara con todo el mundo por especialización; aquí no hay más datos que los nuestros).
--  · «Ejecución» = sin muertes y con poco daño evitable, como la clasificación de ejecución de Warcraft Logs.
-- Nunca sale una lista completa ni un último puesto: como mucho la mitad del grupo comparado y tres nombres.
-------------------------------------------------------------------------------
FL.MENCIONES_ORDEN = { "dano", "sanacion", "muralla", "cortes", "limpieza", "impecable", "superacion", "preparado" }
FL.MENCIONES_NOCHE = { "general", "companero", "constante" }
FL.MENCION = {
  dano       = { titulo = L["Más daño"],            icono = "Interface\\Icons\\Ability_DualWield" },
  sanacion   = { titulo = L["Más sanación"],        icono = "Interface\\Icons\\Spell_Holy_FlashHeal" },
  muralla    = { titulo = L["Muralla"],             icono = "Interface\\Icons\\Ability_Defend",              det = L["Aguantó el %d %% de los golpes"] },
  cortes     = { titulo = L["Cortes"],              icono = "Interface\\Icons\\Ability_Kick",                det = L["%d interrupciones"] },
  limpieza   = { titulo = L["Limpieza"],            icono = "Interface\\Icons\\Spell_Holy_DispelMagic",      det = L["%d disipaciones"] },
  impecable  = { titulo = L["Impecable"],           icono = "Interface\\Icons\\Ability_Rogue_Feint",         nota = L["Sin morir y esquivando lo evitable"] },
  superacion = { titulo = L["Marca personal"],      icono = "Interface\\Icons\\Ability_Rogue_Sprint",        det = L["%d %% por encima de su mejor combate"] },
  preparado  = { titulo = L["Preparado"],           icono = "Interface\\Icons\\INV_Potion_54",               nota = L["Vino con consumibles y los usó"] },
  general    = { titulo = L["Mejor de la noche"],   icono = "Interface\\Icons\\INV_Crown_01",                nota = L["El más completo en su papel, jefe a jefe"] },
  companero  = { titulo = L["Compañero"],           icono = "Interface\\Icons\\Spell_Holy_PrayerOfHealing",  nota = L["Se quedó en reserva para que otro jugara"] },
  constante  = { titulo = L["Constante"],           icono = "Interface\\Icons\\INV_Misc_PocketWatch_01",     det = L["%d semanas seguidas viniendo"] },
}
local PCT = L["Percentil %d de la hermandad en este jefe"]

local function Ritmo(e, x, papel)
  local dur = math.max(tonumber(e.dur) or 0, 1)
  if papel == "heal" then return ((x.h or 0) + (x.ab or 0)) / dur end
  return (x.d or 0) / dur
end
FL.Ritmo = Ritmo

-- Un combate vale para comparar ritmos si el jefe murió, duró lo bastante para que el ritmo signifique algo
-- y hay medidor de al menos tres personas.
local function Valido(e)
  if not e or not e.exito or not e.por or (tonumber(e.dur) or 0) < 10 then return false end
  local n = 0
  for _, x in pairs(e.por) do if (x.d or 0) + (x.h or 0) > 0 then n = n + 1 end end
  return n >= 3
end
FL.CombateValido = Valido

-- Cuántos nombres puede llevar una mención cuando se comparan n personas: nunca más de la mitad, ni más de tres.
local function Cupo(n)
  if n <= 0 then return 0 end
  return math.max(1, math.min(3, math.floor(n / 2)))
end

-- Los primeros de una lista { clave, valor } (de mayor a menor), con el cupo. Un empate en el corte no se decide
-- por orden alfabético: si los empatados no caben todos, no entra ninguno de ellos (y si no queda nadie, no hay mención).
local function Primeros(l, cupo)
  table.sort(l, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
  cupo = math.min(cupo or Cupo(#l), #l)
  if cupo > 0 and l[cupo + 1] and l[cupo + 1][2] == l[cupo][2] then
    local v = l[cupo][2]
    while cupo > 0 and l[cupo][2] == v do cupo = cupo - 1 end
  end
  local r = {}
  for i = 1, cupo do r[i] = l[i][1] end
  return r, l[1] and l[1][2]
end
FL.PrimerosDe = Primeros

-- Percentil de un ritmo frente al historial de la hermandad en ese jefe, como en Warcraft Logs: % de marcas por
-- debajo (las iguales cuentan la mitad). Primero entre los de su misma clase y papel (hacen falta 8 marcas de al
-- menos 2 personas más); si no hay bastantes, entre todos los de su papel (12 marcas de al menos 3 personas más).
-- nil si no hay historial suficiente: mejor no decir nada que dar un número sin base.
function FL.Percentil(e, clave, papel, clase)
  local g = FL.G()
  local x = e.por and e.por[clave]
  if not g or not x or not g.rendimiento.enc or not Valido(e) then return nil end
  local mio = Ritmo(e, x, papel)
  if mio <= 0 then return nil end
  local function Contar(mismaClase)
    local n, debajo, igual, otros, nOtros = 0, 0, 0, {}, 0
    for _, o in pairs(g.rendimiento.enc) do
      if o.jefe == e.jefe and Valido(o) then
        local pap = FL.Papeles(o)
        for k, y in pairs(o.por) do
          if not (o == e and k == clave) and pap[k] == papel and (not mismaClase or (y.clase or FL.ClaseDe(k)) == clase) then
            local r = Ritmo(o, y, papel)
            if r > 0 then
              n = n + 1
              if r < mio then debajo = debajo + 1 elseif r == mio then igual = igual + 1 end
              if k ~= clave and not otros[k] then otros[k] = true; nOtros = nOtros + 1 end
            end
          end
        end
      end
    end
    return n, debajo, igual, nOtros
  end
  local n, debajo, igual, otros = Contar(true)
  if n < 8 or otros < 2 then
    n, debajo, igual, otros = Contar(false)
    if n < 12 or otros < 3 then return nil end
  end
  return math.floor(100 * (debajo + 0.5 * igual) / n), n
end

-- Mejora sobre la mejor marca propia en ese jefe (en %), con al menos dos muertes anteriores en el mismo papel.
-- nil si no la supera por un 3 % al menos (menos que eso es ruido, no una marca).
function FL.MejoraPersonal(e, clave, papel)
  local g = FL.G()
  local x = e.por and e.por[clave]
  if not g or not x or not g.rendimiento.enc or not Valido(e) then return nil end
  local mio, mejor, n = Ritmo(e, x, papel), 0, 0
  for _, o in pairs(g.rendimiento.enc) do
    if o ~= e and o.jefe == e.jefe and Valido(o) and o.por[clave] and (o.t or 0) < (e.t or 0) and FL.Papeles(o)[clave] == papel then
      local r = Ritmo(o, o.por[clave], papel)
      if r > 0 then n = n + 1; if r > mejor then mejor = r end end
    end
  end
  if n < 2 or mejor <= 0 then return nil end
  local pct = math.floor((mio / mejor - 1) * 100 + 0.5)
  if pct < 3 then return nil end
  return pct
end

-- Menciones de un jefe a partir del medidor completo: { { clave, quien = {…}, det = número o nil } }.
function FL.Menciones(e)
  local m = {}
  if not e or not e.por or not e.exito then return m end
  local valido = Valido(e)
  local papeles = FL.Papeles(e)
  local n = 0
  local dps, heal, tank, cortes, limpia, limpio, mejora, prep = {}, {}, {}, {}, {}, {}, {}, {}
  local totalDT, hayEv = 0, false
  for clave, x in pairs(e.por) do
    local p = papeles[clave]
    n = n + 1
    totalDT = totalDT + (x.dt or 0)
    if x.ev then hayEv = true end
    if p == "heal" then
      if (x.h or 0) + (x.ab or 0) > 0 then heal[#heal + 1] = { clave, (x.h or 0) + (x.ab or 0) } end
    else
      if (x.d or 0) > 0 then dps[#dps + 1] = { clave, x.d } end
      if p == "tank" and (x.dt or 0) > 0 then tank[#tank + 1] = { clave, x.dt } end
    end
    if (x.i or 0) > 0 then cortes[#cortes + 1] = { clave, x.i } end
    if (x.di or 0) > 0 then limpia[#limpia + 1] = { clave, x.di } end
    local mj = FL.MejoraPersonal(e, clave, p)
    if mj then mejora[#mejora + 1] = { clave, mj } end
  end
  local function Poner(clave, quien, det)
    if quien and #quien > 0 then m[#m + 1] = { clave = clave, quien = quien, det = det } end
  end
  -- Más daño / más sanación: si el primero está en el cuarto alto del historial, se dice su percentil
  local function ConPercentil(clave, lista)
    if not valido then return end
    local quien = Primeros(lista)
    if not quien[1] then return end
    local pct = FL.Percentil(e, quien[1], papeles[quien[1]], e.por[quien[1]].clase or FL.ClaseDe(quien[1]))
    Poner(clave, quien, (pct and pct >= 75) and pct or nil)
  end
  ConPercentil("dano", dps)
  ConPercentil("sanacion", heal)
  -- Muralla: el tanque que más aguantó; si dos se reparten los golpes casi a medias (cambio de tanque), los dos
  if #tank > 0 and totalDT > 0 then
    table.sort(tank, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    local quien, suma = { tank[1][1] }, tank[1][2]
    if tank[2] and tank[2][2] >= tank[1][2] * 0.8 then quien[2] = tank[2][1]; suma = suma + tank[2][2] end
    Poner("muralla", quien, math.floor(suma / totalDT * 100 + 0.5))
  end
  local q, v = Primeros(cortes, 3); Poner("cortes", q, v)
  q, v = Primeros(limpia, 3); Poner("limpieza", q, v)
  -- Impecable: sin morir y con el menor daño evitable (los tanques no cuentan: les pegan por oficio)
  if hayEv and n >= 5 and valido then
    for clave, x in pairs(e.por) do
      if papeles[clave] ~= "tank" and (x.m or 0) == 0 and ((x.d or 0) + (x.h or 0)) > 0 then limpio[#limpio + 1] = { clave, -(x.ev or 0) } end
    end
    Poner("impecable", (Primeros(limpio)))
  end
  q, v = Primeros(mejora, 3); Poner("superacion", q, v)
  -- Preparado: quien gastó consumibles para este jefe (cada uno cuenta los suyos y los manda)
  local conDatos = 0
  for clave, l in pairs(e.cons or {}) do
    local c = 0
    for _, k in pairs(l) do c = c + k end
    conDatos = conDatos + 1
    if c > 0 then prep[#prep + 1] = { clave, c } end
  end
  if conDatos >= 3 then Poner("preparado", (Primeros(prep))) end
  return m
end

-- Mejor de la noche: en cada jefe muerto, cada uno puntúa su ritmo frente al mejor de su papel (como los puntos
-- All Star de Warcraft Logs: mi marca / la mejor), con un pequeño extra de ejecución; se promedia.
-- Ganar entre más gente vale más (un papel con dos personas no da la nota máxima) y hay que estar en el 60 % de los jefes.
function FL.GeneralNoche(e)
  local g = FL.G()
  if not g or not e or not g.rendimiento.enc then return {} end
  local suma, veces, jefes = {}, {}, 0
  for _, o in pairs(g.rendimiento.enc) do
    if Valido(o) and o.banda == e.banda and math.abs((o.t or 0) - (e.t or 0)) < 12 * 3600 and (not o.q or not e.q or o.q == e.q) then
      jefes = jefes + 1
      local tope, cuantos, papeles = {}, {}, FL.Papeles(o)
      for clave, x in pairs(o.por) do
        local p = papeles[clave]
        local r = Ritmo(o, x, p)
        cuantos[p] = (cuantos[p] or 0) + 1
        if r > (tope[p] or 0) then tope[p] = r end
      end
      for clave, x in pairs(o.por) do
        local p = papeles[clave]
        if (cuantos[p] or 0) >= 2 and (tope[p] or 0) > 0 then
          local nota = Ritmo(o, x, p) / tope[p] * (1 - 1 / (cuantos[p] + 1))
          if (x.m or 0) == 0 then nota = nota + 0.05 end
          if (x.i or 0) + (x.di or 0) > 0 then nota = nota + 0.05 end
          suma[clave] = (suma[clave] or 0) + nota
          veces[clave] = (veces[clave] or 0) + 1
        end
      end
    end
  end
  if jefes < 2 then return {} end
  local l = {}
  for clave, s in pairs(suma) do
    if veces[clave] >= math.ceil(jefes * 0.6) then l[#l + 1] = { clave, math.floor(s / veces[clave] * 1000 + 0.5) } end
  end
  return (Primeros(l))
end

-- Texto de detalle de una mención ya calculada.
local function Detalle(clave, det)
  local d = FL.MENCION[clave]
  if not d then return nil end
  if (clave == "dano" or clave == "sanacion") then return det and PCT:format(det) or nil end
  if d.det and det then return d.det:format(det) end
  return d.nota
end

local function Vestir(clave, quien, det)
  local d = FL.MENCION[clave]
  if not d or not quien or #quien == 0 then return nil end
  return { clave = clave, titulo = d.titulo, icono = d.icono, quien = quien, detalle = Detalle(clave, det) }
end

-- El resumen público de un jefe: el más cercano a t (o el último), de esa banda.
local function PublicoDe(jefe, banda, t)
  local g = FL.G()
  local mejor
  for _, p in pairs(g and g.rendimiento.pub or {}) do
    if p.jefe == jefe and (not banda or not p.banda or p.banda == "" or FL.MismaBanda(p.banda, banda)) then
      if t then
        if math.abs((p.t or 0) - t) < 12 * 3600 and (not mejor or math.abs(p.t - t) < math.abs(mejor.t - t)) then mejor = p end
      elseif not mejor or (p.t or 0) > (mejor.t or 0) then mejor = p end
    end
  end
  return mejor
end

-- Menciones de un jefe para pintar: lista de { clave, titulo, icono, quien = { hasta 3 claves }, detalle } o nil.
function FL.MencionesDe(jefe, banda, t)
  local p = PublicoDe(jefe, banda, t)
  if not p then return nil end
  local r = {}
  if p.menc then
    local por = {}
    for _, x in ipairs(p.menc) do por[x.clave] = x end
    for _, clave in ipairs(FL.MENCIONES_ORDEN) do
      local x = por[clave]
      local v = x and Vestir(clave, x.quien, x.det)
      if v then r[#r + 1] = v end
    end
  else
    -- resumen de una versión anterior: solo trae podios, cortes y disipaciones
    local dps, heal, tank, cortes, limpia = {}, {}, {}, {}, {}
    for _, f in ipairs(p.filas or {}) do
      if f.puesto then
        local l = f.papel == "heal" and heal or (f.papel == "tank" and tank or dps)
        l[#l + 1] = { f.clave, -f.puesto }
      end
      if f.i then cortes[#cortes + 1] = { f.clave, f.i } end
      if f.di then limpia[#limpia + 1] = { f.clave, f.di } end
    end
    local function P(clave, l, cupo, conDet)
      local q, v = Primeros(l, cupo)
      local x = Vestir(clave, q, conDet and v or nil)
      if x then r[#r + 1] = x end
    end
    P("dano", dps, 3); P("sanacion", heal, Cupo(#heal)); P("muralla", tank, 1)
    P("cortes", cortes, 3, true); P("limpieza", limpia, 3, true)
  end
  if #r == 0 then return nil end
  return r, p
end

-- Menciones de la noche: el mejor de la noche (lo manda quien midió), y del libro, que es igual para todos:
-- quién se quedó en reserva esa noche y quién lleva más semanas seguidas viniendo.
function FL.MencionesNoche(banda, t)
  local g = FL.G()
  if not g then return nil end
  t = t or time()
  local r = {}
  local ultimo
  for _, p in pairs(g.rendimiento.pub or {}) do
    if p.general and #p.general > 0 and math.abs((p.t or 0) - t) < 12 * 3600 and (not banda or not p.banda or p.banda == "" or FL.MismaBanda(p.banda, banda)) then
      if not ultimo or p.t > ultimo.t then ultimo = p end
    end
  end
  if ultimo then r[#r + 1] = Vestir("general", ultimo.general) end
  local c = FL.Calcular()
  local reserva, visto, semanas = {}, {}, {}
  for _, e in ipairs(c.lista or {}) do
    if e.k == "ep" and not c.anuladas[e.id] and e.b and (not banda or FL.MismaBanda(e.b, banda)) then
      local sem = FL.Semana(e.t)
      for _, p in ipairs(e.p or {}) do
        if e.r == "reserva" then
          if math.abs(e.t - t) < 12 * 3600 and not visto[p] then visto[p] = true; reserva[#reserva + 1] = p end
        end
        semanas[p] = semanas[p] or {}
        semanas[p][sem] = true
      end
    end
  end
  table.sort(reserva)
  while #reserva > 3 do table.remove(reserva) end
  local v = Vestir("companero", reserva)
  if v then r[#r + 1] = v end
  -- racha: semanas seguidas con banda hasta la de t (una semana = 7 días de reinicio a reinicio)
  local actual = FL.Semana(t)
  local rachas, hubo = {}, {}
  for _, s in pairs(semanas) do for sem in pairs(s) do hubo[sem] = true end end
  for p, s in pairs(semanas) do
    if s[actual] then
      local n, sem = 0, actual
      local primera = sem
      for x in pairs(hubo) do if x < primera then primera = x end end
      -- una semana sin banda de nadie no rompe la racha (ni la alarga)
      while sem >= primera and (s[sem] or not hubo[sem]) do
        if s[sem] then n = n + 1 end
        sem = sem - 1
      end
      if n >= 3 then rachas[#rachas + 1] = { p, n } end
    end
  end
  local q, n = Primeros(rachas, 3)
  -- solo los que comparten la racha más larga
  local top = {}
  table.sort(rachas, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
  for _, x in ipairs(rachas) do if x[2] == n and #top < 3 then top[#top + 1] = x[1] end end
  v = Vestir("constante", top, n)
  if v then r[#r + 1] = v end
  if #r == 0 then return nil end
  return r
end

-- Tras «Empezar de cero»: fuera los combates y las menciones guardados antes del corte (son de las pruebas).
-- Lo llama FL.Calcular cuando ve un corte nuevo; por eso recibe el corte y no vuelve a calcular.
function FL.LimpiarRendimiento(corte)
  local g = FL.G()
  if not g or not g.rendimiento or not corte or corte <= 0 or g.rendimiento.corte == corte then return end
  for _, t in ipairs({ g.rendimiento.enc or {}, g.rendimiento.pub or {} }) do
    for k, x in pairs(t) do if (x.t or 0) < corte then t[k] = nil end end
  end
  g.rendimiento.corte = corte
end
