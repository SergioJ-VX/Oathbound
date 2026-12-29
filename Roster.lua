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
  if n.papelGrupo and n.papelGrupo == n.papel then n.papelGrupo = nil end   -- igual que en la de 20: no hace falta guardarlo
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
      if a and Puede(x.clase, a) then x.papel, x.fuente = a, "juego" end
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
    if d then FL.RosterCambiar(x.clave, { grupo = d[1], papelGrupo = d[2] ~= x.papel and d[2] or false })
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
