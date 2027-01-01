-- Oathbound: roster de raid. Quién cuenta para la raid de 20, quién va de reserva, los dos grupos de 10 y qué falta.
-- Las decisiones (plaza, papel, segunda función, grupo) son apuntes del libro tipo "plaza"; la plantilla objetivo son reglas.
-- De quien no tiene el addon el juego solo da clase y nivel: su papel lo pone un oficial (o se deduce si su clase solo hace daño).

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L

FL.NIVEL_RAID = 60
FL.PLAZAS_ORDEN = { "fijo", "reserva", "prueba", "fuera" }
FL.PLAZA_NOMBRE = { fijo = L["Fijo"], reserva = L["Reserva"], prueba = L["A prueba"], fuera = L["No cuenta"] }
FL.PLAZA_COLOR = { fijo = "ff66d19e", reserva = "ffffc44d", prueba = "ffd08cff", fuera = "ffb4bdc9" }
FL.PAPELES = { "tank", "heal", "dps" }
FL.PAPEL_PLURAL = { tank = L["Tanques"], heal = L["Sanadores"], dps = L["Daño"] }
FL.PLANTILLA = { ["20"] = { tank = "r20t", heal = "r20h", dps = "r20d", reserva = "r20b" }, ["10"] = { tank = "r10t", heal = "r10h", dps = "r10d" } }
FL.PLANTILLA_ORDEN = { "r20t", "r20h", "r20d", "r20b", "r10t", "r10h", "r10d", "rIlvl" }
FL.PLANTILLA_NOMBRE = { r20t = L["Raid de 20: tanques"], r20h = L["Raid de 20: sanadores"], r20d = L["Raid de 20: daño"], r20b = L["Raid de 20: reserva"],
  r10t = L["Grupo de 10: tanques"], r10h = L["Grupo de 10: sanadores"], r10d = L["Grupo de 10: daño"], rIlvl = L["Nivel de objeto mínimo"] }

local LETRA = { tank = "t", heal = "h", dps = "d" }
local DE_LETRA = { t = "tank", h = "heal", d = "dps" }
local SOLO_DPS = { HUNTER = true, MAGE = true, ROGUE = true, WARLOCK = true }
FL.PUEDE_PAPEL = {
  WARRIOR = { tank = true, dps = true }, PALADIN = { tank = true, heal = true, dps = true }, DRUID = { tank = true, heal = true, dps = true },
  PRIEST = { heal = true, dps = true }, SHAMAN = { heal = true, dps = true },
  HUNTER = { dps = true }, MAGE = { dps = true }, ROGUE = { dps = true }, WARLOCK = { dps = true },
}
local NOMBRE_CLASE = { WARRIOR = L["Guerrero"], PALADIN = L["Paladín"], DRUID = L["Druida"], PRIEST = L["Sacerdote"], SHAMAN = L["Chamán"],
  HUNTER = L["Cazador"], MAGE = L["Mago"], ROGUE = L["Pícaro"], WARLOCK = L["Brujo"] }
function FL.NombreClase(c) return NOMBRE_CLASE[c or ""] or c or "?" end

-- Lo que una raid quiere tener cubierto y qué clases lo dan (basta una de ellas).
FL.COBERTURA = {
  { L["Don salvaje y Renacer"], { "DRUID" } },
  { L["Entereza y Espíritu"], { "PRIEST" } },
  { L["Tótems: Fuerza y Viento"], { "SHAMAN" } },
  { L["Bendiciones y sentencias"], { "PALADIN" } },
  { L["Luminosidad Arcana"], { "MAGE" } },
  { L["Maldiciones e invocación"], { "WARLOCK" } },
  { L["Grito de batalla y Hender"], { "WARRIOR" } },
  { L["Quitar maldiciones"], { "DRUID", "MAGE" } },
  { L["Quitar venenos"], { "DRUID", "SHAMAN", "PALADIN" } },
  { L["Disipar magia"], { "PRIEST", "PALADIN" } },
}

-------------------------------------------------------------------------------
-- Decisiones: plaza de cada uno. Los clics seguidos se juntan en un solo apunte (3 s después del último).
-------------------------------------------------------------------------------
local borrador, reglasBorrador = {}, {}
local temporizador = 0

local function LeerGrupo(o)
  -- "A", "Bt" (grupo B, de tanque en la de 10) o solo "t": papel en la de 10 de quien aún no tiene grupo
  local g, l = tostring(o or ""):match("^([AB]?)([thd]?)$")
  return g ~= "" and g or nil, l and DE_LETRA[l]
end

function FL.PlazaDe(clave)
  if borrador[clave] then return borrador[clave] end
  local e = FL.Calcular().plazas[clave]
  if not e then return {} end
  local g, pg = LeerGrupo(e.o)
  return { plaza = FL.PLAZA_NOMBRE[e.z or ""] and e.z or nil, papel = LETRA[e.r or ""] and e.r or nil, segundo = LETRA[e.s or ""] and e.s or nil, grupo = g, papelGrupo = pg }
end

function FL.Plantilla(k)
  if reglasBorrador[k] ~= nil then return reglasBorrador[k] end
  return math.floor(tonumber(FL.Reglas()[k]) or FL.REGLAS_BASE[k] or 0)
end

function FL.RosterGuardar()
  temporizador = temporizador + 1
  local b, r = borrador, reglasBorrador
  borrador, reglasBorrador = {}, {}
  local claves = {}
  for clave in pairs(b) do claves[#claves + 1] = clave end
  table.sort(claves)
  local err
  for _, clave in ipairs(claves) do
    local n, a = b[clave], FL.PlazaDe(clave)
    if n.plaza ~= a.plaza or n.papel ~= a.papel or n.segundo ~= a.segundo or n.grupo ~= a.grupo or n.papelGrupo ~= a.papelGrupo then
      local ok, e = FL.Apuntar({ k = "plaza", p = { clave }, z = n.plaza, r = n.papel, s = n.segundo, o = (n.grupo or n.papelGrupo) and ((n.grupo or "") .. (LETRA[n.papelGrupo or ""] or "")) or nil })
      if not ok then err = e end
    end
  end
  local c, hay = {}, false
  for k, v in pairs(r) do if v ~= FL.Plantilla(k) then c[k] = v; hay = true end end
  if hay then
    local ok, e = FL.Apuntar({ k = "reglas", c = c, m = L["Plantilla de raid"] })
    if not ok then err = e end
  end
  if err then FL.Nota(err, true) end
end

local function Programar()
  temporizador = temporizador + 1
  local mio = temporizador
  C_Timer.After(3, function() if mio == temporizador then FL.RosterGuardar(); FL.Refrescar() end end)
  FL.Refrescar()
end

-- cambios = { plaza = "fijo", papel = "tank", ... }; el valor false borra el campo.
function FL.RosterCambiar(clave, cambios)
  if not FL.EsOficial() then return nil, L["Solo los oficiales y administradores pueden apuntar."] end
  local n = {}
  for k, v in pairs(FL.PlazaDe(clave)) do n[k] = v end
  for k, v in pairs(cambios) do n[k] = v or nil end
  if n.plaza == "fuera" then n.grupo = nil end
  if n.segundo == n.papel then n.segundo = nil end
  -- El papel «En 10», una vez elegido, se guarda aunque coincida con el de la de 20: así no cambia si luego cambia ese.
  borrador[clave] = n
  Programar()
  return true
end

function FL.PlantillaCambiar(k, v)
  if not FL.EsAdmin() then return nil, L["Solo un administrador cambia las reglas."] end
  reglasBorrador[k] = math.max(0, math.min(k == "rIlvl" and 100 or 40, v))
  Programar()
  return true
end

FL.Evento("PLAYER_LOGOUT", function() if next(borrador) or next(reglasBorrador) then pcall(FL.RosterGuardar) end end)

-------------------------------------------------------------------------------
-- La gente
-------------------------------------------------------------------------------
local function Puede(clase, papel) local p = FL.PUEDE_PAPEL[clase or ""]; return not p or p[papel] == true end
-- Un druida Feral puede ser tanque o daño y los talentos no lo dicen: lo confirma un oficial.
local function EsFeral(clase, f)
  local a = clase == "DRUID" and f.papel == "dps" and FL.ArbolPrincipal(f)
  return a and a.nombre and a.nombre:lower():find("feral") ~= nil
end
local function Persona(clave, clase, nivel, conectado, g, min)
  g = g or FL.G()
  local f = g and g.fichas[clave]
  local d = FL.PlazaDe(clave)
  local x = { clave = clave, clase = clase or (f and f.clase), nivel = nivel or (f and f.nivel) or 0, conectado = conectado,
    plaza = d.plaza, segundo = d.segundo, grupo = d.grupo, papelGrupo = d.papelGrupo, ilvl = f and f.ilvl, conFicha = f ~= nil }
  if d.papel then x.papel, x.fuente = d.papel, "oficial"
  elseif f and f.papel and f.arboles and #f.arboles > 0 and Puede(x.clase, f.papel) and not EsFeral(x.clase, f) then x.papel, x.fuente = f.papel, "ficha"
  elseif SOLO_DPS[x.clase or ""] then x.papel, x.fuente = "dps", "clase" end
  x.nivelOk = x.nivel >= FL.NIVEL_RAID
  min = min or FL.Plantilla("rIlvl")
  x.equipoBajo = min > 0 and x.ilvl ~= nil and x.ilvl < min
  x.listo = x.nivelOk and not x.equipoBajo
  return x
end

local PropuestaGrupos
function FL.RosterGente()
  local l, guardados = {}, false
  local g, min = FL.G(), FL.Plantilla("rIlvl")
  for clave, m in pairs(FL.roster) do
    local x = Persona(clave, m.clase, m.nivel, m.conectado, g, min)
    if x.grupo then guardados = true end
    l[#l + 1] = x
  end
  -- mientras nadie haya fijado los grupos de 10, se enseña el reparto que propondría el addon
  if not guardados then
    local destino = PropuestaGrupos(l)
    for _, x in ipairs(l) do
      local d = destino[x.clave]
      if d then x.grupo = d[1]; x.papelGrupo = d[2] ~= x.papel and d[2] or nil; x.propuesto = true end
    end
  end
  return l, not guardados
end

-- La banda o el grupo en el que estoy ahora, tal como la ve el juego (también quien no es de la hermandad).
local PAPEL_JUEGO = { TANK = "tank", HEALER = "heal", DAMAGER = "dps" }
function FL.RosterBandaActual()
  local l, unidades = {}, {}
  local enRaid = IsInRaid()
  if enRaid then for i = 1, GetNumGroupMembers() do unidades[i] = "raid" .. i end
  elseif IsInGroup and IsInGroup() then
    unidades[1] = "player"
    for i = 1, GetNumGroupMembers() - 1 do unidades[#unidades + 1] = "party" .. i end
  end
  for i, u in ipairs(unidades) do
    local clave = FL.ClaveUnidad(u)
    if not clave and enRaid then local n = GetRaidRosterInfo(i); clave = n and FL.Clave(n) end
    if clave then
      local m = FL.roster[clave]
      local _, clase = UnitClass(u)
      local nivel = UnitLevel(u)
      if not nivel or nivel <= 0 then nivel = m and m.nivel end
      local x = Persona(clave, m and m.clase or clase, nivel, true)
      local a = PAPEL_JUEGO[UnitGroupRolesAssigned and UnitGroupRolesAssigned(u) or ""]
      -- el papel que marca el juego solo vale si un oficial no ha dicho otro: lo que decide el oficial manda
      if a and Puede(x.clase, a) and x.fuente ~= "oficial" then x.papel, x.fuente = a, "juego" end
      x.invitado = m == nil
      l[#l + 1] = x
    end
  end
  return l, enRaid and "raid" or (#unidades > 0 and "grupo" or nil)
end

-- Para cuántos se está formando la banda actual: la mazmorra en la que estoy, la banda del calendario de ahora o, si no, los que hay.
local function TamanoAhora(n, tipo)
  if tipo == "grupo" and n <= 5 then return "5" end
  local _, clase, _, _, max = GetInstanceInfo()
  max = clase == "raid" and tonumber(max) or nil
  -- dentro de una banda del addon manda su tamaño (Barrow Deeps es de 10 aunque el juego diga otra cosa)
  local _, banda = FL.BandaActual()
  if banda and banda.tam then max = banda.tam end
  if not max or max <= 0 then
    for _, ev in ipairs(FL.EventosProximos()) do
      local falta = (ev.cuando or 0) - time()
      if not max and falta < 3 * 3600 and falta > -6 * 3600 then max = ev.plazas end
    end
  end
  max = math.max(max or 0, n)
  return max <= 10 and "10" or (max <= 20 and "20" or nil)
end
local PLANTILLA_5 = { tank = 1, heal = 1, dps = 3 }

local PESO = { fijo = 1, reserva = 2, prueba = 3, fuera = 5 }
local function PesoPlaza(x) return PESO[x.plaza or ""] or 4 end
local function Mejor(a, b)
  if PesoPlaza(a) ~= PesoPlaza(b) then return PesoPlaza(a) < PesoPlaza(b) end
  if a.listo ~= b.listo then return a.listo end
  if a.nivel ~= b.nivel then return a.nivel > b.nivel end
  if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) > (b.ilvl or 0) end
  return a.clave < b.clave
end

-------------------------------------------------------------------------------
-- Análisis de un ámbito: "20", "A", "B", "evento" o "ahora"
-------------------------------------------------------------------------------
FL.AMBITOS = { { "20", L["Raid de 20"] }, { "A", L["Grupo A (10)"] }, { "B", L["Grupo B (10)"] }, { "evento", L["Próxima banda"] }, { "ahora", L["Banda actual"] } }

function FL.AnalizarRoster(ambito, idEvento)
  local R = { ambito = ambito, por = {}, sinPapel = {}, subiendo = {}, candidatos = {}, fuera = {}, dentro = {}, avisos = {}, clases = {} }
  local gente, tam = nil, "20"
  if ambito == "ahora" then
    local tipo
    gente, tipo = FL.RosterBandaActual()
    tam = TamanoAhora(#gente, tipo)
    if #gente == 0 then R.vacio = L["No estás en ningún grupo. Cuando formes la banda verás aquí quién hay, qué papel falta y qué fijos no han entrado."]; R.sinGrupo = true end
  elseif ambito == "evento" then
    gente = {}
    local eventos = FL.EventosProximos()
    R.eventos = eventos
    local ev = eventos[1]
    for i, x in ipairs(eventos) do if x.id == idEvento then ev = x; R.indice = i end end
    R.indice = R.indice or 1
    R.evento = ev
    R.enReserva, R.noVan = {}, {}
    if not ev then R.vacio = L["No hay ninguna banda en el Calendario. Crea una y aquí verás quién se apunta y qué papel falta."]
    else
      tam = (ev.plazas or 0) <= 10 and "10" or ((ev.plazas or 0) <= 20 and "20" or nil)
      for _, d in ipairs({ { ev.si, gente }, { ev.reserva, R.enReserva }, { ev.no, R.noVan } }) do
        for _, i in ipairs(d[1]) do
          local m = FL.roster[i.clave]
          table.insert(d[2], Persona(i.clave, m and m.clase, m and m.nivel, m and m.conectado))
        end
      end
      if #gente == 0 then R.vacio = L["Todavía no se ha apuntado nadie."] end
    end
  else
    gente, R.propuesta = FL.RosterGente()
    if ambito ~= "20" then tam = "10" end
  end
  R.tam = tam
  table.sort(gente, Mejor)
  for _, p in ipairs(FL.PAPELES) do
    R.por[p] = { papel = p, fijos = {}, reserva = {}, prueba = {}, objetivo = tam == "5" and PLANTILLA_5[p] or (tam and FL.Plantilla(FL.PLANTILLA[tam][p])) or nil }
  end
  R.reserva = 0
  R.objetivoReserva = ambito == "20" and FL.Plantilla("r20b") or nil
  for _, x in ipairs(gente) do
    local grupo = ambito == "A" or ambito == "B"
    local papel = (grupo or tam == "10") and x.papelGrupo or x.papel   -- en las de 10 manda el papel que tenga para la de 10
    if grupo and x.grupo ~= ambito then
      -- no es de este grupo: se ofrece si ya tiene plaza y aún no tiene grupo
      if not x.grupo and (x.plaza == "fijo" or x.plaza == "reserva") then R.candidatos[#R.candidatos + 1] = x end
    elseif ambito == "20" and x.plaza == "fuera" then R.fuera[#R.fuera + 1] = x
    elseif ambito == "20" and not x.plaza then
      if not x.nivelOk then R.subiendo[#R.subiendo + 1] = x
      elseif not papel then R.sinPapel[#R.sinPapel + 1] = x
      else R.candidatos[#R.candidatos + 1] = x end
    elseif not papel then R.sinPapel[#R.sinPapel + 1] = x; R.dentro[#R.dentro + 1] = x
    else
      local P = R.por[papel]
      x.papelAqui = papel
      local d = (ambito == "20" and (x.plaza == "reserva" and P.reserva or (x.plaza == "prueba" and P.prueba))) or P.fijos
      d[#d + 1] = x
      if d == P.reserva then R.reserva = R.reserva + 1 end
      R.dentro[#R.dentro + 1] = x
    end
  end
  for _, x in ipairs(R.dentro) do
    if x.plaza ~= "prueba" or ambito ~= "20" then R.clases[x.clase or "?"] = (R.clases[x.clase or "?"] or 0) + 1 end
  end
  R.fijos, R.objetivo, R.falta, R.noListos = 0, tam and 0 or nil, 0, {}
  for _, p in ipairs(FL.PAPELES) do
    local P = R.por[p]
    R.fijos = R.fijos + #P.fijos
    P.listos = 0
    for _, x in ipairs(P.fijos) do if x.listo then P.listos = P.listos + 1 else R.noListos[#R.noListos + 1] = x end end
    for _, x in ipairs(P.reserva) do if not x.listo then R.noListos[#R.noListos + 1] = x end end
    if P.objetivo then
      P.falta = math.max(0, P.objetivo - #P.fijos); P.sobra = math.max(0, #P.fijos - P.objetivo)
      R.objetivo = R.objetivo + P.objetivo; R.falta = R.falta + P.falta
    end
  end
  -- cobertura
  R.cobertura = {}
  for _, c in ipairs(FL.COBERTURA) do
    local n = 0
    for _, cl in ipairs(c[2]) do n = n + (R.clases[cl] or 0) end
    R.cobertura[#R.cobertura + 1] = { texto = c[1], clases = c[2], n = n }
  end
  -- avisos
  local function Aviso(t) R.avisos[#R.avisos + 1] = t end
  if #R.noListos > 0 then
    local bajos = 0
    for _, x in ipairs(R.noListos) do if not x.nivelOk then bajos = bajos + 1 end end
    if bajos > 0 then Aviso((L["Con plaza y sin llegar al %d: %d"]):format(FL.NIVEL_RAID, bajos)) end
    if #R.noListos > bajos then Aviso((L["Con equipo por debajo del mínimo: %d"]):format(#R.noListos - bajos)) end
  end
  if ambito == "20" then
    if #R.sinPapel > 0 then Aviso((L["Sin papel confirmado: %d"]):format(#R.sinPapel)) end
    if R.reserva > 0 and #R.por.tank.reserva == 0 then Aviso(L["La reserva no tiene tanque"]) end
    if R.reserva > 0 and #R.por.heal.reserva == 0 then Aviso(L["La reserva no tiene sanador"]) end
    -- ¿salen dos grupos de 10? cuentan fijos y reserva, con su segunda función
    if R.fijos + R.reserva > 0 then
      for _, p in ipairs({ "tank", "heal" }) do
        local n = #R.por[p].fijos + #R.por[p].reserva
        for _, x in ipairs(R.dentro) do if x.segundo == p and x.papel ~= p and (x.plaza == "fijo" or x.plaza == "reserva") then n = n + 1 end end
        local quiere = 2 * FL.Plantilla(FL.PLANTILLA["10"][p])
        if n < quiere then
          Aviso((p == "tank" and L["Para dos raids de 10: %d de %d tanques"] or L["Para dos raids de 10: %d de %d sanadores"]):format(n, quiere))
        end
      end
    end
  elseif #R.sinPapel > 0 then Aviso((L["Sin papel confirmado: %d"]):format(#R.sinPapel)) end
  if ambito == "ahora" or ambito == "evento" then
    -- fijos del roster que no están
    local esta = {}
    for _, l in ipairs({ gente, R.enReserva or {}, R.noVan or {} }) do for _, x in ipairs(l) do esta[x.clave] = true end end
    R.ausentes = {}
    for _, x in ipairs(FL.RosterGente()) do if x.plaza == "fijo" and not esta[x.clave] then R.ausentes[#R.ausentes + 1] = x end end
    table.sort(R.ausentes, function(a, b)
      if (a.conectado and true or false) ~= (b.conectado and true or false) then return a.conectado and true or false end
      return Mejor(a, b)
    end)
    if R.tam == "5" then R.ausentes = {} end
    if #gente > 0 and #R.ausentes > 0 then Aviso((ambito == "ahora" and L["Fijos que no están: %d"] or L["Fijos sin apuntar: %d"]):format(#R.ausentes)) end
  end
  return R
end

-------------------------------------------------------------------------------
-- Propuestas automáticas (quedan como decisiones normales: se cambian con el ratón)
-------------------------------------------------------------------------------
-- Rellena los huecos de fijos y reserva con quien ya es 60, tiene papel conocido y nadie ha decidido todavía.
function FL.RosterProponer()
  if not FL.EsOficial() then return nil, L["Solo los oficiales y administradores pueden apuntar."] end
  local R = FL.AnalizarRoster("20")
  local n, huecosReserva = 0, math.max(0, R.objetivoReserva - R.reserva)
  local sobran = {}
  for _, x in ipairs(R.candidatos) do
    if x.listo then
      local P = R.por[x.papel]
      if P.falta > 0 then P.falta = P.falta - 1; FL.RosterCambiar(x.clave, { plaza = "fijo" }); n = n + 1
      else sobran[#sobran + 1] = x end
    end
  end
  -- reserva: primero un tanque y un sanador si no hay, luego por orden
  local function Reservar(cond)
    for i, x in ipairs(sobran) do
      if huecosReserva > 0 and cond(x) then
        table.remove(sobran, i); huecosReserva = huecosReserva - 1
        FL.RosterCambiar(x.clave, { plaza = "reserva" }); n = n + 1
        return true
      end
    end
  end
  if #R.por.tank.reserva == 0 then Reservar(function(x) return x.papel == "tank" end) end
  if #R.por.heal.reserva == 0 then Reservar(function(x) return x.papel == "heal" end) end
  while Reservar(function() return true end) do end
  return n
end

-- Reparto en dos grupos de 10 de fijos y reserva (también los que aún suben: son un plan, y salen avisados).
-- Si no hay gente para dos grupos enteros se completa primero el A con los más preparados; si la hay, se equilibran clases y papeles.
PropuestaGrupos = function(gente)
  local libres = {}
  for _, x in ipairs(gente) do if (x.plaza == "fijo" or x.plaza == "reserva") and x.papel then libres[#libres + 1] = x end end
  table.sort(libres, function(a, b)
    if a.listo ~= b.listo then return a.listo end
    return Mejor(a, b)
  end)
  local G = { A = { n = 0, clases = {} }, B = { n = 0, clases = {} } }
  local total = 0
  for _, p in ipairs(FL.PAPELES) do
    local n = FL.Plantilla(FL.PLANTILLA["10"][p])
    G.A[p], G.B[p] = n, n; total = total + n
  end
  local destino = {}
  local function Meter(x, g, papel)
    destino[x.clave] = { g, papel }
    G[g][papel] = G[g][papel] - 1; G[g].n = G[g].n + 1
    G[g].clases[x.clase or "?"] = (G[g].clases[x.clase or "?"] or 0) + 1
  end
  local function Equilibrar(x, papel)
    local a, b = G.A, G.B
    if a[papel] <= 0 and b[papel] <= 0 then return nil end
    if a[papel] <= 0 then return "B" elseif b[papel] <= 0 then return "A" end
    if papel ~= "dps" and a[papel] ~= b[papel] then return a[papel] > b[papel] and "A" or "B" end
    local ca, cb = a.clases[x.clase or "?"] or 0, b.clases[x.clase or "?"] or 0
    if ca ~= cb then return ca < cb and "A" or "B" end
    return a.n <= b.n and "A" or "B"
  end
  local function Pasada(Elegir)
    for _, papel in ipairs(FL.PAPELES) do
      for paso = 1, 2 do   -- 1: su papel principal; 2: quien puede cubrirlo de segunda función
        for _, x in ipairs(libres) do
          -- p10: el papel que un oficial le ha dado para la de 10 (si no, el de la raid de 20)
          local p10 = FL.PlazaDe(x.clave).papelGrupo or x.papel
          if not destino[x.clave] and ((paso == 1 and p10 == papel) or (paso == 2 and (x.segundo == papel or x.papel == papel))) then
            local g = Elegir(x, papel)
            if g then Meter(x, g, papel) end
          end
        end
      end
    end
  end
  if #libres >= 2 * total then Pasada(Equilibrar)
  else
    for _, g in ipairs({ "A", "B" }) do Pasada(function(_, papel) return G[g][papel] > 0 and g or nil end) end
  end
  return destino, G.A.n, G.B.n
end

-- Fija el reparto (cada uno queda con su grupo; luego se cambia con el ratón).
function FL.RosterRepartir()
  if not FL.EsOficial() then return nil, L["Solo los oficiales y administradores pueden apuntar."] end
  local gente = FL.RosterGente()
  local destino, a, b = PropuestaGrupos(gente)
  if a + b == 0 then return nil, L["Primero da plaza de fijo o reserva en «Raid de 20»."] end
  for _, x in ipairs(gente) do
    local d = destino[x.clave]
    if d then FL.RosterCambiar(x.clave, { grupo = d[1], papelGrupo = (d[2] ~= x.papel or FL.PlazaDe(x.clave).papelGrupo == d[2]) and d[2] or false })
    elseif FL.PlazaDe(x.clave).grupo then FL.RosterCambiar(x.clave, { grupo = false }) end
  end
  return a, b
end

-- Texto de reclutamiento con lo que falta de verdad en la raid de 20. R: ese análisis, si ya está hecho.
function FL.RosterAnuncio(R)
  R = R or FL.AnalizarRoster("20")
  local l, clases = {}, {}
  local uno = { tank = L["%d tanque"], heal = L["%d sanador"], dps = L["%d de daño"] }
  local varios = { tank = L["%d tanques"], heal = L["%d sanadores"], dps = L["%d de daño"] }
  for _, p in ipairs(FL.PAPELES) do
    local n = R.por[p].falta
    if n > 0 then l[#l + 1] = (n == 1 and uno or varios)[p]:format(n) end
  end
  for _, c in ipairs({ "SHAMAN", "DRUID", "PRIEST", "PALADIN", "WARRIOR", "WARLOCK", "MAGE" }) do
    if not R.clases[c] then clases[#clases + 1] = FL.NombreClase(c):lower() end
  end
  if #l == 0 then return nil end
  local t = (L["<%s> busca gente para raids de 10 y 20: %s."]):format(FL.ClaveGremio() or "?", table.concat(l, ", "))
  if #clases > 0 and #clases < 7 then t = t .. (L[" Sobre todo: %s."]):format(table.concat(clases, ", ")) end
  return t
end

for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED" }) do
  FL.Evento(ev, function() if FL.vistaRoster and FL.vistaRoster.marco and FL.vistaRoster.marco:IsVisible() then FL.Refrescar(0.5) end end)
end

-------------------------------------------------------------------------------
-- Rotación (vista de prueba, solo administradores): a quién le tocaría descansar. No cambia inscripciones, reserva
-- ni puntos, y no avisa a nadie. Regla: descansa quien más raids lleva jugadas desde su último descanso, comparando
-- solo con los de su papel; en un empate, dados. Cada banda lleva su cuenta.
-- Estado de una persona: n (jugadas desde el último descanso), ult (n.º de la raid de su último descanso, -1 = nunca),
-- tarde (llegó tarde en su última raid jugada), falla (falló sin avisar; dura hasta que descanse).
-------------------------------------------------------------------------------
-- apuntados: claves con «Voy» de UN papel antes del cierre. dado: clave -> tirada (la más baja descansa).
function FL.RotacionDescansan(apuntados, plazas, est, dado, saltados)
  local exceso = math.max(0, #apuntados - plazas)
  local salta = {}
  for _, k in ipairs(saltados or {}) do salta[k] = true end
  local o = {}
  for _, k in ipairs(apuntados) do if not salta[k] then o[#o + 1] = k end end
  table.sort(o, function(a, b)
    local x, y = est[a], est[b]
    if (x.falla and true or false) ~= (y.falla and true or false) then return x.falla and true or false end
    if x.n ~= y.n then return x.n > y.n end
    if (x.tarde and true or false) ~= (y.tarde and true or false) then return x.tarde and true or false end
    if x.ult ~= y.ult then return x.ult < y.ult end
    if dado[a] ~= dado[b] then return dado[a] < dado[b] end
    return a < b
  end)
  local d = {}
  for i = 1, math.min(exceso, #o) do d[i] = o[i] end
  return d, o
end

-- Después de la raid. Solo cambia a quien tiene algo que ver; el resto queda congelado.
-- t = { voluntarios, jugaron, tarde, falla, llamados_sin_venir } (listas de claves; jugaron nil = los apuntados que no descansan ni fallan)
function FL.RotacionCerrar(raid, apuntados, plazas, est, descanso, t)
  t = t or {}
  local function En(l) local s = {} for _, k in ipairs(l or {}) do s[k] = true end return s end
  local desc, falla, tarde, sinVenir = En(descanso), En(t.falla), En(t.tarde), En(t.llamados_sin_venir)
  local jugaron = t.jugaron
  if not jugaron then
    jugaron = {}
    for _, k in ipairs(apuntados) do if not desc[k] and not falla[k] then jugaron[#jugaron + 1] = k end end
  end
  local jugo = En(jugaron)
  local cubierto = #apuntados >= plazas
  for _, k in ipairs(jugaron) do est[k].n = est[k].n + 1; est[k].tarde = tarde[k] or false end
  for k in pairs(falla) do est[k].falla = true end
  local aCero = {}
  for _, k in ipairs(descanso or {}) do aCero[#aCero + 1] = k end
  if cubierto then for _, k in ipairs(t.voluntarios or {}) do aCero[#aCero + 1] = k end end
  for _, k in ipairs(aCero) do
    if not jugo[k] and not sinVenir[k] then est[k].n = 0; est[k].ult = raid; est[k].falla = false; est[k].tarde = false end
  end
end

-- Tirada fija por banda del calendario y persona: sale siempre la misma, así que volver a calcular no cambia el resultado
-- y todos los administradores ven lo mismo.
function FL.RotacionDado(idEvento, clave)
  local h = 7
  local s = tostring(idEvento) .. "|" .. tostring(clave)
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 1000003 end
  return h % 100 + 1
end

local CIERRE = 86400   -- la lista se cierra 24 h antes
local function EstadoEn(x, clave, hasta)      -- lo que tenía puesto en ese momento
  local l, z = x.ins[clave], nil
  if l then for _, e in ipairs(l) do if e.t <= hasta then z = e.z end end end
  return z
end

-- Todo lo que enseña la vista. Devuelve { bandas = { { nombre, tam, cupo = {tank,heal,dps}, raids = n, prox = { x, cierre, cerrada,
-- porClave = { [clave] = { estado, motivo } } } } }, gente = { { clave, papel = {[i]=papel}, plaza, asist, est = {[i]=estado} } } }
function FL.Rotacion()
  local c = FL.Calcular()
  -- bandas del calendario con sus inscripciones (se monta aquí, solo al mirar la tabla, para no guardarlo siempre en memoria)
  local calEv = {}
  for _, e in ipairs(c.lista) do
    if not c.anuladas[e.id] then
      if e.k == "evento" then
        local id = e.x or e.id
        local x = calEv[id]
        if not x then x = { ins = {} }; calEv[id] = x end
        x.l = e.l; x.cancelado = e.z == "cancelado" or nil
      elseif e.k == "inscr" then
        local x = e.x and calEv[e.x]
        local quien = e.p and e.p[1]
        if x and quien then
          local l = x.ins[quien]
          if not l then l = {}; x.ins[quien] = l end
          l[#l + 1] = e
        end
      end
    end
  end
  local gente, porClave = {}, {}
  for _, x in ipairs((FL.RosterGente())) do porClave[x.clave] = x end
  local R = { bandas = {}, gente = gente }
  local ahora = time()
  local usados = {}
  for bi, b in ipairs(FL.BANDAS or {}) do
    local diez = (b.tam or 20) <= 10
    local pl = FL.PLANTILLA[diez and "10" or "20"]
    local cupo = { tank = FL.Plantilla(pl.tank), heal = FL.Plantilla(pl.heal), dps = FL.Plantilla(pl.dps) }
    local function Papel(clave)
      local x = porClave[clave]
      if not x then return nil end
      return (diez and x.papelGrupo) or x.papel
    end
    local B = { nombre = b.nombre, tam = b.tam, cupo = cupo, raids = 0, est = {} }
    R.bandas[bi] = B
    local est = B.est
    local function E(k) local e = est[k]; if not e then e = { n = 0, ult = -1, tarde = false, falla = false }; est[k] = e end return e end
    -- noches pasadas de esta banda, por orden: quién estuvo dentro (EP de jefe, o «jugaron» en las bandas a dados)
    local noches, orden = {}, {}
    for _, e in ipairs(c.lista) do
      if e.b == b.nombre and not c.anuladas[e.id] and ((e.k == "ep" and e.r ~= "reserva" and (e.j or e.r == "puntual")) or e.k == "jugaron") then
        local clave = FL.Noche(e.t, e.b)
        local N = noches[clave]
        if not N then N = { t = e.t, ev = {}, dentro = {}, puntual = nil }; noches[clave] = N; orden[#orden + 1] = N end
        if e.x then N.ev[e.x] = true end
        if e.k == "ep" and e.r == "puntual" then
          N.puntual = N.puntual or {}
          for _, p in ipairs(e.p or {}) do N.puntual[p] = true end
        else
          for _, p in ipairs(e.p or {}) do N.dentro[p] = true end
        end
      end
    end
    for _, N in ipairs(orden) do
      if next(N.dentro) then
        B.raids = B.raids + 1
        local n = B.raids
        local x      -- la banda del calendario de esa noche
        for id in pairs(N.ev) do
          local y = calEv[id]
          if y and not y.cancelado and y.l and (not x or y.l < x.l) then x = y; x.idRota = id end
        end
        local hecho = {}
        for _, p in ipairs(FL.PAPELES) do
          local plazas = cupo[p] or 0
          local rota = not (p == "tank" and not diez)
          local ap, vol, jugaron, tarde = {}, {}, {}, {}
          for k in pairs(N.dentro) do
            if Papel(k) == p then
              E(k); hecho[k] = true; usados[k] = true
              jugaron[#jugaron + 1] = k
              if N.puntual and not N.puntual[k] then tarde[#tarde + 1] = k end
            end
          end
          if x then
            for k in pairs(x.ins) do
              if Papel(k) == p then
                local z, alFinal = EstadoEn(x, k, x.l - CIERRE), EstadoEn(x, k, x.l)
                if z == "si" and alFinal == "si" then ap[#ap + 1] = k; E(k); usados[k] = true
                elseif z == "reserva" and alFinal == "reserva" then vol[#vol + 1] = k; E(k) end
              end
            end
          end
          table.sort(ap)
          local dado = {}
          for _, k in ipairs(ap) do dado[k] = FL.RotacionDado(x.idRota, k) end
          local desc, o = FL.RotacionDescansan(ap, plazas, est, dado)
          local cubierto = #jugaron >= plazas
          -- de los apuntados que no estuvieron: descansaron tantos como sobraban, por el orden de la regla; si además el
          -- papel salió sin cubrir, los demás fallaron sin avisar
          local descanso, falla, fuera = {}, {}, 0
          for _, k in ipairs(o) do
            if not N.dentro[k] then
              fuera = fuera + 1
              if rota and (fuera <= #desc or cubierto) then descanso[#descanso + 1] = k
              elseif not cubierto then falla[#falla + 1] = k end
            end
          end
          FL.RotacionCerrar(n, ap, plazas, est, descanso, { voluntarios = rota and vol or nil, jugaron = jugaron, tarde = tarde, falla = falla })
        end
        for k in pairs(N.dentro) do      -- gente sin papel conocido: también jugó
          if not hecho[k] then local e = E(k); e.n = e.n + 1; e.tarde = (N.puntual ~= nil and not N.puntual[k]) or false; usados[k] = true end
        end
      end
    end
    -- la próxima banda del calendario: quién descansaría
    local prox
    for _, x in ipairs(FL.EventosProximos(false, true)) do if x.banda == b.nombre and (x.cuando or 0) > ahora - 3600 then prox = x break end end
    if prox then
      local cierre = prox.cuando - CIERRE
      local cerrada = ahora >= cierre
      local cx = calEv[prox.id]
      local P = { x = prox, cierre = cierre, cerrada = cerrada, porClave = {}, sobra = {} }
      B.prox = P
      local porPapel = { tank = {}, heal = {}, dps = {} }
      for clave, ins in pairs(prox.inscritos or {}) do
        if FL.EnHermandad(clave) then
          usados[clave] = true
          local z = (ins.porOficial and ins.estado == "si") and "oficial" or ins.estado
          local antes = cx and EstadoEn(cx, clave, cierre)
          if z == "si" then
            local p = Papel(clave)
            if cerrada and antes ~= "si" then P.porClave[clave] = { estado = "tarde", motivo = L["Se apuntó con la lista cerrada: entra si queda hueco."] }
            elseif not p then P.porClave[clave] = { estado = "sinpapel", motivo = L["Sin papel conocido: dáselo en el Roster."] }
            else local l = porPapel[p]; l[#l + 1] = clave end
          elseif z == "oficial" then P.porClave[clave] = { estado = "reserva", motivo = L["Un oficial la deja en reserva en esta banda."] }
          elseif z == "reserva" then P.porClave[clave] = { estado = "reserva", motivo = L["Se ofrece a descansar."] }
          elseif z == "no" then P.porClave[clave] = { estado = "no", motivo = L["Ha avisado de que no va."] } end
        end
      end
      for _, p in ipairs(FL.PAPELES) do
        local l = porPapel[p]
        table.sort(l)
        local dado = {}
        for _, k in ipairs(l) do E(k); dado[k] = FL.RotacionDado(prox.id, k) end
        local plazas = cupo[p] or 0
        P.sobra[p] = math.max(0, #l - plazas)
        if p == "tank" and not diez then
          for _, k in ipairs(l) do P.porClave[k] = { estado = "juega", motivo = L["Los tanques no rotan en esta banda."] } end
        else
          local desc, o = FL.RotacionDescansan(l, plazas, est, dado)
          local toca = {}
          for _, k in ipairs(desc) do toca[k] = true end
          local ultimo, primero = desc[#desc], o[#desc + 1]      -- el último que descansa y el primero que juega
          -- qué es lo que separa a k de la raya: se compara con el primero que juega (si descansa) o con el último que descansa (si juega)
          local function Criterio(k, otro)
            local x, y = est[k], est[otro]
            if (x.falla and true or false) ~= (y.falla and true or false) then return "falla" end
            if x.n ~= y.n then return "n" end
            if (x.tarde and true or false) ~= (y.tarde and true or false) then return "tarde" end
            if x.ult ~= y.ult then return "ult" end
            return "dado"
          end
          for _, k in ipairs(l) do
            local e = est[k]
            local m, porDado
            if #desc == 0 then m = L["Hay plaza para todos los de su papel."]
            elseif toca[k] then
              local cr = primero and Criterio(k, primero) or "n"
              if e.falla then m = L["Falló sin avisar la última vez."]
              elseif cr == "n" then m = (L["Jugadas desde su último descanso: %d, más que los que juegan."]):format(e.n)
              elseif cr == "tarde" then m = (L["Empate a %d: llegó tarde en su última raid."]):format(e.n)
              elseif cr == "ult" then m = (L["Empate a %d: su último descanso es el más antiguo."]):format(e.n)
              else porDado = true; m = (L["Empate a %d: dados. Sacó %d, la tirada más baja."]):format(e.n, dado[k]) end
            else
              local cr = Criterio(k, ultimo)
              if cr == "falla" then m = L["Descansa antes quien falló sin avisar."]
              elseif cr == "n" then m = (L["Jugadas desde su último descanso: %d, menos que quien descansa."]):format(e.n)
              elseif cr == "tarde" then m = (L["Empate a %d: fue puntual en su última raid."]):format(e.n)
              elseif cr == "ult" then m = (L["Empate a %d: descansó hace menos."]):format(e.n)
              else porDado = true; m = (L["Empate a %d: dados. Sacó %d."]):format(e.n, dado[k]) end
            end
            P.porClave[k] = { estado = toca[k] and "descansa" or "juega", motivo = m, dado = porDado and dado[k] or nil }
          end
        end
      end
    end
  end
  -- filas: quien tiene plaza en el roster, ha jugado, o está apuntado a algo
  for clave, x in pairs(porClave) do
    if usados[clave] or x.plaza == "fijo" or x.plaza == "reserva" or x.plaza == "prueba" then
      local j = FL.Jugador(clave)
      gente[#gente + 1] = { clave = clave, papel = x.papel, papelGrupo = x.papelGrupo, plaza = x.plaza, asist = j and j.asist, nNoches = j and j.nNoches or 0, faltas = j and j.faltas or 0 }
    end
  end
  local ORD = { tank = 1, heal = 2, dps = 3 }
  table.sort(gente, function(a, b)
    local x, y = ORD[a.papel or ""] or 4, ORD[b.papel or ""] or 4
    if x ~= y then return x < y end
    return a.clave < b.clave
  end)
  return R
end

-------------------------------------------------------------------------------
-- Reserva a mano (solo administradores): quién estuvo en reserva en cada raid reciente, cuánto sería un 10 % de esa
-- noche y si ya se le ha dado. El addon no da nada solo: lo decide quien mira la lista.
-------------------------------------------------------------------------------
local RESERVA_DIAS, RESERVA_PCT = 60, 10
FL.RESERVA_PCT = RESERVA_PCT
function FL.ReservaRaids()
  local c = FL.Calcular()
  local desde = time() - RESERVA_DIAS * 86400
  local ev, orden = {}, {}
  for _, e in ipairs(c.lista) do
    if not c.anuladas[e.id] then
      if e.k == "evento" then
        local id = e.x or e.id
        local x = ev[id]
        if not x then x = { id = id, ins = {}, tarde = {}, dentro = {}, ep = {}, dado = {}, con = {}, jefes = 0 }; ev[id] = x; orden[#orden + 1] = x end
        x.l = e.l; x.banda = e.b; x.plazas = e.v; x.cancelado = e.z == "cancelado" or nil
      elseif e.k == "inscr" then
        local x = e.x and ev[e.x]
        local quien = e.p and e.p[1]
        if x and quien and x.l then
          if e.t <= x.l then x.ins[quien] = e.z      -- lo que tenía puesto al empezar
          elseif e.t <= x.l + 6 * 3600 then x.tarde[quien] = { z = e.z, t = e.t } end      -- se apuntó o cambió con la raid en marcha
        end
      elseif e.k == "conect" and e.x and ev[e.x] and e.n then
        local x = ev[e.x]
        if not x.con[e.n] then      -- un apunte por jefe: el primero
          x.con[e.n] = true; x.jefes = x.jefes + 1
          x.vistos = x.vistos or {}
          for _, p in ipairs(e.p or {}) do x.vistos[p] = (x.vistos[p] or 0) + 1 end
        end
      elseif e.k == "ep" and e.r == "reserva" and not e.x and e.n and ev[e.n] then      -- dada a mano desde esta lista
        local x = ev[e.n]
        for _, p in ipairs(e.p or {}) do x.dado[p] = (x.dado[p] or 0) + (tonumber(e.v) or 0) end
      elseif (e.k == "ep" or e.k == "jugaron") and e.x and ev[e.x] then
        local x = ev[e.x]
        for _, p in ipairs(e.p or {}) do
          if e.k == "jugaron" then x.dentro[p] = true
          elseif e.r == "reserva" then x.dado[p] = (x.dado[p] or 0) + (tonumber(e.v) or 0)
          else
            x.ep[p] = (x.ep[p] or 0) + (tonumber(e.v) or 0)
            if e.j then x.dentro[p] = true end
          end
        end
      end
    end
  end
  local l = {}
  for _, x in ipairs(orden) do
    if not x.cancelado and x.l and x.l >= desde and x.l <= time() and next(x.dentro) then
      local noche = 0
      for _, v in pairs(x.ep) do if v > noche then noche = v end end
      local R = { id = x.id, banda = x.banda, cuando = x.l, dados = noche <= 0, sugerido = math.floor(noche * RESERVA_PCT / 100 + 0.5), gente = {},
        jefes = x.jefes > 0 and x.jefes or nil }      -- sin apuntes de conexión (raids de antes): «sin datos», no 0
      local nDentro = 0
      for _ in pairs(x.dentro) do nDentro = nDentro + 1 end
      R.llena = (tonumber(x.plazas) or 0) > 0 and nDentro >= x.plazas
      local puesto = {}
      for clave, z in pairs(x.ins) do
        if (z == "reserva" or z == "si") and not x.dentro[clave] and FL.EnHermandad(clave) then
          puesto[clave] = true
          R.gente[#R.gente + 1] = { clave = clave, como = z, dado = x.dado[clave], vistos = R.jefes and (x.vistos and x.vistos[clave] or 0) or nil }
        end
      end
      for clave, d in pairs(x.tarde) do      -- no tenía «Voy» ni «Reserva» al empezar y se apuntó con la raid en marcha
        if not puesto[clave] and (d.z == "reserva" or d.z == "si") and not x.dentro[clave] and FL.EnHermandad(clave) then
          R.gente[#R.gente + 1] = { clave = clave, como = d.z, tarde = d.t - x.l, dado = x.dado[clave], vistos = R.jefes and (x.vistos and x.vistos[clave] or 0) or nil }
        end
      end
      local function peso(g) return (g.tarde and 2 or 0) + (g.como == "reserva" and 0 or 1) end
      table.sort(R.gente, function(a, b) if peso(a) ~= peso(b) then return peso(a) < peso(b) end return a.clave < b.clave end)
      if #R.gente > 0 then l[#l + 1] = R end
    end
  end
  table.sort(l, function(a, b) return a.cuando > b.cuando end)
  return l
end

function FL.DarReserva(idEvento, clave)
  if not FL.EsAdmin() then return nil, L["Solo un administrador da los puntos de reserva."] end
  for _, R in ipairs(FL.ReservaRaids()) do
    if R.id == idEvento then
      if R.dados or R.sugerido <= 0 then return nil, L["Raid a dados: no hay EP que dar."] end
      for _, g in ipairs(R.gente) do
        if g.clave == clave then
          if g.dado then return nil, L["Ya se le dieron los puntos de reserva de esa raid."] end
          return FL.Apuntar({ k = "ep", p = { clave }, v = R.sugerido, m = (L["Reserva: %s"]):format(R.banda .. " " .. FL.Fecha(R.cuando, true)), b = R.banda, n = R.id, r = "reserva" })   -- la raid va en n y no en x: con x, el libro toma el segundo apunte de reserva de una raid por repetido
        end
      end
    end
  end
  return nil, L["Apunte incompleto."]
end
