-- Oathbound: índice del botín de las bandas y lista de deseos de cada jugador.

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L

local indice      -- itemID -> { banda, jefe, nombre, ranuraTexto, calidad }
local porJefe     -- nombre de jefe -> { banda, jefe }

local function Indexar()
  if indice then return end
  if FL.PonerRanuraSet then FL.PonerRanuraSet() end
  indice, porJefe = {}, {}
  for _, b in ipairs(FL.BANDAS or {}) do
    for _, j in ipairs(b.jefes) do
      porJefe[j.nombre] = { banda = b, jefe = j }
      porJefe[FL.NombreSimple(j.nombre)] = porJefe[j.nombre]
      for _, o in ipairs(j.objetos) do
        if not indice[o[1]] then
          indice[o[1]] = { banda = b.nombre, jefe = j.nombre, nombre = o[2], ranuraTexto = o[3], calidad = o[4] }
        end
      end
    end
    for _, o in ipairs(b.basura or {}) do
      if not indice[o[1]] then
        indice[o[1]] = { banda = b.nombre, jefe = L["Trash de la banda"], nombre = o[2], ranuraTexto = o[3], calidad = o[4] }
      end
    end
  end
end

-- Piezas de set («Corrupted Gloves of the Warden»...): en los datos vienen sin ranura porque son fichas que se
-- canjean. Se les pone la de la pieza que dan, para que se puedan pedir y cuesten lo que su ranura.
-- Los «Shard» y demás objetos sin ranura se quedan como están.
local RANURA_SET = { Gloves = "Hands", Leggings = "Legs", Pauldrons = "Shoulder", Chestguard = "Chest", Boots = "Feet", Helm = "Head" }
local setHecho = false
local function PonerRanuraSet()
  if setHecho or not FL.BANDAS then return end
  setHecho = true
  local function Mira(lista)
    for _, o in ipairs(lista or {}) do
      if (o[3] or "") == "" then
        local pieza = (o[2] or ""):match("^Corrupted (%a+) of the ")
        if pieza and RANURA_SET[pieza] then o[3] = RANURA_SET[pieza] .. ", Set" end
      end
    end
  end
  for _, b in ipairs(FL.BANDAS) do
    for _, j in ipairs(b.jefes) do Mira(j.objetos) end
    Mira(b.basura)
  end
end
FL.PonerRanuraSet = PonerRanuraSet

function FL.ObjetoBanda(id)
  PonerRanuraSet()
  Indexar()
  return indice[id]
end

-- Al abrir la ventana se le van pidiendo al juego, poco a poco y fuera de combate, los objetos de banda que aún no
-- tiene: así nombres, iconos y precios ya están cuando se llega a Botín, en vez de ir apareciendo fila a fila.
local precarga
function FL.PrecargarObjetos()
  if precarga or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  local ids = {}
  for _, b in ipairs(FL.BANDAS) do for _, j in ipairs(b.jefes) do for _, o in ipairs(j.objetos) do ids[#ids + 1] = o[1] end end end
  local i, vuelta = 0, 1
  local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  -- dos vueltas: en la primera se piden los que faltan; en la segunda se anota el nombre y el nivel de los que ya han
  -- llegado (solo eso: nada de tablas por objeto, para no gastar memoria en lo que no se mira)
  precarga = C_Timer.NewTicker(0.25, function()
    if (InCombatLockdown and InCombatLockdown()) or not FL.db then return end
    local pedidos, vistos = 0, 0
    while i < #ids and pedidos < 8 and vistos < 60 do
      i = i + 1; vistos = vistos + 1
      local nombre, _, _, ilvl = Info(ids[i])
      if not nombre then
        if vuelta == 1 then pcall(C_Item.RequestLoadItemDataByID, ids[i]); pedidos = pedidos + 1 end
      else FL.RecordarObjeto(ids[i], nombre, ilvl) end
    end
    if i >= #ids then
      if vuelta == 1 then vuelta, i = 2, 0 else precarga:Cancel() end
    end
  end)
end

-- ¿Este objeto sale solo en una banda que va a dados (la de 10)? Entonces no cuesta puntos.
function FL.ObjetoADados(id)
  local o = id and FL.ObjetoBanda(id)
  return o ~= nil and FL.BandaADados ~= nil and FL.BandaADados(o.banda) == true
end
function FL.ObjetoSinPuntos(id)
  local o = id and FL.ObjetoBanda(id)
  return o ~= nil and FL.BandaSinPuntos(o.banda) == true
end
function FL.ObjetoEnEnsayo(id)
  local o = id and FL.ObjetoBanda(id)
  return o ~= nil and FL.BandaEnEnsayo(o.banda) == true
end

function FL.JefeConocido(nombre)
  Indexar()
  return nombre and (porJefe[nombre] or porJefe[FL.NombreSimple(nombre)]) or nil
end

-------------------------------------------------------------------------------
-- El mismo jefe y la misma banda se llaman distinto según el idioma del cliente («The Wild King», «El Rey Salvaje») y a
-- veces según el juego y el diario («Priestess of the Eclipse» es Anara Chillwind). En el libro va siempre el nombre del
-- diario, que se saca del número de encuentro y de mapa, iguales en todos los idiomas. Los otros nombres (inglés y
-- español) sirven para leer apuntes y bloqueos escritos con ellos. Datos: DungeonEncounter y Map del juego (1.60.1.71619).
-------------------------------------------------------------------------------
FL.ENCUENTROS = {
  [3337] = { "Bandalar", "Bandalar, Summit Guardian", "Bandalar, Guardián de la Cima", "Bandalar, guardián de la cima" },
  [3338] = { "Old Gloomlurker", "Viejo Acechapenumbras", "Antiguo acechador penumbroso" },
  [3339] = { "Time-Lost Battalion", "Batallón Tiempo Perdido", "Batallón Perdido en el Tiempo" },
  [3340] = { "Sylvestris Dusksong", "Sylvestris and Stormwraith", "Sylvestris y Tormentánima", "Sylvestris y Tempestánima" },
  [3341] = { "Anara Chillwind", "Priestess of the Eclipse", "Sacerdotisa del Eclipse" },
  [3342] = { "Elder Minderel", "The Restoration of Ala'ro", "El renacer de Ala'ro", "La restauración de Ala'ro" },
  [3343] = { "Tracker Stillwind", "Rastreador Ventoleve" },
  [3344] = { "Ancient of Decay", "Anciano de la Descomposición", "Anciano de la descomposición" },
  [3345] = { "Gharalis the Abyssal", "Gharalis el Abisal", "Gharalis, el Abisal" },
  [3346] = { "Kathris the Haunted", "Kathris el Embrujado", "Kathris, la Atormentada" },
  [3347] = { "Council of Thorns", "Consejo de las Espinas", "Consejo de Espinas" },
  [3348] = { "Nythus the Dreambound", "Nythus el Vinculasueño", "Nythus, el Atasueños" },
  [3349] = { "The Wild King", "El Rey Salvaje" },
  [3483] = { "Well of Sorrow", "Pozo de lamentos", "Pozo de lamento" },
  [3484] = { "Amethrax" },
  [3485] = { "Ravus and Darlissa", "Torment of the Sayaad", "Tormento de los sayaad", "Tormento del sayaad" },
  [3486] = { "Elder Tangleclaw", "Anciano Garranudo", "Anciano Zarpanudo" },
  [3487] = { "Del'lynar Songwood", "Del'lynar Melomadera", "Del'lynar Xilocanto" },
  [3488] = { "Umbrinoth" },
  [3489] = { "Khalith the Dreadspinner", "Khalith la Tejepavor", "Khalith, la Hiladora de pavor" },
  [3490] = { "Sonya Darkhallow", "Sonya Sombrasanto", "Sonya Santoscuro" },
  [3491] = { "Chillhowl", "Aullido Gélido", "Aullahelada" },
  [1084] = { "Onyxia" },
}
FL.MAPAS_BANDA = {
  [3052] = { "Barrow Deeps", "The Barrow Deeps", "Cavernas del Túmulo", "Las Cavernas del Túmulo" },
  [2981] = { "Hyjal Summit", "Cima Hyjal", "La Cima Hyjal" },
  [249] = { "Onyxia's Lair", "Guarida de Onyxia" },
}
local simples, alias = {}, nil   -- son siempre los mismos pocos nombres: cada uno se simplifica una vez
function FL.NombreSimple(s)
  s = tostring(s or "")
  local r = simples[s]
  if r then return r end
  if not alias then
    alias = {}
    for _, t in ipairs({ FL.ENCUENTROS, FL.MAPAS_BANDA }) do
      for _, l in pairs(t) do
        local bueno = l[1]:lower():gsub("[^%w]", "")
        for i = 2, #l do alias[(l[i]:lower():gsub("[^%w]", ""))] = bueno end
      end
    end
  end
  r = s:lower():gsub("[^%w]", "")
  r = alias[r] or r
  if r == "" then r = s:lower() end   -- alfabetos sin letras latinas: el nombre tal cual
  simples[s] = r
  return r
end
function FL.MismoNombre(a, b) return a ~= nil and b ~= nil and (a == b or FL.NombreSimple(a) == FL.NombreSimple(b)) end

-- Nombre del diario para un jefe, por su número de encuentro o por cualquiera de sus nombres.
function FL.NombreJefe(id, nombre)
  if FL.Secreto(id) then id = nil end
  local l = id and FL.ENCUENTROS[id]
  if l then return l[1] end
  local jc = FL.JefeConocido(nombre)
  if jc then return jc.jefe.nombre end
  return nombre
end

-- GetInstanceInfo con el nombre del diario si es una de nuestras bandas: nombre, tipo, plazas.
function FL.Instancia()
  local nombre, tipo, _, _, plazas, _, _, mapa = GetInstanceInfo()
  local l = mapa and FL.MAPAS_BANDA[mapa]
  return l and l[1] or nombre, tipo, tonumber(plazas)
end


-- ¿Se puede pedir? Los patrones, recetas y objetos de misión no entran en el reparto por puntos.
function FL.EsEquipo(o)
  local r = o[3] or ""
  return r ~= "" and not r:find("^Recipe") and not r:find("^Mount") and not r:find("Quest") and not r:find("^Reagent")
end

-------------------------------------------------------------------------------
-- Botín de un jefe agrupado por tipo de armadura o de arma (pestaña Botín).
-- Devuelve filas: { cabecera = true, texto = "Malla" } seguidas de sus objetos, en el orden de FL.GRUPOS_BOTIN.
-------------------------------------------------------------------------------
local ORDEN_RANURA = { Head = 1, Shoulder = 2, Chest = 3, Back = 4, Wrist = 5, Hands = 6, Waist = 7, Legs = 8, Feet = 9,
  Neck = 10, Finger = 11, Trinket = 12, ["Main Hand"] = 1, ["One-Hand"] = 2, ["Off Hand"] = 3, ["Two-Hand"] = 4, Ranged = 5, Thrown = 6 }
local GRUPO_ARMA = {
  Sword = "espadas", Axe = "hachas", Mace = "mazas", Dagger = "dagas", ["Fist Weapon"] = "punos", Polearm = "armasAsta", Staff = "bastones",
  Bow = "distancia", Crossbow = "distancia", Gun = "distancia", Wand = "varitas", Shield = "escudos", Totem = "reliquias", Idol = "reliquias", Libram = "reliquias",
}
FL.GRUPOS_BOTIN = {
  { "set", L["Piezas de set"] }, { "tela", L["Tela"] }, { "cuero", L["Cuero"] }, { "malla", L["Malla"] }, { "placas", L["Placas"] },
  { "espadas", L["Espadas"] }, { "hachas", L["Hachas"] }, { "mazas", L["Mazas"] }, { "dagas", L["Dagas"] }, { "punos", L["Armas de puño"] },
  { "armasAsta", L["Armas de asta"] }, { "bastones", L["Bastones"] }, { "distancia", L["Arcos, ballestas y armas de fuego"], L["A distancia"] }, { "arrojadizas", L["Arrojadizas"] },
  { "varitas", L["Varitas"] }, { "escudos", L["Escudos"] }, { "sostenidos", L["Sostenidos en la mano izquierda"], L["Mano izquierda"] }, { "reliquias", L["Reliquias"] },
  { "joyas", L["Anillos, collares y abalorios"], L["Joyas"] }, { "capas", L["Capas"] }, { "recetas", L["Recetas"] }, { "otros", L["Otros"] },
}
-- Ranura y tipo salen de los datos en inglés; en cliente español se traducen palabra a palabra.
local RANURA_ES = {
  Head = "Cabeza", Shoulder = "Hombros", Chest = "Pecho", Back = "Espalda", Wrist = "Muñecas", Hands = "Manos", Waist = "Cintura", Legs = "Piernas", Feet = "Pies",
  Neck = "Cuello", Finger = "Dedo", Trinket = "Abalorio", ["Main Hand"] = "Mano derecha", ["One-Hand"] = "Una mano", ["Off Hand"] = "Mano izquierda", ["Two-Hand"] = "Dos manos",
  Ranged = "A distancia", Thrown = "Arrojadiza", ["Held In Off-hand"] = "Mano izquierda", Shirt = "Camisa", Tabard = "Tabardo",
  Set = "Pieza de set", Cloth = "Tela", Leather = "Cuero", Mail = "Malla", Plate = "Placas", Sword = "Espada", Axe = "Hacha", Mace = "Maza", Dagger = "Daga", ["Fist Weapon"] = "Arma de puño",
  Polearm = "Arma de asta", Staff = "Bastón", Bow = "Arco", Crossbow = "Ballesta", Gun = "Arma de fuego", Wand = "Varita", Shield = "Escudo", Totem = "Tótem", Idol = "Ídolo",
  Libram = "Libram", Relic = "Reliquia", Recipe = "Receta", Mount = "Montura", Quest = "Misión", Reagent = "Componente", Miscellaneous = "Varios", Consumable = "Consumible",
}
function FL.RanuraTexto(txt)
  if not txt or txt == "" then return txt end
  if FL.IDIOMA ~= "esES" and FL.IDIOMA ~= "esMX" then return txt end
  return (txt:gsub("[^,]+", function(w)
    local ini, k = w:match("^(%s*)(.-)%s*$")
    return RANURA_ES[k] and (ini .. RANURA_ES[k]) or w
  end))
end

function FL.GrupoBotin(o)
  local r = o[3] or ""
  local ranura, tipo = r:match("^([^,]+),%s*(.+)$")
  ranura = ranura or r
  if r:find("^Recipe") then return "recetas" end
  if tipo == "Set" then return "set" end
  if tipo == "Cloth" then return "tela" elseif tipo == "Leather" then return "cuero" elseif tipo == "Mail" then return "malla" elseif tipo == "Plate" then return "placas" end
  if tipo and GRUPO_ARMA[tipo] then return GRUPO_ARMA[tipo] end
  if ranura == "Thrown" then return "arrojadizas" end
  if ranura == "Held In Off-hand" then return "sostenidos" end
  if ranura == "Back" then return "capas" end
  if ranura == "Neck" or ranura == "Finger" or ranura == "Trinket" then return "joyas" end
  return "otros"
end
function FL.AgruparBotin(objetos)
  local por = {}
  for i, o in ipairs(objetos or {}) do
    local g = FL.GrupoBotin(o)
    por[g] = por[g] or {}
    por[g][#por[g] + 1] = { o = o, i = i }
  end
  local filas = {}
  for _, g in ipairs(FL.GRUPOS_BOTIN) do
    local l = por[g[1]]
    if l then
      table.sort(l, function(a, b)
        local ra = ORDEN_RANURA[(a.o[3] or ""):match("^([^,]+)") or ""] or 99
        local rb = ORDEN_RANURA[(b.o[3] or ""):match("^([^,]+)") or ""] or 99
        if ra ~= rb then return ra < rb end
        return a.i < b.i
      end)
      filas[#filas + 1] = { cabecera = true, texto = g[2], n = #l }
      for _, e in ipairs(l) do filas[#filas + 1] = e.o end
    end
  end
  return filas
end

-------------------------------------------------------------------------------
-- Lista de deseos (por personaje), ordenada: 1 = lo que más quieres.
-- Cada deseo: { r = "ms" | "os", n = orden }. Viaja dentro de la ficha, así todos ven quién quiere qué y en qué puesto.
-------------------------------------------------------------------------------
function FL.MisDeseos()
  local yo = FL.Yo()
  local d = FL.db.deseos[yo] or {}
  FL.db.deseos[yo] = d
  for id, v in pairs(d) do if type(v) ~= "table" then d[id] = { r = v, n = 99 } end end
  return d
end

function FL.DeseosOrdenados(d)
  local l = {}
  for id, v in pairs(d or {}) do l[#l + 1] = { id = id, r = v.r, n = v.n or 99 } end
  table.sort(l, function(a, b) if a.n ~= b.n then return a.n < b.n end return a.id < b.id end)
  return l
end

local function Renumerar(d)
  for i, x in ipairs(FL.DeseosOrdenados(d)) do d[x.id].n = i end
end

local function Cambio()
  if FL.ProgramarFicha then FL.ProgramarFicha(5) end
  if FL.Refrescar then FL.Refrescar() end
end

-- La lista está siempre abierta (desde la 0.3.11): se marcan objetos de cualquier banda y se quitan con un clic.
-- Los puntos no impiden marcar: el plan dice hasta qué objeto te llegan (alcanza), y eso es lo que ven todos.

-- Cuántos objetos te pagan tus puntos: los primeros de tu lista mientras tu prioridad siga por encima del corte (mínimo 1).
function FL.CuposDeseo()
  local plan = FL.PlanDeseos()
  local n = 0
  for _, x in ipairs(plan) do if x.alcanza then n = n + 1 end end
  return n, plan
end

-- valor: "ms", "os" o nil (quitar). Lo nuevo va al final de la lista. Devuelve ok, error.
-- Cuántos tengo de un objeto (bolsas, banco y puesto), y lo quitado hace poco de la lista.
local function Cuantos(id)
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not f then return nil end
  local ok, n = pcall(f, id, true)
  return ok and tonumber(n) or nil
end

local function Quitados()
  local db = FL.db
  if not db then return {} end
  db.quitados = db.quitados or {}
  local yo = FL.Yo()
  db.quitados[yo] = db.quitados[yo] or {}
  return db.quitados[yo]
end

local function NombreDe(id)
  local n = GetItemInfo and GetItemInfo(id)
  if n then return n end
  local o = FL.ObjetoBanda and FL.ObjetoBanda(id)
  return (o and (o.nombre or o[2])) or ("#" .. tostring(id))
end

function FL.PonerDeseo(id, valor)
  local d = FL.MisDeseos()
  if valor and not d[id] then
    local o = FL.ObjetoBanda(id)
    if not o then return false, L["Ese objeto no es de ninguna banda conocida."] end
    local tengo = Cuantos(id)
    d[id] = { r = valor, n = 1000, tengo = (tengo and tengo > 0) and tengo or nil }   -- si ya tienes uno, es que quieres otro
  elseif valor then
    d[id].r = valor
  else
    d[id] = nil
  end
  Renumerar(d)
  Cambio()
  return true
end

-- Lo que ya es tuyo sale solo de tu lista, llegue como llegue: apunte de GP, dados, despojo, intercambio o un
-- token canjeado por su pieza. Se mira lo que hay en bolsas, banco y puesto (GetItemCount), solo para los pocos
-- objetos de la lista, con un respiro de 2 s tras cada cambio de bolsas y nunca en combate.
--   · Si lo apuntas teniéndolo ya (quieres el segundo anillo), se recuerda cuántos tenías (d.tengo) y solo se
--     quita cuando tengas uno más.
--   · Lo quitado se recuerda 2 h (el plazo de intercambio): si lo cedes a otro, vuelve a tu lista.
local function Quitar(d, id, aviso)
  local v = d[id]
  if not v then return end
  Quitados()[id] = { r = v.r, n = v.n, t = time() }
  d[id] = nil
  if aviso then FL.Msg((L["%s ya es tuyo: lo quito de tu lista de deseos."]):format(NombreDe(id))) end
end

function FL.QuitarRecibido(e)
  if e and e.k == "gp" and e.i and e.p and e.p[1] == FL.Yo() then
    local d = FL.MisDeseos()
    if d[e.i] then Quitar(d, e.i); Renumerar(d); Cambio() end
  end
end

-- Repasa la lista contra lo que tengo. Barato: una consulta por objeto deseado.
function FL.RepasarDeseos()
  if not FL.db or (InCombatLockdown and InCombatLockdown()) then return end
  local d = FL.MisDeseos()
  local cambio
  for id, v in pairs(d) do
    local n = Cuantos(id)
    if n and n > (v.tengo or 0) then Quitar(d, id, true); cambio = true end
  end
  local q = Quitados()
  for id, x in pairs(q) do if time() - (x.t or 0) > 7200 then q[id] = nil end end
  if cambio then Renumerar(d); Cambio() end
end

local repasoPendiente
local function ProgramarRepaso(espera)
  if repasoPendiente or not FL.db or not FL.db.deseos then return end
  if not next(FL.db.deseos[FL.Yo()] or {}) then return end   -- lista vacía: nada que mirar
  repasoPendiente = true
  C_Timer.After(espera or 2, function() repasoPendiente = nil; pcall(FL.RepasarDeseos) end)
end
FL.Evento("BAG_UPDATE_DELAYED", function() ProgramarRepaso(2) end)
FL.Evento("PLAYER_EQUIPMENT_CHANGED", function() ProgramarRepaso(2) end)
FL.Evento("PLAYER_REGEN_ENABLED", function() ProgramarRepaso(3) end)
FL.Evento("PLAYER_ENTERING_WORLD", function() ProgramarRepaso(15) end)

-- Si cedo por intercambio algo que se me quitó de la lista hace menos de 2 h, vuelve a la lista.
local cedidos
FL.Evento("TRADE_ACCEPT_UPDATE", function()
  cedidos = {}
  if not GetTradePlayerItemLink then return end
  for i = 1, 6 do
    local enlace = GetTradePlayerItemLink(i)
    local id = enlace and tonumber(tostring(enlace):match("item:(%d+)"))
    if id then cedidos[#cedidos + 1] = id end
  end
end)
FL.Evento("UI_INFO_MESSAGE", function(_, texto)
  if not cedidos or texto ~= ERR_TRADE_COMPLETE then return end
  local q, d = Quitados(), FL.MisDeseos()
  local cambio
  for _, id in ipairs(cedidos) do
    local x = q[id]
    if x and time() - (x.t or 0) <= 7200 and not d[id] then
      d[id] = { r = x.r, n = x.n or 1000, tengo = math.max(0, (Cuantos(id) or 0)) }
      q[id] = nil; cambio = true
      FL.Msg((L["Has cedido %s: vuelve a tu lista de deseos."]):format(NombreDe(id)))
    end
  end
  cedidos = nil
  if cambio then Renumerar(d); Cambio() end
end)

function FL.MoverDeseo(id, paso)
  local d = FL.MisDeseos()
  if not d[id] then return end
  local l = FL.DeseosOrdenados(d)
  for i, x in ipairs(l) do
    if x.id == id then
      local j = i + paso
      if j >= 1 and j <= #l then l[i], l[j] = l[j], l[i] end
      break
    end
  end
  for i, x in ipairs(l) do d[x.id].n = i end
  Cambio()
end

-- Deseos de cualquiera (los míos de mi lista; los demás, de su ficha).
function FL.DeseosDe(clave)
  if clave == FL.Yo() then return FL.MisDeseos() end
  -- Otro personaje de esta misma cuenta: manda su lista guardada aquí, no su ficha, que puede ser vieja
  -- (p. ej. si vació la lista y no ha vuelto a entrar con él, o entró sin estar en la hermandad).
  local mia = FL.db and FL.db.deseos and rawget(FL.db.deseos, clave)
  if type(mia) == "table" then
    for id, v in pairs(mia) do if type(v) ~= "table" then mia[id] = { r = v, n = 99 } end end
    return mia
  end
  local g = FL.G()
  local f = g and g.fichas[clave]
  return f and f.deseos or {}
end

-- Prioridad "de corte": la mediana de la prioridad de quienes vienen a las bandas (o de la banda actual).
function FL.PrioridadCorte()
  local c = FL.Calcular()
  local l = {}
  local banda = IsInRaid() and FL.MiembrosBanda and FL.MiembrosBanda()
  if banda and #banda > 1 then
    for _, k in ipairs(banda) do l[#l + 1] = FL.Jugador(k).pr end
  else
    for _, j in ipairs(c.filas) do if (j.nNoches or 0) > 0 then l[#l + 1] = j.pr end end
  end
  if #l == 0 then return 0 end
  table.sort(l)
  return l[math.floor((#l + 1) / 2)]
end

-- Hasta dónde llegan tus puntos: recorre tu lista en orden sumando el GP de cada objeto.
-- Cada fila: { id, r, n, coste, prDespues, alcanza }. alcanza = tras llevártelo sigues por encima de la prioridad de corte.
function FL.PlanDeseos(clave)
  clave = clave or FL.Yo()
  local j = FL.Jugador(clave)
  local corte = FL.PrioridadCorte()
  local gp = j.gpTotal
  local plan = {}
  for _, x in ipairs(FL.DeseosOrdenados(FL.DeseosDe(clave))) do
    local info = FL.InfoObjeto(x.id)
    local coste = info and info.ilvl and FL.CosteGP(info.ilvl, info.ranura, x.r == "os")
    local aDados = FL.ObjetoADados(x.id)
    if aDados then coste = 0 end   -- lo de la banda de 10 se tira a dados: no gasta tus puntos
    local antes = gp > 0 and j.ep / gp or 0
    if coste then gp = gp + coste end
    local despues = gp > 0 and j.ep / gp or 0
    plan[#plan + 1] = { id = x.id, r = x.r, n = x.n, coste = coste, prAntes = antes, prDespues = despues, dados = aDados,
      alcanza = antes >= corte and j.prioridad }
  end
  return plan, corte, j
end

-- Quién quiere un objeto, ordenado como se repartiría. Devuelve lista y mi puesto.
FL.cuadro = {}    -- caché de un solo dibujo: FL.Mostrar la vacía antes de pintar
function FL.QuienLoQuiere(id)
  local cq = FL.cuadro.quieren
  if not cq then cq = {}; FL.cuadro.quieren = cq end
  if cq[id] then return cq[id][1], cq[id][2] end
  local g = FL.G()
  local l = {}
  if not g then return l end
  local yo = FL.Yo()
  local claves = {}
  for clave in pairs(g.fichas) do claves[clave] = true end
  claves[yo] = true
  for clave in pairs(claves) do
    -- quien ya no está en la hermandad no cuenta, aunque su ficha siga guardada
    local d = FL.EnHermandad(clave) and FL.DeseosDe(clave)[id]
    if d then l[#l + 1] = { clave = clave, resp = d.r, lista = d.n } end
  end
  FL.OrdenarCandidatos(l, FL.EsPiezaTanque(id))
  local mio
  for i, x in ipairs(l) do if x.clave == yo then mio = i end end
  cq[id] = { l, mio }
  return l, mio
end

-- Tooltip con TODOS los que quieren un objeto (las listas solo enseñan dos o tres nombres y «+N»).
-- Por puntos: en el orden en que se repartiría, con Principal o Segunda y su prioridad. A dados (banda de 10): sin
-- puestos ni prioridad, primero los de Principal. soloEstos = (opcional) tabla clave -> true, p. ej. los presentes.
function FL.TipQuienLoQuiere(marco, id, soloEstos)
  if not id then return false end
  local l = {}
  for _, x in ipairs(FL.QuienLoQuiere(id)) do if not soloEstos or soloEstos[x.clave] then l[#l + 1] = x end end
  if #l == 0 then return false end
  local aDados = FL.ObjetoADados(id) == true
  if aDados then
    local copia = {}
    for i, x in ipairs(l) do copia[i] = x end
    table.sort(copia, function(a, b)
      if (a.resp == "os") ~= (b.resp == "os") then return b.resp == "os" end
      return a.clave < b.clave
    end)
    l = copia
  end
  GameTooltip:SetOwner(marco, "ANCHOR_RIGHT")
  GameTooltip:AddLine((#l == 1 and L["Lo quiere 1"] or (L["Lo quieren %d"]):format(#l)) .. (soloEstos and L[" de la banda"] or "")
    .. (aDados and L[" · a dados"] or ""), 1, 1, 1)
  -- Lista por grupos (Tanques, Principal, Segunda). Por puntos: cada uno con su puesto y su prioridad; los que empatan
  -- van juntos bajo «Empate · a dados», sin puesto, porque entre ellos no hay orden hasta que tiran.
  local puesto, empate = {}, {}
  if not aDados then puesto, empate = FL.PuestosCandidatos(l) end
  local grupo
  for i, x in ipairs(l) do
    if i > 25 then GameTooltip:AddLine((L["+%d más"]):format(#l - 25), 0.75, 0.78, 0.82) break end
    local gr = aDados and (x.resp == "os" and 3 or 2) or x.grupo
    if gr ~= grupo then
      grupo = gr
      GameTooltip:AddLine(gr == 1 and L["Tanques"] or (gr == 3 and L["Segunda"] or L["Principal"]), 0.88, 0.71, 0.51)
    end
    if aDados then
      GameTooltip:AddLine("  " .. FL.Color(x.clave), 1, 1, 1)
    elseif empate[i] then
      if puesto[i] == i then GameTooltip:AddDoubleLine("  " .. L["Empate · a dados"], FL.Num(x.pr, 2), 1, 0.77, 0.30, 1, 0.77, 0.30) end
      GameTooltip:AddLine("      " .. FL.Color(x.clave), 1, 1, 1)
    else
      GameTooltip:AddDoubleLine("  " .. puesto[i] .. ". " .. FL.Color(x.clave), FL.Num(x.pr, 2), 1, 1, 1, 0.75, 0.78, 0.82)
    end
  end
  GameTooltip:Show()
  -- fondo opaco: el del juego deja ver el texto de la ventana que hay debajo (al esconderse, el juego lo repone)
  local marcoTip = rawget(GameTooltip, "NineSlice")
  if type(marcoTip) == "table" and type(marcoTip.SetCenterColor) == "function" then pcall(marcoTip.SetCenterColor, marcoTip, 0.05, 0.06, 0.08, 1) end
  return true
end

-- Qué te separa del primer objeto de tu lista que se reparte por puntos (lo de la banda de 10 va a dados: no sale).
-- Devuelve nil si no hay nada que decir, o { id, puesto, de, caso, quien, dif, semanas, falta }:
--   caso "primero"  vas el primero entre quienes lo quieren
--   caso "minimo"   aún no llegas al EP mínimo (falta = EP que faltan)
--   caso "tanque" / "principal"  quien va delante lo está por ser tanque o por pedirlo de principal, no por puntos
--   caso "dif"      quien va justo delante te saca «dif» de prioridad; «semanas» solo si se puede asegurar:
--                   yendo los dos a lo mismo (ganáis los mismos EP) le pasas porque llevas menos GP, y sin tocar el tope.
-- No promete puestos: los demás también ganan EP, así que solo se cuenta lo que no depende de que falten.
function FL.CercaDeseo()
  local plan, _, j = FL.PlanDeseos()
  local x, n
  for i, p in ipairs(plan) do if not p.dados then x, n = p, i break end end
  if not x then return nil end
  local l, mio = FL.QuienLoQuiere(x.id)
  if not mio then return nil end
  local yo = l[mio]
  local c = FL.Calcular()
  local miPR = x.prAntes or 0
  local miGP = miPR > 0 and j.ep / miPR or j.gpTotal
  local r = { id = x.id, de = #l }
  -- el puesto, igual que en la fila de la lista: quien hoy va detrás pero con más prioridad de la que tendrías al llegar
  local puesto = mio
  if n > 1 then
    for k = mio + 1, #l do if l[k].resp == yo.resp and (l[k].pr or 0) > miPR then puesto = puesto + 1 end end
  end
  r.puesto = puesto
  if puesto == 1 then r.caso = "primero"; return r end
  if not j.prioridad then
    r.caso = "minimo"; r.falta = math.max(1, math.ceil((c.reglas.minEP or 0) - (j.epBruto or j.ep or 0)))
    return r
  end
  -- quien va justo delante: de mi mismo grupo, el de prioridad más baja por encima de la mía
  local delante, otroGrupo
  for k, o in ipairs(l) do
    if o.clave ~= yo.clave then
      if o.grupo == yo.grupo and o.prioridad then
        local va = (o.pr or 0) > miPR or (k < mio and math.floor((o.pr or 0) * 100 + 0.5) == math.floor(miPR * 100 + 0.5))
        if va and (not delante or (o.pr or 0) < (delante.pr or 0)) then delante = o end
      elseif o.grupo < yo.grupo then otroGrupo = o end
    end
  end
  if not delante then
    if not otroGrupo then r.caso = "primero"; return r end
    r.quien = otroGrupo.clave
    r.caso = otroGrupo.grupo == 1 and "tanque" or "principal"
    return r
  end
  r.quien = delante.clave
  local dif = (delante.pr or 0) - miPR
  if math.floor((delante.pr or 0) * 100 + 0.5) == math.floor(miPR * 100 + 0.5) then
    r.caso = "dif"; r.dif = 0
    return r
  end
  r.caso, r.dif = "dif", dif
  -- ¿se puede asegurar algo? Se repiten las semanas que vienen yendo los dos a todo (los mismos EP para ambos, el
  -- decaimiento y el tope de las reglas): si aun así le pasas, es porque llevas menos GP, no porque él falte.
  local ref = c.refSemana or 0
  local su = FL.Jugador(delante.clave)
  if (su.gpTotal or 0) > miGP and ref > 0 then
    local f = 1 - (c.reglas.decay or 0) / 100
    local base = c.reglas.baseGP or 0
    local tope = c.topeEP or 0
    local e1, e2 = j.epBruto or j.ep or 0, su.epBruto or su.ep or 0
    local g1, g2 = miGP, su.gpTotal
    for sem = 1, 6 do
      e1, e2 = e1 * f + ref, e2 * f + ref
      g1, g2 = base + math.max(0, g1 - base) * f, base + math.max(0, g2 - base) * f
      local a1, a2 = e1, e2
      if tope > 0 then a1, a2 = math.min(a1, tope), math.min(a2, tope) end
      if g1 > 0 and g2 > 0 and math.floor(a1 / g1 * 100 + 0.5) > math.floor(a2 / g2 * 100 + 0.5) then r.semanas = sem break end
    end
  end
  return r
end

-- Lo mismo, en una frase para la portada.
function FL.TextoCercaDeseo()
  local r = FL.CercaDeseo()
  if not r then return nil end
  local nombre = FL.UI and FL.UI.NombreObjeto and FL.UI.NombreObjeto(r.id) or (FL.InfoObjeto(r.id) or {}).nombre or ("#" .. r.id)
  local q = r.quien and FL.Corto(r.quien) or ""
  local t
  if r.caso == "primero" then t = L["hoy sería para ti."]
  elseif r.caso == "minimo" then t = (L["te faltan %d EP para entrar en el reparto."]):format(r.falta)
  elseif r.caso == "tanque" then t = (L["%s va delante por ser tanque."]):format(q)
  elseif r.caso == "principal" then t = (L["%s va delante: lo pide de principal."]):format(q)
  elseif r.dif == 0 then t = (L["empatas con %s."]):format(q)
  elseif r.semanas then t = (r.semanas == 1 and L["yendo los dos igual, pasas a %s en 1 semana."] or L["yendo los dos igual, pasas a %s en %d semanas."]):format(q, r.semanas)
  else t = (L["%s te saca %s de prioridad."]):format(q, FL.Num(math.max(r.dif, 0.01), 2)) end
  return (L["%s: vas %d.º de %d, %s"]):format(nombre, r.puesto, r.de, t), r
end

PonerRanuraSet()   -- si los datos de bandas ya están cargados
