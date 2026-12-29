-------------------------------------------------------------------------------
-- Oathbound · Firma de las bandas del calendario
--
-- Para qué: el calendario se puede pasar de miembro a miembro cuando no hay oficiales conectados (Sync.lua), pero
-- los mensajes de addon no van firmados, así que un addon trucado podría reenviar una banda inventada «de parte
-- de un oficial». Con esto, cada banda (crearla, cambiarla, cancelarla) lleva una firma de su autor que cualquiera
-- puede comprobar, y lo que no la traiga válida no se enseña.
--
-- Cómo: firmas de un solo uso hechas solo con un resumen criptográfico (SHA-256), sin números grandes:
--   · Winternitz (16 valores por trozo): 20 trozos del resumen del apunte + 3 de control = 23 cadenas.
--   · Un árbol de Merkle de 64 hojas junta 64 claves de un solo uso bajo una sola «raíz» (la clave pública).
-- La raíz viaja en el saludo del oficial. El juego garantiza quién envía un mensaje, así que una raíz solo se
-- acepta si llega directamente de alguien que es oficial según su rango en la hermandad. Quien nunca ha
-- coincidido con ese oficial no puede comprobar sus bandas prestadas y, por tanto, no las ve hasta coincidir.
-- Las firmas se guardan aparte (g.firmas); el libro y su formato no cambian.
-------------------------------------------------------------------------------
local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L

-------------------------------------------------------------------------------
-- SHA-256 (un solo algoritmo estándar; los bancos de prueba pueden dar uno más rápido en OathboundSha256)
-------------------------------------------------------------------------------
local band, bor, bxor, bnot, rshift, lshift = bit and bit.band, bit and bit.bor, bit and bit.bxor, bit and bit.bnot, bit and bit.rshift, bit and bit.lshift
local M32 = 4294967296
local K256 = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}
local function rotr(x, n) return bor(rshift(x, n), lshift(x, 32 - n)) % M32 end

local function Sha256Lua(msg)
  local largo = #msg
  msg = msg .. "\128" .. string.rep("\0", (55 - largo) % 64)
  local bits = largo * 8
  msg = msg .. string.char(0, 0, 0, 0, math.floor(bits / 16777216) % 256, math.floor(bits / 65536) % 256, math.floor(bits / 256) % 256, bits % 256)
  local h0, h1, h2, h3, h4, h5, h6, h7 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
  local w = {}
  for bloque = 1, #msg, 64 do
    for i = 0, 15 do
      local a, b, c, d = string.byte(msg, bloque + i * 4, bloque + i * 4 + 3)
      w[i + 1] = a * 16777216 + b * 65536 + c * 256 + d
    end
    for i = 17, 64 do
      local x, y = w[i - 15], w[i - 2]
      local s0 = bxor(rotr(x, 7), rotr(x, 18), rshift(x, 3)) % M32
      local s1 = bxor(rotr(y, 17), rotr(y, 19), rshift(y, 10)) % M32
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % M32
    end
    local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
    for i = 1, 64 do
      local s1 = bxor(rotr(e, 6), rotr(e, 11), rotr(e, 25)) % M32
      local ch = bxor(band(e, f), band(bnot(e), g)) % M32
      local t1 = (h + s1 + ch + K256[i] + w[i]) % M32
      local s0 = bxor(rotr(a, 2), rotr(a, 13), rotr(a, 22)) % M32
      local maj = bxor(band(a, b), band(a, c), band(b, c)) % M32
      local t2 = (s0 + maj) % M32
      h = g; g = f; f = e; e = (d + t1) % M32; d = c; c = b; b = a; a = (t1 + t2) % M32
    end
    h0 = (h0 + a) % M32; h1 = (h1 + b) % M32; h2 = (h2 + c) % M32; h3 = (h3 + d) % M32
    h4 = (h4 + e) % M32; h5 = (h5 + f) % M32; h6 = (h6 + g) % M32; h7 = (h7 + h) % M32
  end
  return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end
FL.Sha256Lua = Sha256Lua

function FL.Sha256(s)
  if OathboundSha256 then return OathboundSha256(s) end
  return Sha256Lua(s)
end

-------------------------------------------------------------------------------
-- Trabajo a ratos: una pasada del resumen en el Lua del juego cuesta en torno a una décima de milisegundo; comprobar
-- una firma son unas 200, y crear una clave, 22.000. Seguidas congelarían la imagen, así que todo va en una cola que
-- gasta como mucho PRESUPUESTO ms por fotograma y se para en combate.
-------------------------------------------------------------------------------
local PRESUPUESTO = 1.5
local reloj = debugprofilestop   -- sin reloj (bancos de prueba) se hace todo seguido
local cola, hilo, alAcabar, tic = {}, nil, nil, nil
local enHilo, hasta = false, 0

-- Resumen corto que usa todo lo demás: 80 bits (20 cifras hexadecimales).
local function H(s)
  if enHilo and reloj() > hasta then coroutine.yield() end
  return FL.Sha256(s):sub(1, 20)
end

-- Avanza la cola durante un presupuesto. Devuelve true si queda algo por hacer.
local function Trabajar()
  hasta = reloj() + PRESUPUESTO
  repeat
    if not hilo then
      local t = table.remove(cola, 1)
      if not t then return false end
      hilo, alAcabar = coroutine.create(t[1]), t[2]
    end
    enHilo = true
    local ok, res = coroutine.resume(hilo)
    enHilo = false
    if not ok or coroutine.status(hilo) == "dead" then
      local fin = alAcabar
      hilo, alAcabar = nil, nil
      if not ok then FL.Diag("firma", tostring(res)); res = nil end
      local bien, err = pcall(fin, res)
      if not bien then FL.Diag("firma", tostring(err)) end
    end
  until reloj() > hasta
  return hilo ~= nil or cola[1] ~= nil
end

-- fn hace la cuenta (solo resúmenes, sin tocar nada más) y fin(resultado) la aprovecha; nil = no se pudo.
local function Encargar(fn, fin)
  if not reloj then fin(fn()) return end
  cola[#cola + 1] = { fn, fin }
  if tic then return end
  tic = C_Timer.NewTicker(0, function()
    if InCombatLockdown() then return end
    if not Trabajar() then tic:Cancel(); tic = nil end
  end)
end

-------------------------------------------------------------------------------
-- Winternitz + Merkle
-------------------------------------------------------------------------------
local HOJAS, ALTURA, CADENAS, TOPE = 64, 6, 23, 15
FL.FIRMA_HOJAS = HOJAS

-- 20 valores de 0 a 15 del resumen + 3 de control (así no se puede «subir» un trozo sin «bajar» otro)
local function Trozos(texto)
  local d = H("OB1|" .. texto)
  local t, suma = {}, 0
  for i = 1, 20 do
    local n = tonumber(d:sub(i, i), 16)
    t[i] = n; suma = suma + (TOPE - n)
  end
  t[21] = math.floor(suma / 256) % 16; t[22] = math.floor(suma / 16) % 16; t[23] = suma % 16
  return t
end

-- avanza una cadena «pasos» eslabones desde la posición «desde»
local function Cadena(x, hoja, i, desde, pasos)
  for j = desde + 1, desde + pasos do x = H("c|" .. hoja .. "|" .. i .. "|" .. j .. "|" .. x) end
  return x
end
local function Secreto(semilla, hoja, i) return H("s|" .. semilla .. "|" .. hoja .. "|" .. i) end

local function PublicaDeHoja(semilla, hoja)
  local p = {}
  for i = 1, CADENAS do p[i] = Cadena(Secreto(semilla, hoja, i), hoja, i, 0, TOPE) end
  return H("h|" .. hoja .. "|" .. table.concat(p))
end

local function Nodo(a, b) return H("n|" .. a .. b) end

-- niveles del árbol a partir de las 64 hojas: niveles[1] = hojas ... niveles[7] = { raíz }
local function Arbol(hojas)
  local niveles = { hojas }
  for n = 1, ALTURA do
    local abajo, arriba = niveles[n], {}
    for i = 1, #abajo, 2 do arriba[#arriba + 1] = Nodo(abajo[i], abajo[i + 1]) end
    niveles[n + 1] = arriba
  end
  return niveles
end

-- Firma de un texto con la hoja número «hoja» (1..64): "hoja.cadenas.camino"
local function Firmar(clave, hoja, texto)
  local t = Trozos(texto)
  local s = {}
  for i = 1, CADENAS do s[i] = Cadena(Secreto(clave.semilla, hoja, i), hoja, i, 0, t[i]) end
  local niveles = Arbol(clave.hojas)
  local camino, pos = {}, hoja
  for n = 1, ALTURA do
    local hermano = (pos % 2 == 1) and pos + 1 or pos - 1
    camino[n] = niveles[n][hermano]
    pos = math.floor((pos + 1) / 2)
  end
  return hoja .. "." .. table.concat(s) .. "." .. table.concat(camino)
end

-- ¿La firma corresponde a ese texto bajo esa raíz?
local function Comprobar(texto, firma, raiz)
  local hoja, cad, cam = tostring(firma or ""):match("^(%d+)%.(%x+)%.(%x+)$")
  hoja = tonumber(hoja)
  if not hoja or hoja < 1 or hoja > HOJAS or #cad ~= CADENAS * 20 or #cam ~= ALTURA * 20 then return false end
  local t = Trozos(texto)
  local p = {}
  for i = 1, CADENAS do p[i] = Cadena(cad:sub((i - 1) * 20 + 1, i * 20), hoja, i, t[i], TOPE - t[i]) end
  local x = H("h|" .. hoja .. "|" .. table.concat(p))
  local pos = hoja
  for n = 1, ALTURA do
    local hermano = cam:sub((n - 1) * 20 + 1, n * 20)
    if pos % 2 == 1 then x = Nodo(x, hermano) else x = Nodo(hermano, x) end
    pos = math.floor((pos + 1) / 2)
  end
  return x == raiz
end
FL.FirmaComprobar = Comprobar

-------------------------------------------------------------------------------
-- Mi clave (por personaje, guardada en los datos del addon de esta cuenta)
-------------------------------------------------------------------------------
local generando
local pendientes = {}   -- ids de bandas mías que esperan a que la clave esté lista

local function MiClave()
  local db = FL.db
  if not db then return nil end
  db.claves = db.claves or {}
  return db.claves[FL.Yo()]
end

function FL.MiRaiz()
  local k = MiClave()
  return k and k.raiz or nil
end

local function Guardadas()
  local g = FL.G()
  if not g then return nil end
  g.firmas = g.firmas or {}
  g.raices = g.raices or {}
  return g
end

local FirmarPendientes

-- Genera la clave en la cola (unas 22.000 pasadas del resumen): cerca de un minuto a ratos, sin tirones.
function FL.PrepararClave()
  if generando or not FL.db or not FL.G() or not FL.EsOficial() then return end
  if not (bit or OathboundSha256) then return end
  local k = MiClave()
  if k and k.raiz and (k.sig or 1) <= HOJAS then FirmarPendientes(); return end
  generando = true
  local yo = FL.Yo()
  local semilla = H(table.concat({ yo, time(), GetTime(), math.random(1, 2147483646), math.random(1, 2147483646), tostring({}), tostring(debugprofilestop and debugprofilestop() or 0) }, "|"))
    .. H(tostring(math.random()) .. "|" .. tostring({}) .. "|" .. time())
  Encargar(function()
    local hojas = {}
    for hoja = 1, HOJAS do hojas[hoja] = PublicaDeHoja(semilla, hoja) end
    return { semilla = semilla, hojas = hojas, sig = 1, raiz = Arbol(hojas)[ALTURA + 1][1] }
  end, function(nueva)
    generando = nil
    if not nueva then return end
    nueva.t = time()
    FL.db.claves = FL.db.claves or {}
    FL.db.claves[yo] = nueva
    FL.Diag("claveCreada")
    FirmarPendientes()
    if FL.Hola then FL.Hola(true) end   -- que los conectados aprendan ya la raíz nueva
  end)
end

-- Firma un apunte mío del calendario y la reparte.
local firmando = {}   -- ids ya en la cola
local function FirmarUno(id)
  local g = Guardadas()
  local k = MiClave()
  local e = g and g.libro[id]
  if not e or e.a ~= FL.Yo() or e.k ~= "evento" or g.firmas[id] or firmando[id] then return true end
  if not k or not k.raiz then return false end
  if (k.sig or 1) > HOJAS then FL.db.claves[FL.Yo()] = nil; return false end   -- clave gastada: se hace otra
  local hoja = k.sig or 1
  k.sig = hoja + 1
  local texto = FL.Serializar(e)
  firmando[id] = true
  Encargar(function() return Firmar(k, hoja, texto) end, function(f)
    firmando[id] = nil
    if not f then return end
    g.firmas[id] = f
    FL.Mandar("CF", FL.Esc(id) .. "^" .. f, "GUILD")
    FL.Diag("firmados")
  end)
  return true
end

FirmarPendientes = function()
  local g = Guardadas()
  if not g or not FL.EsOficial() then return end
  -- las bandas próximas que creé antes de tener clave (o con una versión anterior) se firman ahora
  local limite = time() - 86400
  local cuando = {}
  for _, e in pairs(g.libro) do if e.k == "evento" then local id = e.x or e.id; if (e.l or 0) > (cuando[id] or 0) then cuando[id] = e.l or 0 end end end
  for id, e in pairs(g.libro) do
    if e.k == "evento" and e.a == FL.Yo() and not g.firmas[id] and (cuando[e.x or e.id] or 0) > limite then pendientes[id] = true end
  end
  local n = 0
  for id in pairs(pendientes) do
    if n >= 12 then break end
    if FirmarUno(id) then pendientes[id] = nil; n = n + 1 else break end
  end
  local k = MiClave()
  if next(pendientes) and (not k or not k.raiz) then FL.PrepararClave() end
end

function FL.FirmarEvento(id)
  pendientes[id] = true
  local k = MiClave()
  if k and k.raiz and (k.sig or 1) <= HOJAS then FirmarPendientes() else FL.PrepararClave() end
end

-- Cada banda que apunto yo se firma sola.
local Apuntar = FL.Apuntar
function FL.Apuntar(campos)
  local e, err = Apuntar(campos)
  if e and e.k == "evento" and not FL.modoPrueba then pcall(FL.FirmarEvento, e.id) end
  return e, err
end

-------------------------------------------------------------------------------
-- Raíces de los demás y comprobación
-------------------------------------------------------------------------------
local comprobadas = {}   -- id .. firma -> true/false; "cola" mientras se comprueba (unas 200 pasadas del resumen)

-- Solo se llama con una raíz que ha llegado DIRECTAMENTE de «de» (en su saludo). Vale si hoy es oficial.
function FL.AprenderRaiz(de, raiz)
  local g = Guardadas()
  if not g or type(raiz) ~= "string" or #raiz ~= 20 or not raiz:match("^%x+$") then return end
  if not FL.rosterListo or not FL.EsOficial(de) then return end
  local l = g.raices[de] or {}
  for _, r in ipairs(l) do if r == raiz then return end end
  table.insert(l, 1, raiz)
  while #l > 3 do table.remove(l) end   -- puede jugar desde más de un ordenador: hasta tres claves
  g.raices[de] = l
  comprobadas = {}
  if FL.Sucio then FL.Sucio(true) end
end

function FL.GuardarFirma(id, firma)
  local g = Guardadas()
  if not g or type(id) ~= "string" or type(firma) ~= "string" or #firma > 700 or g.firmas[id] then return end
  local n = 0
  for _ in pairs(g.firmas) do n = n + 1 end
  if n >= 400 then return end
  g.firmas[id] = firma
  if FL.Sucio then FL.Sucio(true) end
end

-- ¿Este apunte de banda lo firmó de verdad su autor, y su autor es oficial hoy según el juego?
function FL.FirmaValida(e)
  local g = Guardadas()
  if not g or not e or not FL.rosterListo or not FL.EsOficial(e.a) then return false end
  local f = g.firmas[e.id]
  if not f then return false end
  local raices = e.a == FL.Yo() and { FL.MiRaiz() } or g.raices[e.a]
  if not raices or #raices == 0 then return false end
  local k = e.id .. "|" .. f .. "|" .. table.concat(raices, ",")
  if comprobadas[k] == nil then
    if not reloj and InCombatLockdown() then return false end
    local texto = FL.Serializar(e)
    local tabla, lista = comprobadas, { unpack(raices) }
    tabla[k] = "cola"
    local ya = false
    Encargar(function()
      for _, r in ipairs(lista) do if Comprobar(texto, f, r) then return true end end
      return false
    end, function(bien)
      tabla[k] = bien or false
      if ya and bien and tabla == comprobadas then FL.Sucio(true) end   -- ya se sabe que vale: se vuelve a pintar con ella
    end)
    ya = true
  end
  return comprobadas[k] == true
end

-------------------------------------------------------------------------------
-- Firmar y comprobar un texto cualquiera (lo usa el libro firmado de Sync.lua)
-------------------------------------------------------------------------------
FL.FirmaEncargar = Encargar
FL.FirmaH = H

-- Firma «texto» con la siguiente hoja de mi clave. fin(firma), o fin(nil) si aún no hay clave (se prepara sola).
function FL.FirmarTexto(texto, fin)
  local k = MiClave()
  if k and k.raiz and (k.sig or 1) > HOJAS then FL.db.claves[FL.Yo()] = nil; k = nil end   -- clave gastada: se hace otra
  if not k or not k.raiz then pcall(FL.PrepararClave); fin(nil) return end
  local hoja = k.sig or 1
  k.sig = hoja + 1
  Encargar(function() return Firmar(k, hoja, texto) end, fin)
end

-- ¿Firmó «autor» ese texto? Solo vale si hoy es oficial según el juego y conozco su raíz de su propia mano. fin(true/false).
function FL.ComprobarTexto(texto, firma, autor, fin)
  local g = Guardadas()
  if not g or not FL.rosterListo or not FL.EsOficial(autor) or type(firma) ~= "string" or #firma > 700 then fin(false) return end
  local raices = autor == FL.Yo() and { FL.MiRaiz() } or g.raices[autor]
  if not raices or #raices == 0 then fin(false) return end
  local lista = { unpack(raices) }
  Encargar(function()
    for _, r in ipairs(lista) do if Comprobar(texto, firma, r) then return true end end
    return false
  end, function(bien) fin(bien == true) end)
end

-- Limpieza: firmas de apuntes que ya no tengo ni en el libro ni prestados.
function FL.LimpiarFirmas()
  local g = Guardadas()
  if not g then return end
  for id in pairs(g.firmas) do
    if not g.libro[id] and not (g.prov and g.prov[id]) then g.firmas[id] = nil end
  end
end

FL.Evento("PLAYER_ENTERING_WORLD", function()
  -- los oficiales preparan su clave al entrar, para que su raíz vaya en el saludo cuanto antes
  C_Timer.After(20, function() pcall(FL.PrepararClave); pcall(FirmarPendientes) end)
end)
