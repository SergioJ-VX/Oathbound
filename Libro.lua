-- Oathbound: el libro de apuntes EPGP.
-- Nada se edita ni se borra: un error se corrige con un apunte "anula" que dice por qué.
-- La clasificación, los roles y los tanques se calculan siempre desde el libro, así todos llegan a lo mismo.

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L

FL.TIPOS = { ep = true, gp = true, anula = true, reglas = true, rol = true, inicio = true, enlace = true, evento = true, inscr = true, plaza = true, jugaron = true, conect = true, sello = true, sitio = true }
-- «sitio»: un oficial deja en reserva, para UNA banda del calendario (x), a alguien que puso «Voy» (z = "reserva"),
-- o le devuelve su sitio (z = "libre"). No toca la inscripción de la persona ni su plaza del roster.
-- «sello»: un oficial deja constancia de cuándo le llegó de verdad una inscripción que traía una fecha atrasada
-- (x = id de la inscripción). Desde entonces esa inscripción cuenta con la hora del sello, no con la que decía.
-- «conect»: quién de los apuntados que no estaban dentro seguía conectado al morir un jefe (b, x = banda del
-- calendario, n = jefe, p = gente; p puede faltar). Solo se enseña al administrador en la lista de reserva.
-- «jugaron»: quién estuvo dentro de una banda a dados (b, x = banda del calendario, p = gente). No mueve puntos ni
-- asistencia: solo lo lee la vista de rotación. Las versiones anteriores lo guardan y lo pasan sin usarlo.
-- inicio = hermandad registrada; enlace = apunte antiguo (0.3.8-0.8.1) de informe externo, ya sin uso pero aceptado;
-- evento = banda en el calendario (b banda, l fecha y hora, v plazas, m nota, x id del evento si es cambio, z "cancelado");
-- inscr = inscripción propia a un evento (p = {yo}, x = id del evento, z = si | reserva | no, n nota). La puede apuntar cualquiera.
-- plaza = sitio de alguien en el roster de raid (p = {quien}, z = fijo | reserva | prueba | fuera, r papel, s segunda función, o grupo de 10: A o B
--   con la letra del papel que hace allí si es otro). Manda el último de cada persona; lo ven los oficiales (ver Roster.lua).
-- Lo que deja sin efecto «Empezar de cero» (ver FL.Calcular): lo que se genera jugando o probando, no la configuración.
FL.BORRABLE = { ep = true, gp = true, anula = true, enlace = true, evento = true, inscr = true, jugaron = true, conect = true, sello = true, sitio = true }
FL.ESTADOS_INSCR = { si = true, reserva = true, no = true }

FL.REGLAS_BASE = {
  decay = 15,        -- % que bajan EP y GP en cada reinicio semanal
  baseGP = 150,      -- GP con el que empieza todo el mundo
  topeSemanas = 5,   -- tope de EP = lo que gana en N semanas quien viene a todo (se calcula del libro); 0 = sin tope
  topeEP = 0,        -- tope fijo a mano (0 = el automático de topeSemanas)
  epJefe = 10,       -- EP por jefe muerto
  epPuntual = 5,     -- EP por llegar a la hora o estar en reserva
  minEP = 100,       -- EP mínimo para tener prioridad sobre quien no llega
  os = 25,           -- % del coste si el objeto es para segunda especialización
  rangoOficial = 1,  -- rangos 0..N de la hermandad son oficiales salvo que un admin diga otra cosa
  rendOficial = 1,   -- qué ven los oficiales del rendimiento por jefe: 0 nada, 1 lo mejor de cada uno, 2 todo
  rendMiembro = 1,   -- ídem para los miembros. Los administradores (y el maestro) lo ven todo siempre.
  r20t = 2, r20h = 4, r20d = 14, r20b = 5,   -- plantilla de la raid de 20: tanques, sanadores, daño y reserva
  r10t = 2, r10h = 2, r10d = 6,              -- plantilla de cada grupo de 10
  rIlvl = 0,         -- nivel de objeto mínimo para contar como listo (0 = no se mira)
  epReserva = 0,     -- % del EP de la banda (jefes y puntualidad) que cobra quien está en reserva disponible; 0 = la reserva no da puntos
  epAuto = 1,        -- 1: en las bandas del calendario el EP de jefe, puntualidad y reserva se apunta solo
  dados10 = 1,       -- cómo va cada banda (ver FL.ModoBanda): de serie, Barrow Deeps a dados y sin puntos y las demás por puntos
}
FL.PERMISOS_ORDEN = {}   -- ya no hay permisos de rendimiento: todo el mundo ve lo mismo, solo lo positivo
FL.PERMISOS_NOMBRE = { rendOficial = L["Rendimiento que ven los oficiales"], rendMiembro = L["Rendimiento que ven los miembros"] }
FL.NIVEL_REND = { [0] = L["Nada"], [1] = L["Lo mejor de cada uno"], [2] = L["Todo"] }
FL.REGLAS_ORDEN = { "decay", "baseGP", "topeSemanas", "epJefe", "epPuntual", "epReserva", "minEP", "os", "rangoOficial" }
FL.REGLAS_NOMBRE = {
  decay = L["Decaimiento semanal (%)"], baseGP = L["GP base"], topeSemanas = L["Tope de EP (semanas)"], topeEP = L["Tope de EP fijo"], epJefe = L["EP por jefe"], epPuntual = L["EP por puntualidad"], epReserva = L["EP de la reserva (% de la banda)"],
  minEP = L["EP mínimo para tener prioridad"], os = L["Coste en segunda especialización (%)"], rangoOficial = L["Rangos de hermandad que son oficiales"],
}
FL.REGLAS_AYUDA = {
  decay = L["Cada miércoles a las 05:00 (reinicio europeo) los EP y los GP de todos bajan este porcentaje. Así los puntos viejos pesan menos y nadie acumula para siempre."],
  baseGP = L["GP que todo el mundo tiene aunque no haya recibido nada. Cuanto más alto, menos pesa cada objeto recibido."],
  topeSemanas = L["Nadie pasa del EP que gana en estas semanas quien viene a todo. El addon lo calcula de lo que la hermandad mata de verdad (mediana de las últimas 4 semanas con banda). Con 5 (lo recomendado) quien viene poco no adelanta a quien viene siempre, y un recién llegado empieza a ganar objetos disputados hacia su tercera o cuarta semana. Con 2 los alcanza antes, pero quien viene 1 semana de cada 4 se lleva el doble de objetos disputados que un fijo. 0 = sin tope."],
  topeEP = L["Tope fijo en EP, por si no quieres el automático (0 = automático)."],
  epJefe = L["EP que gana cada presente por cada jefe muerto."],
  epPuntual = L["EP por estar en la banda a la hora del inicio."],
  epReserva = L["Quien se apuntó en reserva y está conectado y disponible fuera de la banda cobra este porcentaje de lo que gana la banda: de cada jefe y de la puntualidad. Con 0, la reserva no cobra sola: un administrador le da a mano el 10 % de la noche (Administración > Reserva)."],
  minEP = L["Quien no llega a este EP va detrás de los que sí llegan, sea cual sea su prioridad."],
  os = L["Lo que cuesta un objeto pedido para la segunda especialización, en % del precio normal."],
  rangoOficial = L["Los rangos 0 a este número cuentan como oficiales si un administrador no ha dicho otra cosa (0 = maestro)."],
}

-- Los 4 motivos de entrega del botón junto al botín, y "otro" para el panel.
FL.MOTIVOS = {
  { clave = "puntos", nombre = L["Por puntos"], corto = L["Puntos"], color = "ff66d19e", gp = 1,
    texto = L["Tenía la prioridad (EP/GP) más alta de quienes lo pidieron para su especialización principal."] },
  { clave = "tanque", nombre = L["Prioridad de tanque"], corto = L["Tanque"], color = "ff6fa8ff", gp = 1,
    texto = L["Pieza de tanque para el tanque principal o secundario, que tienen preferencia."] },
  { clave = "segunda", nombre = L["Segunda especialización"], corto = L["2.ª espec."], color = "ffffc44d", gp = "os",
    texto = L["Nadie lo pidió para la principal; se lo lleva quien lo pidió para la segunda, a precio reducido."] },
  { clave = "libre", nombre = L["Nadie lo quiere"], corto = L["Libre"], color = "ffa0a0a0", gp = 0,
    texto = L["Nadie lo pidió: se desencanta o va al banco de la hermandad. Quien lo guarda no cuenta como receptor ni suma GP."] },
}
FL.MOTIVO_OTRO = { clave = "otro", nombre = L["Otro motivo"], corto = L["Otro"], color = "ffd08cff", gp = 1,
  texto = L["Decisión de los oficiales; el motivo queda escrito en el historial."] }
FL.MOTIVO = {}
for _, m in ipairs(FL.MOTIVOS) do FL.MOTIVO[m.clave] = m end
FL.MOTIVO.otro = FL.MOTIVO_OTRO
-- Las bandas de 10 van a dados: no está entre los motivos que elige el oficial, lo pone el reparto solo.
FL.MOTIVO.dados = { clave = "dados", nombre = L["A dados"], corto = L["Dados"], color = "ffe0b483", gp = 0,
  texto = L["Esta banda se reparte a dados y no cuesta puntos. Primero la especialización principal, y quien ya ganó una pieza de principal esa noche va detrás."] }

-- Cómo va cada banda: 0 = por puntos, 1 = a dados y sin puntos, 2 = ensayo (a dados, pero se apuntan los EP de jefe
-- y cada entrega cobra el GP de la pieza, para probar el recorrido; luego se borra con «Borrar solo los puntos»).
-- Todo viaja en la regla dados10, la única que conocen las versiones anteriores: las unidades son la primera banda
-- de FL.BANDAS (Barrow Deeps), las décimas la segunda (Hyjal Summit) y las centésimas la tercera (Onyxia's Lair).
-- Así una versión anterior, que solo mira si dados10 >= 1, sigue acertando con la de 10; las otras dos las lleva
-- siempre por puntos hasta que se actualice.
local function Modos()
  local x = math.floor((tonumber(FL.Reglas().dados10) or 0) * 100 + 0.5)
  if x < 0 then x = 0 end
  return { math.min(2, math.floor(x / 100)), math.min(2, math.floor(x / 10) % 10), math.min(2, x % 10) }
end
function FL.ModoBanda(nombre)
  if not nombre then return 0 end
  for i, b in ipairs(FL.BANDAS or {}) do
    if FL.MismaBanda and FL.MismaBanda(b.nombre, nombre) then return Modos()[i] or 0 end
  end
  return 0
end
function FL.ModoBandaN(i) return Modos()[i] or 0 end
-- El valor de dados10 que deja la banda número i en ese modo, sin tocar las demás.
function FL.ValorModos(i, modo)
  local m = Modos()
  m[i] = modo
  return tonumber(("%d.%d%d"):format(m[1], m[2], m[3]))
end
function FL.BandaADados(nombre) return FL.ModoBanda(nombre) >= 1 end       -- el botín se tira a dados (también en ensayo)
function FL.BandaSinPuntos(nombre) return FL.ModoBanda(nombre) == 1 end    -- ni EP ni GP
function FL.BandaEnEnsayo(nombre) return FL.ModoBanda(nombre) == 2 end
function FL.AlgunaADados() local m = Modos() return m[1] >= 1 or m[2] >= 1 or m[3] >= 1 end

FL.ROLES_VALIDOS = { admin = true, oficial = true, miembro = true, mt = true, ot = true, notanque = true }

-- Reinicio semanal EU: miércoles 04:00 UTC (05:00 en España en invierno).
local PRIMER_REINICIO = 6 * 86400 + 4 * 3600
function FL.Semana(t) return math.floor((t - PRIMER_REINICIO) / 604800) end
function FL.ProximoReinicio(t)
  t = t or time()
  return PRIMER_REINICIO + (FL.Semana(t) + 1) * 604800
end

-------------------------------------------------------------------------------
-- Objetos: coste de GP por nivel de objeto y ranura (fórmula EPGP clásica, escala 100)
-------------------------------------------------------------------------------
FL.RANURA = {
  INVTYPE_HEAD = 1, INVTYPE_CHEST = 1, INVTYPE_ROBE = 1, INVTYPE_LEGS = 1,
  INVTYPE_SHOULDER = 0.75, INVTYPE_HAND = 0.75, INVTYPE_WAIST = 0.75, INVTYPE_FEET = 0.75,
  INVTYPE_NECK = 0.56, INVTYPE_CLOAK = 0.56, INVTYPE_WRIST = 0.56, INVTYPE_FINGER = 0.56,
  INVTYPE_TRINKET = 1.25,
  INVTYPE_2HWEAPON = 2, INVTYPE_WEAPON = 1.5, INVTYPE_WEAPONMAINHAND = 1.5, INVTYPE_WEAPONOFFHAND = 1,
  INVTYPE_SHIELD = 0.5, INVTYPE_HOLDABLE = 0.5,
  INVTYPE_RANGED = 1, INVTYPE_RANGEDRIGHT = 1, INVTYPE_THROWN = 0.5, INVTYPE_RELIC = 0.5,
}

-- Ranura que dice el Dungeon Journal ("Hands, Plate") -> ranura del juego, por si el objeto aún no está en caché.
local RANURA_TEXTO = {
  Head = "INVTYPE_HEAD", Neck = "INVTYPE_NECK", Shoulder = "INVTYPE_SHOULDER", Back = "INVTYPE_CLOAK", Chest = "INVTYPE_CHEST",
  Wrist = "INVTYPE_WRIST", Hands = "INVTYPE_HAND", Waist = "INVTYPE_WAIST", Legs = "INVTYPE_LEGS", Feet = "INVTYPE_FEET",
  Finger = "INVTYPE_FINGER", Trinket = "INVTYPE_TRINKET", ["Two-Hand"] = "INVTYPE_2HWEAPON", ["One-Hand"] = "INVTYPE_WEAPON",
  ["Main Hand"] = "INVTYPE_WEAPONMAINHAND", ["Off Hand"] = "INVTYPE_WEAPONOFFHAND", ["Held In Off-hand"] = "INVTYPE_HOLDABLE",
  Ranged = "INVTYPE_RANGED", Thrown = "INVTYPE_THROWN", Relic = "INVTYPE_RELIC", Shield = "INVTYPE_SHIELD",
}

function FL.CosteGP(ilvl, ranura, segunda)
  if not ilvl or ilvl <= 0 then return nil end
  local m = FL.RANURA[ranura or ""] or 1
  local c = 100 * 2 ^ (ilvl / 26 - 4) * m
  if segunda then c = c * (FL.Reglas().os or 25) / 100 end
  return math.floor(c + 0.5)
end

function FL.CostePorMotivo(info, motivo)
  local m = FL.MOTIVO[motivo or "puntos"] or FL.MOTIVO.puntos
  if m.gp == 0 then return 0 end
  if not info or not info.ilvl then return nil end
  if info.id and FL.ObjetoSinPuntos and FL.ObjetoSinPuntos(info.id) then return 0 end   -- lo de la banda de 10 no cuesta puntos
  return FL.CosteGP(info.ilvl, info.ranura, m.gp == "os")
end

local cacheInfo = {}     -- por id, solo cuando el juego ya ha dado nombre y nivel (no cambian en la sesión)
-- Lo que el juego tarda en mandar de cada objeto de banda en cada sesión (nombre en el idioma del cliente y nivel, del
-- que sale el coste en GP) se recuerda: a partir de la segunda vez la lista sale completa y en su idioma desde el
-- principio. Devuelve true si ha cambiado algo de lo guardado. Si cambia el idioma del juego, los nombres se olvidan.
function FL.RecordarObjeto(id, nombre, ilvl)
  local db = FL.db
  if not db then return false end
  local idioma = (GetLocale and GetLocale()) or "?"
  local n = db.nombres
  if not n or n.idioma ~= idioma then n = { idioma = idioma, de = {} }; db.nombres = n end
  db.niveles = db.niveles or {}
  local cambia = false
  -- lo que ya trae el addon (FL.OBJETOS_NOMBRE, FL.OBJETOS_NIVEL) no se guarda otra vez: solo lo que el juego dé distinto
  local deSerie = FL.OBJETOS_NOMBRE and FL.OBJETOS_NOMBRE[id]
  if not deSerie then local o = FL.ObjetoBanda and FL.ObjetoBanda(id); deSerie = o and o.nombre end   -- el de la lista, en inglés
  if nombre and (n.de[id] or deSerie) ~= nombre then n.de[id] = nombre; cambia = true end
  local nivelSerie = FL.OBJETOS_NIVEL and FL.OBJETOS_NIVEL[id]
  if ilvl and ilvl > 0 and (db.niveles[id] or nivelSerie) ~= ilvl then db.niveles[id] = ilvl; cambia = true end
  return cambia
end
function FL.NombreRecordado(id)
  local n = FL.db and FL.db.nombres
  if n and n.idioma == ((GetLocale and GetLocale()) or "?") and n.de[id] then return n.de[id] end
  return FL.OBJETOS_NOMBRE and FL.OBJETOS_NOMBRE[id] or nil
end
function FL.NivelRecordado(id)
  local v = FL.db and FL.db.niveles and FL.db.niveles[id]
  return v or (FL.OBJETOS_NIVEL and FL.OBJETOS_NIVEL[id]) or nil
end

function FL.InfoObjeto(enlace)
  if not enlace or enlace == "" then return nil end
  local id = tonumber(tostring(enlace):match("item:(%d+)")) or tonumber(enlace)
  if not id then return nil end
  if cacheInfo[id] then return cacheInfo[id] end
  local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local nombre, link, calidad, ilvl, _, tipo, subtipo, _, ranura, icono = Info(id)
  local db = FL.ObjetoBanda and FL.ObjetoBanda(id)
  if not nombre and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  if not icono and C_Item and C_Item.GetItemIconByID then icono = C_Item.GetItemIconByID(id) end
  if (not ranura or ranura == "") and db and db.ranuraTexto then
    ranura = RANURA_TEXTO[db.ranuraTexto:match("^([^,]+)") or ""]
  end
  -- El coste en GP sale del nivel de objeto, que el juego tarda en mandar la primera vez de cada sesión: se recuerda
  -- (solo de los objetos de banda) y así el precio sale al instante.
  local recordado
  if db and FL.db then
    if nombre then FL.RecordarObjeto(id, nombre, ilvl)
    else
      recordado = FL.NombreRecordado(id)
      ilvl = ilvl or FL.NivelRecordado(id)
    end
  end
  local r = { id = id, nombre = nombre or recordado or (db and db.nombre), link = link, calidad = calidad or (db and db.calidad), ilvl = ilvl,
    ranura = ranura, icono = icono or 134400, tipo = tipo, subtipo = subtipo or (db and db.ranuraTexto and db.ranuraTexto:match(", (.+)$")),
    banda = db and db.banda, jefe = db and db.jefe, ranuraTexto = db and db.ranuraTexto }
  if nombre and link then cacheInfo[id] = r end
  return r
end

-- ¿Es pieza de tanque? Placa con defensa, escudos y objetos con defensa o esquiva/parada.
local cacheTanque = {}
function FL.EsPiezaTanque(id)
  if cacheTanque[id] ~= nil then return cacheTanque[id] end
  local i = FL.InfoObjeto(id)
  if not i then return false end
  if i.ranura == "INVTYPE_SHIELD" then cacheTanque[id] = true return true end
  local Stats = (C_Item and C_Item.GetItemStats) or GetItemStats
  local ok, stats = pcall(function() return Stats and i.link and Stats(i.link) end)
  if not ok then stats = nil end
  local es = false
  if stats then
    for k in pairs(stats) do
      if k:find("DEFENSE") or k:find("DODGE") or k:find("PARRY") or k:find("BLOCK") then es = true break end
    end
  end
  if i.link and (stats or not Stats) then cacheTanque[id] = es end   -- con el objeto cargado la respuesta ya no cambia
  return es
end

-------------------------------------------------------------------------------
-- Formato de un apunte (también el que viaja por la red)
-------------------------------------------------------------------------------
local CAMPOS = { "id", "t", "a", "k", "p", "v", "m", "i", "l", "s", "o", "b", "j", "x", "c", "r", "z", "n", "q" }   -- n (nota) y q (grupo: líder de la banda) van al final: los addons viejos los ignoran
local NUMEROS = { t = true, v = true, i = true, l = true }

function FL.Serializar(e)
  local partes = {}
  for n, campo in ipairs(CAMPOS) do
    local val = e[campo]
    if campo == "p" then
      local l = {}
      for _, j in ipairs(val or {}) do l[#l + 1] = FL.Esc(j) end
      partes[n] = table.concat(l, "~")
    elseif campo == "c" then
      local l = {}
      if val then
        local claves = {}
        for k in pairs(FL.REGLAS_BASE) do claves[#claves + 1] = k end
        table.sort(claves)
        for _, k in ipairs(claves) do if val[k] ~= nil then l[#l + 1] = k .. "=" .. FL.Esc(val[k]) end end
        -- reglas que esta versión no conoce (de una posterior): se pasan tal cual llegaron
        if e.cx then
          for _, kv in ipairs(e.cx) do l[#l + 1] = kv end
          table.sort(l, function(a, b) return a:match("^[^=]*") < b:match("^[^=]*") end)
        end
      end
      partes[n] = table.concat(l, "~")
    else
      partes[n] = val == nil and "" or FL.Esc(val)
    end
  end
  -- campos que esta versión no conoce (de una posterior): se pasan tal cual llegaron
  if e.mas then partes[#partes + 1] = e.mas end
  return table.concat(partes, "^")
end

function FL.Deserializar(s)
  local partes = FL.Partir(s, "^")
  if #partes < 15 then return nil end
  -- Campos de más (de una versión futura): no se entienden, pero se guardan tal cual para poder pasarlos enteros.
  -- Sin esto, un oficial con esta versión reenviaría recortado un apunte de una versión posterior.
  if #partes > #CAMPOS then
    local resto = {}
    for i = #CAMPOS + 1, #partes do resto[#resto + 1] = partes[i] end
    local mas = table.concat(resto, "^")
    if #mas > 600 then return nil end
    partes.mas = mas
  end
  local e = {}
  for n, campo in ipairs(CAMPOS) do
    local raw = partes[n] or ""
    if campo == "p" then
      e.p = {}
      for _, j in ipairs(FL.Partir(raw, "~")) do e.p[#e.p + 1] = FL.Desesc(j) end
    elseif campo == "c" then
      if raw ~= "" then
        e.c = {}
        for _, kv in ipairs(FL.Partir(raw, "~")) do
          local k, v = kv:match("^(%w+)=(.*)$")
          if k and FL.REGLAS_BASE[k] ~= nil then e.c[k] = tonumber(FL.Desesc(v))
          elseif k and #kv <= 60 then e.cx = e.cx or {}; if #e.cx < 30 then e.cx[#e.cx + 1] = kv end end
        end
      end
    elseif raw ~= "" then
      local v = FL.Desesc(raw)
      if NUMEROS[campo] then v = tonumber(v) end
      e[campo] = v
    end
  end
  e.mas = rawget(partes, "mas")
  return e
end

function FL.Valido(e)
  if type(e) ~= "table" or type(e.id) ~= "string" or type(e.a) ~= "string" or type(e.t) ~= "number" then return false end
  if string.sub(e.id, 1, #e.a + 1) ~= e.a .. "#" then return false end
  -- Un tipo de apunte que esta versión no conoce (de una posterior): se guarda y se pasa, pero no cuenta para nada
  -- (nada del addon lo lee). Así los libros siguen cuadrando entre versiones y, al actualizar, ya está ahí.
  if not FL.TIPOS[e.k] then return type(e.k) == "string" and e.k:match("^%l%l?%l?%l?%l?%l?%l?%l?%l?%l?$") ~= nil end
  if e.k == "ep" or e.k == "gp" then
    if type(e.v) ~= "number" or not e.p or #e.p == 0 then return false end
    if e.v ~= e.v or math.abs(e.v) > 100000 then return false end
  end
  if (e.k == "anula" or e.k == "sello") and type(e.x) ~= "string" then return false end
  if e.k == "sitio" and (type(e.x) ~= "string" or not e.p or #e.p ~= 1 or (e.z ~= "reserva" and e.z ~= "libre")) then return false end
  if e.k == "reglas" and type(e.c) ~= "table" then return false end
  if e.k == "rol" and (not e.p or #e.p ~= 1 or not FL.ROLES_VALIDOS[e.z or ""]) then return false end
  if e.k == "enlace" and (type(e.m) ~= "string" or not e.m:find("^https?://")) then return false end
  if e.k == "plaza" and (not e.p or #e.p ~= 1) then return false end
  if e.k == "evento" and (type(e.b) ~= "string" or e.b == "" or type(e.l) ~= "number" or type(e.v) ~= "number") then return false end
  if e.k == "inscr" and (not e.p or #e.p ~= 1 or e.p[1] ~= e.a or type(e.x) ~= "string" or not FL.ESTADOS_INSCR[e.z or ""]) then return false end
  return true
end

-------------------------------------------------------------------------------
-- Escribir en el libro
-------------------------------------------------------------------------------
local sucio = true        -- hay que repetir la cuenta de puntos
local sucioCargos = true  -- además han podido cambiar las reglas, los cargos o los tanques
local cache
local CARGOS = { reglas = true, rol = true, inicio = true, anula = true }   -- los únicos apuntes que los cambian

-- Con soloPuntos = true lo que ha cambiado ya lo ha anotado FL.Guardar: basta con volver a pintar.
FL.cambios = 0   -- sube con cada aviso: quien guarda algo calculado (FL.Eventos) sabe así que ya no vale
function FL.Sucio(soloPuntos)
  FL.cambios = FL.cambios + 1
  if not soloPuntos then sucio, sucioCargos = true, true end
  if FL.Refrescar then FL.Refrescar() end
end

-------------------------------------------------------------------------------
-- Índice del libro: los apuntes ya en orden y el resumen por autor. Se rehace solo si el libro es otro o le han
-- metido algo por fuera; con cada apunte nuevo se pone al día sin volver a ordenar ni a leer todo lo anterior.
-------------------------------------------------------------------------------
local indice   -- { libro, n, orden = { apuntes }, autores = { [autor] = { n, ult, h, ids } } }

-- Mismo segundo: por autor y número de secuencia (numérico: "#10" va después de "#9"), no por texto.
local function PartesId(id)
  local autor, sec = id:match("^(.-)#%d+#(%d+)$")
  return autor or id, tonumber(sec) or 0
end
local function Antes(a, b)
  if a.t ~= b.t then return a.t < b.t end
  local aa, sa = PartesId(a.id)
  local ab, sb = PartesId(b.id)
  if aa ~= ab then return aa < ab end
  if sa ~= sb then return sa < sb end
  return a.id < b.id
end
FL.ApunteAntes = Antes

local function Indice(libro)
  local n = 0
  for _ in pairs(libro) do n = n + 1 end
  if indice and indice.libro == libro and indice.n == n then return indice end
  local orden, autores = {}, {}
  for id, e in pairs(libro) do
    orden[#orden + 1] = e
    local x = autores[e.a]
    if not x then x = { n = 0, ult = 0, ids = {} }; autores[e.a] = x end
    x.n = x.n + 1
    x.ids[x.n] = id
    if e.t > x.ult then x.ult = e.t end
  end
  table.sort(orden, Antes)
  for _, x in pairs(autores) do table.sort(x.ids) end
  indice = { libro = libro, n = n, orden = orden, autores = autores }
  return indice
end

-- Mete un apunte recién guardado en su sitio (casi siempre, el último).
local function AlIndice(libro, e)
  if not indice or indice.libro ~= libro then return end
  local o = indice.orden
  local i = #o
  while i > 0 and Antes(e, o[i]) do i = i - 1 end
  table.insert(o, i + 1, e)
  indice.n = indice.n + 1
  local x = indice.autores[e.a]
  if not x then x = { n = 0, ult = 0, ids = {} }; indice.autores[e.a] = x end
  if e.t > x.ult then x.ult = e.t end
  local ids = x.ids
  local k = x.n
  while k > 0 and e.id < ids[k] do k = k - 1 end
  -- la huella se alarga si va el último; si cae en medio hay que rehacerla
  if x.h and k == x.n and k > 0 then x.h = FL.Huella("," .. e.id, x.h) else x.h = nil end
  table.insert(ids, k + 1, e.id)
  x.n = x.n + 1
end

-- Cuántos apuntes de un autor hay en el libro.
function FL.Cuantos(autor)
  local g = FL.G()
  local x = g and Indice(g.libro).autores[autor]
  return x and x.n or 0
end

-- Resumen del libro por autor: cuántos apuntes (n), el último momento (ult) y una huella (h). Solo para leer.
function FL.Resumen()
  local g = FL.G()
  if not g then return {} end
  local r = Indice(g.libro).autores
  for _, x in pairs(r) do if not x.h then x.h = FL.Huella(table.concat(x.ids, ",")) end end
  return r
end

function FL.Guardar(e)
  local g = FL.G()
  if not g or not FL.Valido(e) or g.libro[e.id] then return false end
  g.libro[e.id] = e
  AlIndice(g.libro, e)
  sucio = true
  if CARGOS[e.k] then sucioCargos = true end
  if FL.QuitarRecibido and not FL.modoPrueba then pcall(FL.QuitarRecibido, e) end
  if FL.AlApunteNuevo then pcall(FL.AlApunteNuevo, e) end
  return true
end

-- Crea un apunte propio (oficiales; reglas y roles de admin/oficial solo administradores).
function FL.Apuntar(campos)
  local g = FL.G()
  if not g then return nil, L["No estás en una hermandad."] end
  if not FL.rosterListo and not FL.ADMIN_INICIAL[FL.Corto(FL.Yo())] then FL.PedirRoster(); return nil, L["Aún no se ha leído la hermandad; prueba en unos segundos."] end
  if campos.k == "inscr" then campos.p = { FL.Yo() }
  elseif not FL.EsOficial() then return nil, L["Solo los oficiales y administradores pueden apuntar."] end
  if campos.k == "reglas" and not FL.EsAdmin() then return nil, L["Solo un administrador cambia las reglas."] end
  if campos.k == "inicio" and not FL.EsAdmin() then return nil, L["Solo un administrador registra la hermandad."] end
  if campos.k == "enlace" and (type(campos.m) ~= "string" or not campos.m:find("^https?://")) then return nil, L["El enlace tiene que empezar por http:// o https://."] end
  if campos.k == "rol" and (campos.z == "admin" or campos.z == "oficial" or campos.z == "miembro") and not FL.EsAdmin() then
    return nil, L["Solo un administrador nombra oficiales o administradores."]
  end
  if (campos.k == "ep" or campos.k == "gp" or campos.k == "anula") and (not campos.m or campos.m:gsub("%s", "") == "") then
    return nil, L["Falta el motivo."]
  end
  local yo = FL.Yo()
  g.sec = (g.sec or 0) + 1
  local e = {}
  for k, v in pairs(campos) do e[k] = v end
  e.a = yo
  e.t = time()
  -- grupo: cuando una banda se parte en dos (dos Barrow Deeps la misma semana), cada apunte lleva a su líder
  if e.q == nil and (e.k == "ep" or e.k == "gp" or e.k == "enlace") and FL.LiderBanda then e.q = FL.LiderBanda() end
  e.id = yo .. "#" .. e.t .. "#" .. g.sec
  if not FL.Valido(e) then return nil, L["Apunte incompleto."] end
  FL.Guardar(e)
  if FL.EnviarApuntes and not FL.modoPrueba then FL.EnviarApuntes({ e }) end
  FL.Sucio(true)
  return e
end

-------------------------------------------------------------------------------
-- Calcular reproduciendo el libro
-------------------------------------------------------------------------------
function FL.Ordenados()
  local g = FL.G()
  local l = {}
  if not g then return l end
  for i, e in ipairs(Indice(g.libro).orden) do l[i] = e end   -- copia: el índice sigue creciendo
  return l
end

local function Copia(t) local r = {} for k, v in pairs(t) do r[k] = v end return r end

-- Clave de "noche de banda": fecha (cortando a las 06:00) + banda.
function FL.Noche(t, banda)
  return date("%Y-%m-%d", t - 6 * 3600) .. (banda and (" " .. banda) or "")
end

function FL.Calcular()
  -- La cuenta guardada vale mientras no cambie el libro NI la semana: si el juego sigue abierto al pasar el reinicio
  -- del miércoles, hay que volver a calcular (decaimiento y tope) aunque nadie haya apuntado nada.
  -- (y mientras el libro sea el mismo: la hermandad puede tardar en cargarse, y el modo de prueba usa otro).
  local g = FL.G()
  if not sucio and cache and cache.libro == (g and g.libro) and cache.semana == FL.Semana(time()) then return cache end
  local lista = FL.Ordenados()
  local anuladas = {}
  for _, e in ipairs(lista) do if e.k == "anula" then anuladas[e.x] = e end end
  -- «Empezar de cero»: un apunte de reglas con z = "cero" (del maestro o de quien registró la hermandad) deja sin
  -- efecto los puntos, el botín, las bandas y las inscripciones anteriores a él. Las reglas, los roles, el roster
  -- y el registro se quedan. Los apuntes viejos siguen guardados (así la sincronización no los pide una y otra
  -- vez a quien aún los tenga), pero no cuentan ni se enseñan.
  local corte = 0
  do
    local fund
    for _, e in ipairs(lista) do if e.k == "inicio" and not anuladas[e.id] then fund = e.a break end end
    for _, e in ipairs(lista) do
      if e.k == "reglas" and e.z == "cero" and not anuladas[e.id]
        and (e.a == fund or FL.Rango(e.a) == 0 or FL.ADMIN_INICIAL[FL.Corto(e.a)]) then
        if e.t > corte then corte = e.t end
      end
    end
    if corte > 0 then
      local quedan = {}
      for _, e in ipairs(lista) do
        if not (FL.BORRABLE[e.k] and e.t < corte) then quedan[#quedan + 1] = e end
      end
      lista = quedan
    end
  end
  -- «Borrar solo los puntos»: un apunte de reglas con z = "puntos" (mismos autores) deja a todos en 0 EP y 0 GP.
  -- De lo anterior a él, los EP y los ajustes de GP dejan de contar y de enseñarse; las entregas de objetos siguen
  -- en el historial, pero sin coste (una copia con v = 0: el apunte guardado no se toca). Bandas, inscripciones,
  -- roster, roles y reglas no cambian.
  local cortePts = 0
  do
    local fund
    for _, e in ipairs(lista) do if e.k == "inicio" and not anuladas[e.id] then fund = e.a break end end
    for _, e in ipairs(lista) do
      if e.k == "reglas" and e.z == "puntos" and not anuladas[e.id]
        and (e.a == fund or FL.Rango(e.a) == 0 or FL.ADMIN_INICIAL[FL.Corto(e.a)]) then
        if e.t > cortePts then cortePts = e.t end
      end
    end
    if cortePts > 0 then
      local quedan, fuera = {}, {}
      for _, e in ipairs(lista) do
        if e.t < cortePts and (e.k == "ep" or (e.k == "gp" and not e.i)) then fuera[e.id] = true end
      end
      for _, e in ipairs(lista) do
        if fuera[e.id] or (e.k == "anula" and fuera[e.x]) then
          -- no cuenta ni se enseña
        elseif e.k == "gp" and e.t < cortePts and (tonumber(e.v) or 0) ~= 0 then
          local copia = {}
          for k, v in pairs(e) do copia[k] = v end
          copia.v, copia.sinPuntos = 0, true
          quedan[#quedan + 1] = copia
        else
          quedan[#quedan + 1] = e
        end
      end
      lista = quedan
    end
  end
  -- Calendario sin trampas ni cambios a destiempo. No cuentan ni se enseñan:
  --  · una inscripción con fecha del futuro (hasta que llegue su hora);
  --  · una inscripción con fecha atrasada que un oficial selló: cuenta desde la hora del sello, que es la primera
  --    vez que alguien de la hermandad la vio (campo l del sello) o, si nadie más la vio, cuando le llegó al oficial.
  --    Si hay varios sellos vale la hora más temprana;
  --  · inscripciones y cambios de una banda ya cancelada o que empezó hace más de 6 horas.
  -- Los apuntes siguen guardados (los libros cuadran entre versiones); aquí solo se dejan fuera de la cuenta.
  do
    local hora      -- [id de la inscripción] = hora desde la que cuenta
    for _, e in ipairs(lista) do
      if e.k == "sello" and not anuladas[e.id] then
        hora = hora or {}
        local t = (type(e.l) == "number" and e.l < e.t) and e.l or e.t
        if not hora[e.x] or t < hora[e.x] then hora[e.x] = t end
      end
    end
    if hora then
      local quedan, cambia = {}, false
      for _, e in ipairs(lista) do
        if e.k == "sello" then
          -- fuera: ya está leído
        elseif e.k == "inscr" and hora[e.id] and hora[e.id] > e.t + 900 then
          local copia = {}
          for k, v in pairs(e) do copia[k] = v end
          copia.t, copia.sellada = hora[e.id], e.t
          quedan[#quedan + 1] = copia; cambia = true
        else
          quedan[#quedan + 1] = e
        end
      end
      if cambia then
        -- El sello mueve la hora, nunca el orden de las decisiones de una misma persona para una misma banda: si su
        -- último cambio quedara con hora anterior a uno suyo más antiguo (sellos o avales con horas distintas), se
        -- le pone la de ese, y así su última decisión sigue siendo la última.
        local tope, autor
        for i, e in ipairs(quedan) do      -- quedan sigue en el orden original del libro
          if e.k == "inscr" and e.x and e.p and e.p[1] then
            local k = e.x .. "\031" .. e.p[1]
            tope = tope or {}; autor = autor or {}
            local t = e.t
            if tope[k] and (t < tope[k] or (t == tope[k] and autor[k] ~= e.a)) then
              t = tope[k] + (autor[k] ~= e.a and 1 or 0)      -- a igual hora, Antes ordena por autor y número: basta si es el mismo
              if not e.sellada then
                local copia = {}
                for c, v in pairs(e) do copia[c] = v end
                copia.sellada = e.t; e = copia; quedan[i] = e
              end
              e.t = t
            end
            tope[k], autor[k] = t, e.a
          end
        end
        table.sort(quedan, Antes)
      end
      lista = quedan
    end
    local evs, ahora, quedan = {}, time() + 600, nil
    for i, e in ipairs(lista) do
      local fuera = false
      if e.k == "evento" then
        if not anuladas[e.id] then
          local id = e.x or e.id
          local x = evs[id]
          if e.x and x and (x.cancel or e.t > x.l + 6 * 3600) then fuera = true
          else
            if not x then x = {}; evs[id] = x end
            x.l = e.l or 0
            if e.z == "cancelado" then x.cancel = true end
          end
        end
      elseif e.k == "inscr" then
        local x = e.x and evs[e.x]
        if e.t > ahora or (x and (x.cancel or e.t > x.l + 6 * 3600)) then fuera = true end
      end
      if fuera then
        if not quedan then quedan = {}; for j = 1, i - 1 do quedan[j] = lista[j] end end
      elseif quedan then quedan[#quedan + 1] = e end
    end
    if quedan then lista = quedan end
  end
  -- EP automático repetido: de una banda del calendario (x) solo cuenta el PRIMER apunte por jefe, y el primero de
  -- puntualidad y de reserva. Si dos addons apuntan lo mismo, todos los clientes descartan el mismo, porque el orden
  -- del libro es igual para todos. Vale aunque el primero esté anulado: anular el EP de un jefe no resucita su copia.
  -- Es el mismo si lo es el jefe (en cualquier idioma; de uno que no está en el diario, si lo apuntan dos oficiales con
  -- menos de 45 s entre medias) y el grupo: mismo líder o alguien en común (el líder puede cambiar justo después).
  local primeros = {}
  for _, e in ipairs(lista) do
    if e.k == "ep" and e.x and (e.j or e.r) then
      local clave = e.x .. (e.j and "|j|" or "|r|") .. (e.r or "")
      local l = primeros[clave]
      if not l then l = {}; primeros[clave] = l end
      local primero
      for _, o in ipairs(l) do
        if (not e.j or FL.MismoNombre(e.j, o.e.j) or (e.a ~= o.e.a and e.t - o.e.t <= 45 and not (FL.JefeConocido(e.j) and FL.JefeConocido(o.e.j)))) then
          local mismo = (e.q or "") == (o.e.q or "")
          if not mismo then for _, p in ipairs(e.p or {}) do if o.gente[p] then mismo = true break end end end
          if mismo then primero = o.e break end
        end
      end
      if not primero then
        local gente = {}
        for _, p in ipairs(e.p or {}) do gente[p] = true end
        l[#l + 1] = { e = e, gente = gente }
      elseif not anuladas[e.id] then
        anuladas[e.id] = { k = "anula", x = e.id, a = primero.a, t = e.t, duplicado = true,
          m = (L["duplicado: ya lo había apuntado %s"]):format(FL.Corto(primero.a)) }
      end
    end
  end
  local reglas = Copia(FL.REGLAS_BASE)
  local J, noches, roles, tanques, porObjeto, plazas = {}, {}, {}, {}, {}, {}
  local calEv = {}   -- bandas del calendario con sus inscripciones, para la asistencia
  local inicio
  local enlaces = {}   -- apuntes antiguos de enlace (sin uso)
  local semana
  -- Quien registró la hermandad (el primer apunte «inicio») cuenta como administrador de lo que apuntó, aunque luego
  -- deje de ser maestro: si el maestro cambia de personaje o cede el cargo, las reglas y los roles que puso siguen valiendo.
  local fundador
  for _, e in ipairs(lista) do if e.k == "inicio" and not anuladas[e.id] then fundador = e.a break end end
  local function EsAdminEnLibro(a)
    return FL.ADMIN_INICIAL[FL.Corto(a)] or FL.Rango(a) == 0 or roles[a] == "admin" or a == fundador
  end
  local function Decaer(hasta)
    if semana and hasta > semana then
      local f = (1 - (reglas.decay or 0) / 100) ^ (hasta - semana)
      for _, j in pairs(J) do j.ep = j.ep * f; j.gp = j.gp * f end
    end
    if not semana or hasta > semana then semana = hasta end
  end
  local function Jug(c)
    local j = J[c]
    if not j then j = { clave = c, ep = 0, gp = 0, objetos = {}, noches = {}, apuntes = {} }; J[c] = j end
    return j
  end
  local semEP = {}   -- [semana][clave] = EP ganados esa semana (para el tope automático)
  local semanaHoy = FL.Semana(time())
  for _, e in ipairs(lista) do
    if not anuladas[e.id] and e.k ~= "anula" then
      -- nunca más allá de esta semana: un apunte con fecha del futuro (reloj mal puesto, o la inscripción trucada de
      -- un miembro) no puede hacer decaer los puntos de todos por semanas que no han pasado
      Decaer(math.min(FL.Semana(e.t), semanaHoy))
      if e.k == "ep" and (tonumber(e.v) or 0) > 0 and (e.j or e.b) then   -- solo EP de banda: los ajustes a mano no mueven el tope
        local sw = FL.Semana(e.t)
        semEP[sw] = semEP[sw] or {}
        for _, c in ipairs(e.p or {}) do semEP[sw][c] = (semEP[sw][c] or 0) + e.v end
      end
      if e.k == "inicio" then
        if not inicio and EsAdminEnLibro(e.a) then inicio = e end
      elseif e.k == "enlace" then
        enlaces[#enlaces + 1] = e
      elseif e.k == "reglas" then
        if EsAdminEnLibro(e.a) then for k, v in pairs(e.c) do reglas[k] = v end end
      elseif e.k == "plaza" then plazas[e.p[1]] = e
      elseif e.k == "evento" then
        local id = e.x or e.id
        local x = calEv[id]
        if not x then x = { ins = {} }; calEv[id] = x end
        x.l = e.l; x.v = tonumber(e.v) or 0; x.cancelado = e.z == "cancelado" or nil
      elseif e.k == "inscr" then
        local x = e.x and calEv[e.x]
        local quien = e.p and e.p[1]
        if x and quien then
          local l = x.ins[quien]
          if not l then l = {}; x.ins[quien] = l end
          l[#l + 1] = e
        end
      elseif e.k == "sitio" then
        local x = calEv[e.x]
        if x then x.sitio = x.sitio or {}; x.sitio[e.p[1]] = e.z == "reserva" or nil end
      elseif e.k == "rol" then
        local quien = e.p[1]
        if e.z == "mt" or e.z == "ot" then tanques[quien] = e.z
        elseif e.z == "notanque" then tanques[quien] = nil
        elseif EsAdminEnLibro(e.a) then roles[quien] = e.z end
      elseif e.k == "ep" or e.k == "gp" then
        -- Asistencia: una noche de banda es de quien estuvo dentro. El EP de reserva no cuenta como haber ido (ni como falta).
        local noche = e.b and e.k == "ep" and e.r ~= "reserva" and FL.Noche(e.t, e.b)
        local N
        if noche then
          N = noches[noche]
          if not N then N = { t = e.t, sem = FL.Semana(e.t), ev = {}, n = 0, dentro = {} }; noches[noche] = N end
          if e.x then N.ev[e.x] = true end
        end
        for _, c in ipairs(e.p) do
          local j = Jug(c)
          j[e.k] = j[e.k] + e.v
          j.apuntes[#j.apuntes + 1] = e
          if e.k == "gp" and e.i and e.r ~= "libre" then j.objetos[#j.objetos + 1] = e end
          if N then
            j.noches[noche] = true
            if not N.dentro[c] then N.dentro[c] = true; N.n = N.n + 1 end
          end
        end
        if e.k == "gp" and e.i then
          porObjeto[e.i] = porObjeto[e.i] or {}
          table.insert(porObjeto[e.i], e)
        end
      end
    end
  end
  Decaer(FL.Semana(time()))
  -- Tope de EP automático: lo que gana por semana quien viene a todo (máximo de cada semana, mediana de las últimas
  -- 4 semanas con banda) multiplicado por las semanas de la regla, con el decaimiento entre medias.
  local refSemana
  do
    local maximos = {}
    local hoy = FL.Semana(time())
    local function Maximo(sw)
      local m = 0
      for _, v in pairs(semEP[sw] or {}) do if v > m then m = v end end
      return m
    end
    -- solo semanas cerradas: la semana en curso va a medias (tras el primer jefe valdría 15 EP y hundiría el
    -- tope de todos). Solo se usa si todavía no hay ninguna semana anterior con banda.
    for sw = hoy - 1, hoy - 8, -1 do
      local m = Maximo(sw)
      if m > 0 then maximos[#maximos + 1] = m end
      if #maximos >= 4 then break end
    end
    if #maximos == 0 then
      local m = Maximo(hoy)
      local previsto = 10 * (reglas.epJefe or 0) + (reglas.epPuntual or 0)
      if m > 0 then maximos[1] = math.max(m, previsto) end   -- primera semana de la hermandad: nunca por debajo de lo previsto
    end
    if #maximos > 0 then
      table.sort(maximos)
      refSemana = maximos[math.floor((#maximos + 1) / 2)]
    else
      refSemana = 10 * (reglas.epJefe or 0) + (reglas.epPuntual or 0)   -- sin historial: 10 jefes a la semana
    end
  end
  local topeEP = tonumber(reglas.topeEP) or 0
  if topeEP <= 0 then
    local sem = tonumber(reglas.topeSemanas) or 0
    if sem > 0 then
      local f = 1 - (reglas.decay or 0) / 100
      topeEP = 0
      for i = 0, math.floor(sem) - 1 do topeEP = topeEP + refSemana * f ^ i end
      topeEP = math.floor(topeEP + 0.5)
    end
  end
  local totalNoches = 0
  for _ in pairs(noches) do totalNoches = totalNoches + 1 end
  -- Asistencia justa: la única falta es apuntarse («Voy») a una banda que salió con plazas libres y no aparecer sin
  -- haberse borrado antes de empezar. Si la banda se llenó (te tocó descansar), estabas en reserva, avisaste de que no
  -- ibas o no contestaste, esa noche no cuenta ni a favor ni en contra.
  local function EstadoInscr(x, c)      -- lo que tenía puesto al empezar la banda (lo que cambie después no vale)
    local l, z = x.ins[c], nil
    if l then for _, e in ipairs(l) do if e.t <= (x.l or 0) then z = e.z end end end
    return z
  end
  local faltas = {}         -- [clave] = n
  for _, N in pairs(noches) do
    local plazasN, hay = 0, false
    for id in pairs(N.ev) do
      local x = calEv[id]
      if x and not x.cancelado then plazasN = plazasN + (x.v or 0); hay = true end
    end
    if hay and N.n < plazasN then
      local visto = {}
      for id in pairs(N.ev) do
        local x = calEv[id]
        if x and not x.cancelado then
          for c in pairs(x.ins) do
            if not N.dentro[c] and not visto[c] then
              local z = EstadoInscr(x, c)
              if z then visto[c] = true end
              if z == "si" and not (x.sitio and x.sitio[c]) then faltas[c] = (faltas[c] or 0) + 1 end
            end
          end
        end
      end
    end
  end
  local filas = {}
  for c, j in pairs(J) do
    j.epBruto = j.ep
    if topeEP > 0 and j.ep > topeEP then j.ep = topeEP end
    j.gpTotal = (reglas.baseGP or 0) + j.gp
    j.pr = j.gpTotal > 0 and j.ep / j.gpTotal or 0
    local n = 0
    for _ in pairs(j.noches) do n = n + 1 end
    j.nNoches = n
    j.faltas = faltas[c] or 0
    j.asist = (n + j.faltas) > 0 and n / (n + j.faltas) or nil
    j.ultimo = j.objetos[#j.objetos]
    j.prioridad = j.ep >= (reglas.minEP or 0)
    j.fijo = (plazas[c] and plazas[c].z == "fijo") or false
    j.prVista = math.floor(j.pr * 100 + 0.5)   -- la prioridad como se enseña, con dos decimales
    j.puesto = nil
    if not FL.EnHermandad or FL.EnHermandad(c) then filas[#filas + 1] = j end   -- quien ya no está en la hermandad no sale
  end
  table.sort(filas, function(a, b)
    if a.prioridad ~= b.prioridad then return a.prioridad end
    if a.prVista ~= b.prVista then return a.prVista > b.prVista end
    if a.pr ~= b.pr then return a.pr > b.pr end   -- a igual prioridad (la que se ve) no hay orden real: al repartir deciden los dados
    return a.clave < b.clave
  end)
  for i, j in ipairs(filas) do j.puesto = i end
  cache = { libro = g and g.libro, corte = corte, cortePuntos = cortePts, filas = filas, porJugador = J, reglas = reglas, anuladas = anuladas, lista = lista, noches = totalNoches,
    roles = roles, tanques = tanques, plazas = plazas, porObjeto = porObjeto, inicio = inicio, enlaces = enlaces, topeEP = topeEP, refSemana = refSemana,
    semana = FL.Semana(time()) }
  sucio, sucioCargos = false, false
  if corte > 0 and FL.LimpiarRendimiento then FL.LimpiarRendimiento(corte) end
  return cache
end

-- Momento del último «Borrar todo» o «Borrar solo los puntos» (0 si no lo ha habido): las entregas anteriores no cuentan.
function FL.Corte()
  if not FL.db or not FL.G() then return 0 end
  local c = FL.Calcular()
  return math.max(c.corte or 0, c.cortePuntos or 0)
end

-- Empezar de cero: solo el maestro o quien registró la hermandad. Borra también el rendimiento guardado aquí.
-- El apunte repite el decaimiento vigente porque las versiones anteriores solo aceptan y reenvían un apunte de
-- reglas si lleva alguna regla que conozcan; la marca va en z, que todas conservan.
function FL.EmpezarDeCero()
  local c = FL.Calcular()
  if not (FL.Rango(FL.Yo()) == 0 or (c.inicio and c.inicio.a == FL.Yo())) then
    return nil, L["Solo el maestro de la hermandad o quien la registró puede hacerlo."]
  end
  local e, err = FL.Apuntar({ k = "reglas", z = "cero", c = { decay = c.reglas.decay }, m = L["Empezar de cero: se borran los puntos, el botín, las bandas y las inscripciones anteriores"] })
  return e, err
end

-- Borrar solo los puntos: solo el maestro o quien registró la hermandad. Todos vuelven a 0 EP y 0 GP; lo demás
-- (bandas, inscripciones, roster, roles, reglas, listas y quién recibió cada objeto, ya sin coste) se queda.
function FL.BorrarPuntos()
  local c = FL.Calcular()
  if not (FL.Rango(FL.Yo()) == 0 or (c.inicio and c.inicio.a == FL.Yo())) then
    return nil, L["Solo el maestro de la hermandad o quien la registró puede hacerlo."]
  end
  return FL.Apuntar({ k = "reglas", z = "puntos", c = { decay = c.reglas.decay }, m = L["Borrar solo los puntos: EP y GP de todos a cero; lo demás se conserva"] })
end

-- Reglas, cargos y tanques vigentes. Un apunte de puntos o del calendario no los cambia, así que con ellos no se
-- repite la cuenta entera (preguntan por aquí, muchas veces, los mensajes que llegan en mitad de un combate).
function FL.Cargos()
  local g = FL.G()
  if cache and not sucioCargos and cache.libro == (g and g.libro) then return cache end
  return FL.Calcular()
end

function FL.Reglas()
  if not FL.db or not FL.G() then return FL.REGLAS_BASE end
  return FL.Cargos().reglas
end

-- Rendimiento por jefe: todo el mundo ve lo mismo, solo lo positivo (las reglas rendOficial y rendMiembro ya no cuentan).
function FL.NivelRend() return 1 end

-- Datos de un jugador aunque no tenga apuntes.
function FL.Jugador(clave)
  local c = FL.Calcular()
  local j = c.porJugador[clave]
  if j then return j end
  local base = c.reglas.baseGP or 0
  return { clave = clave, ep = 0, gp = 0, gpTotal = base, pr = 0, objetos = {}, apuntes = {}, noches = {}, nNoches = 0,
    prioridad = 0 >= (c.reglas.minEP or 0), nuevo = true }
end

-- ¿Tiene plaza de fijo en el roster? Sale del libro (apuntes «plaza»), así que todos los addons dicen lo mismo.
function FL.EsFijo(clave)
  local e = clave and FL.Calcular().plazas[clave]
  return (e and e.z == "fijo") or false
end

-- Orden de candidatos para un objeto: tanques (si es pieza de tanque) > principal por prioridad > segunda > el resto.
-- A igual prioridad (comparada como se enseña, con dos decimales) hay empate y deciden los dados.
function FL.OrdenarCandidatos(candidatos, piezaTanque)
  local c = FL.Calcular()
  for _, x in ipairs(candidatos) do
    local j = FL.Jugador(x.clave)
    x.pr, x.ep, x.gp, x.prioridad = j.pr, j.ep, j.gpTotal, j.prioridad
    x.tanque = c.tanques[x.clave]
    x.fijo = (c.plazas[x.clave] and c.plazas[x.clave].z == "fijo") or false
    x.prVista = math.floor((x.pr or 0) * 100 + 0.5)
    local grupo = 4
    if x.resp == "ms" then grupo = (piezaTanque and x.tanque) and 1 or 2
    elseif x.resp == "os" then grupo = 3 end
    x.grupo = grupo
  end
  table.sort(candidatos, function(a, b)
    if a.grupo ~= b.grupo then return a.grupo < b.grupo end
    if a.grupo == 1 and a.tanque ~= b.tanque then return a.tanque == "mt" end
    if a.prioridad ~= b.prioridad then return a.prioridad end
    if a.prVista ~= b.prVista then return a.prVista > b.prVista end
    -- Regla de la casa: a igual prioridad (la que se ve, dos decimales), solo dados. No desempata
    -- la plaza fija del roster ni los objetos recibidos («el sistema ya regula el valor de entrega de objetos»).
    -- Lo de abajo solo da un orden estable para pintar: entre empatados no hay orden hasta que tiran.
    if a.pr ~= b.pr then return a.pr > b.pr end
    return a.clave < b.clave
  end)
  return candidatos
end

-- Puestos de una lista ya ordenada, sin inventar un orden entre empatados: quienes empatan (mismo grupo, misma
-- prioridad a dos decimales) comparten puesto, porque entre ellos deciden los dados.
-- Devuelve puesto[i] y empate[i] (true si comparte puesto con alguien).
function FL.PuestosCandidatos(l)
  local puesto, empate = {}, {}
  for i, x in ipairs(l) do
    local a = l[i - 1]
    local igual = a and a.grupo == x.grupo and (x.grupo ~= 1 or a.tanque == x.tanque) and a.prioridad == x.prioridad
      and a.prVista == x.prVista
    if igual then puesto[i] = puesto[i - 1]; empate[i] = true; empate[i - 1] = true else puesto[i] = i end
  end
  return puesto, empate
end

-- Motivo que propone el addon para el primero de la lista.
function FL.MotivoSugerido(primero)
  if not primero or primero.resp == "paso" or not primero.resp then return "libre" end
  if primero.grupo == 1 then return "tanque" end
  if primero.resp == "os" then return "segunda" end
  return "puntos"
end
