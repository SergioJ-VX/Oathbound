-- Oathbound: sincronización por el canal de addons de la hermandad.
-- Mensajes: H (hola: resumen del libro), Q (pedir apuntes de un autor), E (apuntes), F (ficha), PF (pedir fichas),
-- PR, FR, FN, FA (fichas de relevo: cualquiera pasa las que le faltan a quien entra tarde),
-- RC (consumibles propios, de cada jugador a la banda), RP (menciones de un jefe, del oficial que midió a la hermandad),
-- y los del reparto en banda (LP, LR, LE, LC: ver Reparto.lua).
-- Solo se aceptan apuntes que manda un oficial o administrador; los demás miembros leen pero no reenvían.
-- Nada se manda en combate: los mensajes esperan en una cola con límite de ritmo.

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L

local MAX = 250
local cola = {}
local fichas = 8          -- mensajes que se pueden mandar seguidos
local ultimoRelleno = 0
local secuencia = (time() * 37) % 46656   -- no empieza en 0: tras un /reload no repite los números de los mensajes de antes
local trozos = {}         -- remitente..id -> { n, partes, t }
local pedidos = {}        -- autor -> { t, n, de }: cuándo se pidió, a quién y cuántos decía tener
local esperados = {}      -- autor -> { n, de }: cuántos apuntes suyos tiene el que más y quién es (según los holas)
local pedidosTodo = {}    -- autor|remitente -> momento en que se le pidió el historial completo
local reintentos = {}     -- autor|remitente -> veces que se ha insistido en pedir el historial completo
local recibidos = {}      -- autor -> momento en que llegó el último apunte suyo de un oficial
local PedirTodo
local enVano = {}         -- autor -> { tengo, veces, t }: historiales enteros pedidos sin ganar ningún apunte
local llegados = {}       -- autor -> momento en que llegó de un oficial algún apunte suyo, nuevo o repetido
local TextoHola
local enEspera = {}       -- mensajes recibidos antes de leer la hermandad

FL.versiones = {}         -- clave -> versión del addon que ha dicho hola

local function Enviar(texto, canal, destino)
  local f = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
  local ok, r = pcall(f, FL.PREFIJO, texto, canal, destino)
  if not ok then FL.Diag("envioError", tostring(r)); return false, false end
  if r == nil or r == true or r == 0 then return true end
  -- 3 y 8 = el juego frena los mensajes (se reintenta); cualquier otro código (sin grupo, canal inválido) no se arregla esperando
  -- 9 = error general (pasa al entrar o salir de una pantalla de carga): se reintenta unas pocas veces
  return false, (r == false or r == 3 or r == 8 or r == 9), r
end

local function Procesar()
  local ahora = GetTime()
  -- ritmo sostenido de un mensaje cada 0,3 s (unos 800 bytes/s, lo que admite el chat de addons), con ráfagas de 8
  fichas = math.min(8, fichas + (ahora - ultimoRelleno) / 0.3 + 1e-6)   -- el 1e-6 evita que 0,3/0,3 se quede en 0,99999
  ultimoRelleno = ahora
  if InCombatLockdown() then return end
  while fichas >= 1 and #cola > 0 do
    local m = cola[1]
    local bien, reintentar, codigo = Enviar(m.texto, m.canal, m.destino)
    if bien then
      table.remove(cola, 1)
      fichas = fichas - 1
      FL.Diag("enviados")
    else
      m.intentos = (m.intentos or 0) + 1
      -- El juego puede frenar los mensajes de addon (unos 10 de golpe y 1 por segundo): se espera cerca de un segundo
      -- y se vuelve a intentar; solo se tira tras 20 intentos seguidos.
      if m.intentos > 20 or (codigo == 9 and m.intentos > 5) or not reintentar then
        table.remove(cola, 1)
        FL.Diag("descartados", (m.canal or "?") .. " " .. tostring(m.destino) .. " " .. m.texto:sub(1, 12) .. " codigo=" .. tostring(codigo) .. " intentos=" .. m.intentos)
        FL.Diag("descartado:" .. tostring(codigo))
      end
      fichas = -2
      break
    end
  end
end

C_Timer.NewTicker(0.3, function() if #cola == 0 then return end local ok, err = pcall(Procesar) if not ok then FL.Diag("cola", tostring(err)) end end)

-- Parte un mensaje lógico en trozos de 250 bytes: tipo:id:i:n:datos
function FL.Mandar(tipo, datos, canal, destino)
  if canal == "GUILD" and not IsInGuild() then return end
  if (canal == "RAID" and not IsInRaid()) then canal = IsInGroup() and "PARTY" or nil end
  if not canal then return end
  secuencia = (secuencia + 1) % 46656
  local id = string.format("%x", secuencia)
  local cabeza = tipo .. ":" .. id .. ":"
  local hueco = MAX - #cabeza - 8
  -- trozos de como mucho «hueco» bytes, sin partir un carácter UTF-8 por la mitad
  local partes, desde = {}, 1
  repeat
    local fin = math.min(desde + hueco - 1, #datos)
    if fin < #datos then
      local b = string.byte(datos, fin + 1)
      while fin > desde and b and b >= 128 and b < 192 do fin = fin - 1; b = string.byte(datos, fin + 1) end
    end
    partes[#partes + 1] = string.sub(datos, desde, fin)
    desde = fin + 1
  until desde > #datos
  local n = #partes
  -- lo del reparto (L…) pasa por delante de las fichas que haya en cola: nadie espera un minuto para pedir un objeto
  local pos = #cola + 1
  if tipo:sub(1, 1) == "L" then
    for i = 2, #cola do if rawget(cola[i], "ficha") then pos = i break end end
  end
  local esFicha = (tipo == "FR" or tipo == "F") or nil
  for i = 1, n do
    table.insert(cola, pos + i - 1, { texto = cabeza .. i .. ":" .. n .. ":" .. partes[i], canal = canal, destino = destino, ficha = esFicha })
  end
end

TextoHola = function()
  local l = { FL.Esc(FL.VersionRed()) }
  for a, x in pairs(FL.Resumen()) do l[#l + 1] = FL.Esc(a) .. "," .. x.n .. "," .. x.ult .. "," .. x.h end
  -- la raíz de mi clave de firma (solo oficiales): las versiones anteriores ignoran este trozo
  local raiz = FL.MiRaiz and FL.EsOficial() and FL.MiRaiz()
  if raiz then l[#l + 1] = "K=" .. raiz end
  -- la hora de mi ficha (la de su último cambio): quien tenga una más vieja me la pide. Así una ficha que se perdió
  -- por el camino se repone sola con el saludo de cada cuarto de hora, sin mandar nada si todos la tienen.
  local g = FL.G()
  local mia = g and g.fichas[FL.Yo()]
  if mia and mia.t then l[#l + 1] = "F=" .. mia.t end
  -- libro firmado: de cuándo es el manifiesto más reciente que tengo, y cuántos apuntes (sin inscripciones) de cada autor
  local tm = FL.ManifiestoT and FL.ManifiestoT()
  if tm then l[#l + 1] = "M=" .. tm end
  if FL.CuantosSin then
    local s = {}
    for a, n in pairs(FL.CuantosSin()) do s[#s + 1] = FL.Esc(a) .. ":" .. n end
    if #s > 0 and #s <= 40 then table.sort(s); l[#l + 1] = "S=" .. table.concat(s, ",") end
  end
  return table.concat(l, ";")
end

local ultimoHola = -1e9
function FL.Hola(forzar)
  if not FL.G() then return end
  ultimoHola = GetTime()
  FL.Mandar("H", TextoHola(), "GUILD")
end

function FL.EnviarApuntes(lista, canal, destino)
  local bloque = {}
  local largo = 0
  local function Vaciar()
    if #bloque > 0 then FL.Mandar("E", table.concat(bloque, "`"), canal or "GUILD", destino) end
    bloque = {}; largo = 0
  end
  -- Cada mensaje cabe en un solo trozo siempre que se puede (un apunte largo va solo, en los trozos que necesite). Un
  -- mensaje partido en cuatro se pierde entero si falla uno de los cuatro; así lo que llega, llega, y un reintento
  -- solo tiene que traer lo que faltó.
  -- (un historial largo sigue yendo en bloques grandes: aprovechan cada trozo entero y tarda un tercio menos)
  local tope = #lista > 40 and 900 or 225
  for _, e in ipairs(lista) do
    local s = FL.Serializar(e)
    if largo + #s > tope then Vaciar() end
    bloque[#bloque + 1] = s
    largo = largo + #s + 1
  end
  Vaciar()
end

function FL.EnviarFicha(f, canal, destino)
  FL.Mandar("F", FL.SerializarFicha(f), canal or "GUILD", destino)
end

-------------------------------------------------------------------------------
-- Recibir
-------------------------------------------------------------------------------
local Atender

local respondidos = {}     -- remitente -> momento en que le contestamos con nuestro hola
local devueltos = {}       -- remitente -> momento en que le devolvimos nuestro resumen tras recibir apuntes suyos
FL.sincro = { pedidos = pedidos, esperados = esperados, pedidosTodo = pedidosTodo, respondidos = respondidos, devueltos = devueltos, trozos = trozos, cola = cola }   -- para diagnóstico

-- Mi resumen del libro, como texto del mensaje H.
-- Pide el historial completo de un autor si aún tengo menos apuntes suyos de los que alguien dijo tener.
-- Se lo pide a quien más tenía (si sigue siendo oficial), no a cualquiera.
PedirTodo = function(a, de)
  local tengo = FL.Cuantos(a)
  local ahora = GetTime()
  local esp = esperados[a]
  if not esp or tengo >= esp.n then
    for k in pairs(reintentos) do if k:sub(1, #a + 1) == a .. "|" then reintentos[k] = nil end end
    return
  end
  local quien = (FL.EsOficial(esp.de) and esp.de) or de
  if not quien then return end
  local k = a .. "|" .. quien
  if pedidosTodo[k] and ahora - pedidosTodo[k] < 120 then return end
  -- Si ya pedí su historial entero varias veces y sigo con los mismos apuntes, lo que falta no me lo van a dar (un
  -- apunte que esta versión no admite, o uno estropeado en el libro del otro): se espera cada vez más antes de
  -- volver a pedirlo, en vez de hacer que un oficial reenvíe todo el historial con cada saludo.
  local v = enVano[a]
  if v and v.tengo ~= tengo then v = nil; enVano[a] = nil end
  if v and v.veces >= 6 and ahora - v.t < math.min(14400, 600 * 2 ^ (v.veces - 6)) then FL.Diag("pedidosEnVano", a); return end
  -- si siguen llegando apuntes suyos (un historial largo tarda minutos), no se vuelve a pedir todavía
  if recibidos[a] and ahora - recibidos[a] < 45 then C_Timer.After(45, function() PedirTodo(a, de) end) return end
  pedidosTodo[k] = ahora
  -- solo cuenta como «en vano» si desde la última petición llegaron apuntes suyos (la respuesta no se perdió) y no gané nada
  local llego = v and llegados[a] and llegados[a] > v.t
  enVano[a] = { tengo = tengo, veces = (v and v.veces or 0) + (llego and 1 or 0), t = ahora }
  FL.Mandar("Q", FL.Esc(a) .. ",-1", "WHISPER", quien)
  FL.Diag("pedidosTodo")
  -- Si la respuesta se pierde (él acababa de servirlo a la hermandad, o se desconectó), se insiste un par de veces
  -- mientras siga conectado, en vez de esperar al hola del cuarto de hora.
  reintentos[k] = (reintentos[k] or 0) + 1
  if reintentos[k] <= 3 then
    C_Timer.After(125, function()
      local m = FL.roster and FL.roster[quien]
      if m and m.conectado == false then return end
      PedirTodo(a, de)
    end)
  end
end

-------------------------------------------------------------------------------
-- Aviso de versión nueva. Cada addon dice su versión al saludar. Si DOS personas de la hermandad (sin contar al
-- maestro, que prueba versiones antes de publicarlas) llevan una más reciente que la mía, hay versión nueva publicada.
-------------------------------------------------------------------------------
local function Trozos(v)
  local a, b, c, d = tostring(v or ""):match("^(%d+)%.(%d+)%.?(%d*)%.?(%d*)")
  if not a then return nil end
  return tonumber(a), tonumber(b), tonumber(c) or 0, tonumber(d) or 0   -- d = revisión interna (0 si no la trae)
end

-- 1 si a es más reciente que b, -1 si es más vieja, 0 si son iguales o no se entienden
function FL.CompararVersion(a, b)
  local a1, a2, a3, a4 = Trozos(a)
  local b1, b2, b3, b4 = Trozos(b)
  if not a1 or not b1 then return 0 end
  if a1 ~= b1 then return a1 > b1 and 1 or -1 end
  if a2 ~= b2 then return a2 > b2 and 1 or -1 end
  if a3 ~= b3 then return a3 > b3 and 1 or -1 end
  if a4 ~= b4 then return a4 > b4 and 1 or -1 end
  return 0
end

local avisada
function FL.VersionNueva()
  local g = FL.G()
  if not g or not g.verVistas then return nil end
  local mejor
  for ver, quien in pairs(g.verVistas) do
    if FL.CompararVersion(ver, FL.VersionRed()) <= 0 then
      g.verVistas[ver] = nil
    else
      local n = 0
      for clave in pairs(quien) do
        local m = FL.roster[clave]
        if not FL.rosterListo or (m and m.rango ~= 0) then n = n + 1 end
      end
      -- quien lleva una todavía más reciente también cuenta como «ya no lleva la mía»
      if n >= 2 and (not mejor or FL.CompararVersion(ver, mejor) > 0) then mejor = ver end
    end
  end
  return mejor
end

local function AnotarVersion(de, ver)
  FL.versiones[de] = ver
  local g = FL.G()
  if not g or de == FL.Yo() or FL.CompararVersion(ver, FL.VersionRed()) <= 0 then return end
  if FL.rosterListo and not FL.roster[de] then return end
  g.verVistas = g.verVistas or {}
  -- una persona cuenta una sola vez, en la versión más reciente que se le ha visto
  for v, quien in pairs(g.verVistas) do if v ~= ver then quien[de] = nil end end
  g.verVistas[ver] = g.verVistas[ver] or {}
  g.verVistas[ver][de] = true
  local nueva = FL.VersionNueva()
  if nueva and avisada ~= nueva then
    avisada = nueva
    if FL.VersionVisible(nueva) == FL.VERSION then   -- mismo número, copia más reciente: se dice por su revisión
      FL.Msg((L["Hay una actualización de Oathbound (%s; tú llevas la %s). Descárgala en el canal botin del Discord."]):format(FL.VersionCompleta(nueva), FL.VersionCompleta()))
    else
      FL.Msg((L["Hay una versión nueva de Oathbound (%s; tú llevas la %s). Descárgala en el canal botin del Discord."]):format(FL.VersionVisible(nueva), FL.VERSION))
    end
    if FL.Refrescar then FL.Refrescar() end
  end
end

-- Libro atrasado: alguien de la hermandad ha dicho hace poco tener más apuntes de un oficial de los que tengo yo.
local masQueYo = {}        -- autor -> { n, t, de }
local avisadoAtraso = false
local avisadosViejo = {}   -- remitente -> momento en que le dije (siendo miembro) que su libro es más viejo que el mío
function FL.LibroAtrasado()
  local ahora = GetTime()
  for a, v in pairs(masQueYo) do
    local tengo = v.sin and FL.CuantosSin(a) or FL.Cuantos(a)
    if tengo >= v.n or ahora - v.t > 2400 then masQueYo[a] = nil
    else return true, a, v.n - tengo end
  end
  avisadoAtraso = false
  return false
end

local function AlHola(datos, de)
  local p = FL.Partir(datos, ";")
  AnotarVersion(de, FL.Desesc(p[1] or "?"))
  local mio = FL.Resumen()
  local ahora = GetTime()
  local suyo = {}
  local suManif, sinSuyo   -- de la 1.0.0.25 en adelante: hora de su manifiesto y apuntes sin inscripciones por autor
  for i = 2, #p do
    local a, n, ult, h = p[i]:match("^(.-),(%d+),(%d+),(%d+)$")
    if a then suyo[FL.Desesc(a)] = { n = tonumber(n), ult = tonumber(ult), h = tonumber(h) } end
    -- su raíz de firma: llega de su mano (el juego garantiza el remitente), así que vale si es oficial
    local raiz = p[i]:match("^K=(%x+)$")
    if raiz and FL.AprenderRaiz then FL.AprenderRaiz(de, raiz) end
    local tm = tonumber(p[i]:match("^M=(%d+)$"))
    if tm then suManif = tm end
    local ss = p[i]:match("^S=(.*)$")
    if ss then
      sinSuyo = {}
      for _, x in ipairs(FL.Partir(ss, ",")) do
        local a, n = x:match("^(.-):(%d+)$")
        if a then sinSuyo[FL.Desesc(a)] = tonumber(n) end
      end
    end
    local tf = tonumber(p[i]:match("^F=(%d+)$"))
    if tf and FL.EnHermandad(de) then
      local g = FL.G()
      local f = g and g.fichas[de]
      if g and (not f or not f.t or f.t < tf) then
        -- me falta su ficha o tengo una más vieja: se la pido a él, tras una espera al azar por si llega sola
        C_Timer.After(1 + math.random() * 9, function()
          local f2 = g.fichas[de]
          if not f2 or not f2.t or f2.t < tf then FL.Mandar("PF", "", "WHISPER", de) end
        end)
      end
    end
  end
  -- Si soy oficial y al otro le falta algo de lo mío, le contesto con mi resumen para que me lo pida.
  if FL.EsOficial() and (not respondidos[de] or ahora - respondidos[de] > 60) then
    for a, m in pairs(mio) do
      local s = suyo[a]
      if not s or s.n < m.n or (s.n == m.n and s.h ~= m.h) then
        respondidos[de] = ahora
        FL.Mandar("H", TextoHola(), "WHISPER", de)
        break
      end
    end
  end
  -- Si soy miembro y el que saluda tiene menos apuntes que yo, le contesto con mi resumen (a él solo, tras una espera
  -- al azar): no puedo pasarle el libro, pero así sabe enseguida que el suyo es viejo aunque no haya oficiales.
  if not FL.EsOficial() and FL.EnHermandad(de) and (not avisadosViejo[de] or ahora - avisadosViejo[de] > 600) then
    for a, m in pairs(mio) do
      local s = suyo[a]
      if FL.EsOficial(a) and (not s or s.n < m.n) then
        avisadosViejo[de] = ahora
        C_Timer.After(2 + math.random() * 18, function() FL.Mandar("H", TextoHola(), "WHISPER", de) end)
        break
      end
    end
  end
  -- Si soy miembro y a un oficial le falta alguna inscripción mía (me apunté sin oficiales conectados, o se perdió
  -- el mensaje), se la mando yo: nadie más puede servirla, porque los miembros no reenvían apuntes ajenos.
  if not FL.EsOficial() and FL.EsOficial(de) then
    local yo = FL.Yo()
    local m, s = mio[yo], suyo[yo]
    if m and (not s or s.n < m.n) and (not respondidos[de] or ahora - respondidos[de] > 60) then
      respondidos[de] = ahora
      local l = {}
      for _, e in ipairs(FL.Ordenados()) do if e.a == yo and e.k == "inscr" then l[#l + 1] = e end end
      while #l > 40 do table.remove(l, 1) end
      if #l > 0 then FL.EnviarApuntes(l, "WHISPER", de); FL.Diag("inscrReenviadas") end
    end
  end
  if FL.EsAdmin(de) and FL.VaciarPendientes then FL.VaciarPendientes(de) end
  -- ¿Voy atrasado? El saludo de cualquiera de la hermandad dice cuántos apuntes tiene de cada oficial. De un miembro no
  -- se acepta el libro (solo de oficiales), pero si él tiene más que yo sé que el mío es viejo aunque no haya ningún
  -- oficial conectado para ponerme al día. Solo es un aviso: no cambia nada del libro.
  if FL.EnHermandad(de) then
    if suManif and FL.AlManifiestoAjeno then FL.AlManifiestoAjeno(suManif, de) end
    for a, x in pairs(suyo) do
      -- (si dice cuántos tiene sin contar inscripciones, se compara eso: las inscripciones de un oficial no son «libro
      -- atrasado» y me llegan por el calendario prestado)
      local n, tengo, sin = x.n, FL.Cuantos(a), nil
      if sinSuyo then n, tengo, sin = sinSuyo[a] or 0, FL.CuantosSin(a), true end
      if n > tengo and (FL.EsOficial(a) or FL.EsOficial(de)) then
        local v = masQueYo[a]
        if not v or n >= v.n or sin then masQueYo[a] = { n = n, t = ahora, de = de, sin = sin } end
      end
    end
    if FL.LibroAtrasado() and not avisadoAtraso and FL.EsOficial() then
      avisadoAtraso = true
      -- se da un minuto: si hay un oficial conectado, para entonces ya estará al día y no hace falta decir nada
      C_Timer.After(75, function()
        if FL.LibroAtrasado() then
          FL.Msg(L["Tu libro no está al día y no hay ningún oficial conectado que te lo pase. No repartas ni apuntes puntos hasta que se ponga al día."])
        else avisadoAtraso = false end
        if FL.Refrescar then FL.Refrescar() end
      end)
    end
  end
  if not FL.EsOficial(de) then return end
  for a, x in pairs(suyo) do
    local n, h = x.n, x.h
    local m = mio[a]
    local desde
    if not m then desde = -1
    elseif n > m.n then desde = m.ult
    elseif n == m.n and h ~= m.h then desde = -1 end
    if not esperados[a] or n > esperados[a].n then esperados[a] = { n = n, de = de } end
    -- se pide a un solo oficial por autor cada minuto, salvo que otro diga tener más que aquel al que se pidió
    local pd = pedidos[a]
    if desde and (not pd or ahora - pd.t > 60 or n > pd.n) then
      pedidos[a] = { t = ahora, n = n, de = de }
      FL.Mandar("Q", FL.Esc(a) .. "," .. desde, "WHISPER", de)
      FL.Diag("pedidos")
      -- si en 20 s sigo teniendo menos de los que él decía, lo que me falta es antiguo o se perdió por el camino
      -- (la petición o la respuesta): pido todo su historial
      C_Timer.After(20, function() PedirTodo(a, de) end)
    end
  end
end

-- ¿Hay sincronización en marcha? Cola de envío con mensajes, o apuntes pedidos hace poco que aún no han llegado.
-- Con soloFaltan = true no cuenta lo poco que yo mando en el uso normal (un apunte, un saludo): solo lo que me falta
-- por recibir o un envío largo (un historial entero para alguien que acaba de entrar).
function FL.Sincronizando(soloFaltan)
  if #cola > (soloFaltan and 15 or 0) then return true end
  local ahora = GetTime()
  for a, pd in pairs(pedidos) do
    if ahora - pd.t < 60 then
      local tengo = FL.Cuantos(a)
      local esp = esperados[a]
      if esp and tengo < esp.n then return true end
    end
  end
  return false
end

local servidos = {}   -- autor|desde -> momento en que se contestó por el canal de hermandad
local pesados = {}    -- autor|remitente -> { veces, t }: historiales enteros que me ha pedido esa persona
local function AlPedir(datos, de)
  if not FL.EsOficial() or not FL.EnHermandad(de) then return end
  local a, desde = datos:match("^(.-),(%-?%d+)$")
  if not a then return end
  a = FL.Desesc(a); desde = tonumber(desde)
  local l = {}
  for _, e in ipairs(FL.Ordenados()) do
    if e.a == a and e.t >= desde then l[#l + 1] = e end
  end
  if #l == 0 then return end
  -- Lo pequeño va por susurro. Un historial largo se manda a toda la hermandad: tras una noche de banda varios
  -- entran a la vez pidiendo lo mismo, y así se sirve una sola vez (a los demás no les cuesta nada: ya lo tienen).
  if #l <= 6 then FL.EnviarApuntes(l, "WHISPER", de); return end
  local k = a .. "|" .. desde
  -- Quien pide una y otra vez el mismo historial entero no lo está pudiendo guardar (lleva una versión que no admite
  -- algún apunte): tras ocho veces se le atiende cada vez más de tarde en tarde, para no llenar el canal.
  if desde < 0 then
    local kp = a .. "|" .. de
    local x = pesados[kp]
    if x and GetTime() - x.t > 21600 then x = nil end
    if x and x.veces >= 8 and GetTime() - x.t < math.min(14400, 300 * 2 ^ (x.veces - 8)) then FL.Diag("pesado", de); return end
    pesados[kp] = { veces = (x and x.veces or 0) + 1, t = GetTime() }
  end
  local ahora = GetTime()
  if servidos[k] and ahora - servidos[k] < 120 then
    -- Ya se mandó a toda la hermandad hace un momento. Si ya ha salido entero y aun así lo pide, es que no estaba
    -- (acaba de entrar): se le manda a él solo, una vez.
    local kd = k .. "|" .. de
    if #cola == 0 and (not servidos[kd] or ahora - servidos[kd] > 120) then
      servidos[kd] = ahora
      FL.EnviarApuntes(l, "WHISPER", de)
    end
    return
  end
  servidos[k] = ahora
  FL.EnviarApuntes(l, "GUILD")
end

-- Hora real de las inscripciones, sin depender de un oficial. Cada addon apunta para sí cuándo vio por primera vez cada
-- inscripción (g.vistas). Cuando a un oficial le llega una con fecha de hace más de 15 minutos pregunta a la hermandad
-- (CP) y quien la tenga contesta (CV): «la vi a su hora» (el id solo) o «la vi por primera vez a tal hora» (id^hora).
-- El oficial solo sella lo que nadie vio a su hora, y con la hora más temprana a la que alguien la vio. Quien vuelve
-- más tarde y ve un sello que su dato mejora, lo dice sin que le pregunten.
local ATRASO = 900
local avales, testigos = {}, {}      -- [id] = true (alguien la vio a su hora) · [id] = hora más temprana a la que alguien la vio
function FL.AnotarLlegada(e)
  local g = FL.G()
  if not g or type(e) ~= "table" or e.k ~= "inscr" or not e.id then return end
  g.vistas = g.vistas or {}
  if not g.vistas[e.id] then g.vistas[e.id] = time() end
end
function FL.Avalada(id) return avales[id] == true end
function FL.VistaDesde(id)
  local g = FL.G()
  local mia = g and g.vistas and g.vistas[id]
  local t = testigos[id]
  if mia and (not t or mia < t) then t = mia end
  return t
end
local avalPend = {}
local function ProgramarAval(id)
  local g = FL.G()
  if not g or avalPend[id] or type(id) ~= "string" then return end
  local e = g.libro[id] or (g.prov and g.prov[id] and g.prov[id].e)
  local mia = g.vistas and g.vistas[id]
  if not e or e.k ~= "inscr" or e.a == FL.Yo() or not mia then return end      -- sin dato propio no digo nada
  avalPend[id] = true
  C_Timer.After(1 + math.random() * 7, function()
    avalPend[id] = nil
    if avales[id] then return end                                  -- otro ya ha dicho que la vio a su hora
    local aHora = mia <= e.t + ATRASO
    if not aHora and testigos[id] and testigos[id] <= mia then return end      -- otro la vio antes que yo
    FL.Mandar("CV", aHora and id or (id .. "^" .. mia), "GUILD")
    if aHora then avales[id] = true end
  end)
end
function FL.PreguntarAvales(id) FL.Mandar("CP", id, "GUILD") end
local function AlPreguntaAvales(datos, de)
  if not FL.G() or not FL.EnHermandad(de) or #datos > 600 then return end
  for i, id in ipairs(FL.Partir(datos, "`")) do if i <= 10 then ProgramarAval(id) end end
end
-- Me llega un sello: si mi dato lo mejora (la vi a su hora, o antes de lo que dice), lo digo.
function FL.AlSello(s)
  local g = FL.G()
  local e = g and s and g.libro[s.x]
  local mia = e and g.vistas and g.vistas[s.x]
  if not mia then return end
  local t = (type(s.l) == "number" and s.l < s.t) and s.l or s.t
  if mia <= e.t + ATRASO or mia < t - 60 then ProgramarAval(s.x) end
end

local function AlApuntes(datos, de)
  local oficial = FL.EsOficial(de)
  local nuevos = 0
  local autores = {}
  for _, s in ipairs(FL.Partir(datos, "`")) do
    local e = FL.Deserializar(s)
    -- un apunte roto (trozos de dos mensajes mezclados, texto cortado) se tira aquí: el resto del bloque sigue valiendo
    if e and not FL.Valido(e) then e = nil; FL.Diag("apuntesRotos", de) end
    -- de un miembro solo valen sus propias inscripciones al calendario
    if e and not oficial and (e.k ~= "inscr" or e.a ~= de) then e = nil; FL.Diag("apuntesRechazados", de) end
    local nuevo = e and FL.Guardar(e)
    if nuevo then nuevos = nuevos + 1 end
    if nuevo and e.k == "inscr" and e.a == de and FL.SellarSiAtrasada then FL.SellarSiAtrasada(e) end
    -- «siguen llegando» solo si lo que llega es nuevo: un bloque repetido no debe retrasar 45 s la petición del historial
    if e and oficial then autores[e.a] = true; llegados[e.a] = GetTime(); if nuevo then recibidos[e.a] = GetTime() end end
  end
  if nuevos > 0 then FL.Diag("apuntesNuevos"); FL.Sucio(true) end
  -- Pedí «desde su último apunte» suponiendo que me faltaba solo lo nuevo; si tras recibirlo sigo teniendo menos
  -- de los que él decía tener, me faltan apuntes antiguos (yo estuve fuera): pido todo el historial de ese autor.
  for a in pairs(autores) do PedirTodo(a, de) end
  -- Entre oficiales el reparto puede haber sido en los dos sentidos (cada uno apuntó por su lado): tras recibir
  -- algo nuevo le mando mi resumen, para que él me pida lo que le falte a él.
  if nuevos > 0 and oficial and FL.EsOficial() and (not devueltos[de] or GetTime() - devueltos[de] > 30) then
    devueltos[de] = GetTime()
    FL.Mandar("H", TextoHola(), "WHISPER", de)
  end
end

-------------------------------------------------------------------------------
-- Calendario prestado entre miembros
-- El libro solo se acepta de oficiales, así que quien entraba sin ninguno conectado no veía las bandas. Ahora
-- cualquiera con el addon pasa el calendario próximo (bandas e inscripciones, nada más) a quien le falte:
--   CQ (hermandad): «este es mi calendario» (huella). Al entrar y cada media hora.
--   CE (hermandad): quien tiene otra cosa contesta con el suyo, tras una espera al azar; si otro ya ha mandado
--                   lo mismo, se calla.
-- Lo que llega así NO entra en el libro: se guarda aparte (g.prov), solo se enseña (FL.Eventos) y nunca da puntos.
-- Los mensajes no van firmados por el juego, así que cada banda lleva la firma de su autor (Firma.lua, mensaje CF):
-- una banda prestada solo se enseña si su autor es oficial hoy según su rango y la firma es válida.
-------------------------------------------------------------------------------
local CAL_MAX = 120
local function Prestado() local g = FL.G(); if not g then return nil end g.prov = g.prov or {}; return g.prov end

-- Lo que yo pasaría: apuntes de bandas que aún no han pasado hace más de un día, y sus inscripciones (la última
-- de cada persona). Del libro (ya sin lo anterior a «Empezar de cero») y de lo prestado.
function FL.CalendarioParaPasar()
  local g = FL.G()
  if not g then return {}, 0 end
  local c = FL.Calcular()
  local prov = Prestado()
  local todos = {}
  for _, e in ipairs(c.lista) do
    if (e.k == "evento" or e.k == "inscr") and not c.anuladas[e.id] then todos[#todos + 1] = e.sellada and g.libro[e.id] or e end      -- lo sellado se pasa como es en el libro
  end
  for id, x in pairs(prov) do
    local e = x.e
    if not g.libro[id] and FL.Valido(e) and (e.k == "evento" or e.k == "inscr") and e.t >= (c.corte or 0) then todos[#todos + 1] = e end
  end
  table.sort(todos, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
  local limite = time() - 86400
  local cuando = {}
  for _, e in ipairs(todos) do if e.k == "evento" then cuando[e.x or e.id] = e.l end end
  local l, ultima = {}, {}
  for _, e in ipairs(todos) do
    if e.k == "evento" then
      if (cuando[e.x or e.id] or 0) > limite then l[#l + 1] = e end
    elseif e.x and (cuando[e.x] or 0) > limite and e.p and e.p[1] then
      ultima[e.x .. "|" .. e.p[1]] = e
    end
  end
  -- si no cabe todo, sobran inscripciones de las bandas más lejanas; las bandas van siempre
  local insc = {}
  for _, e in pairs(ultima) do insc[#insc + 1] = e end
  table.sort(insc, function(a, b)
    local ca, cb = cuando[a.x] or 0, cuando[b.x] or 0
    if ca ~= cb then return ca < cb end
    if a.t ~= b.t then return a.t < b.t end
    return a.id < b.id
  end)
  for i = 1, math.min(#insc, math.max(0, CAL_MAX - #l)) do l[#l + 1] = insc[i] end
  table.sort(l, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
  local ids = {}
  for _, e in ipairs(l) do ids[#ids + 1] = e.id end
  table.sort(ids)
  return l, FL.Huella(table.concat(ids, ","))
end

local calPendiente      -- temporizador de respuesta en marcha: { huella = la mía cuando se programó }
local calEnviado = 0    -- última vez que mandé mi calendario
local calVisto = {}     -- huella -> momento en que alguien mandó ese mismo calendario

local function MandarCalendario()
  local l, h = FL.CalendarioParaPasar()
  if #l == 0 then return end
  calEnviado = GetTime()
  calVisto[h] = GetTime()
  local bloque, largo = {}, 0
  local function Vaciar()
    if #bloque > 0 then FL.Mandar("CE", h .. "`" .. table.concat(bloque, "`"), "GUILD") end
    bloque = {}; largo = 0
  end
  local g = FL.G()
  for _, e in ipairs(l) do
    -- la firma de cada banda va por delante, para que quien la reciba pueda comprobarla
    local f = e.k == "evento" and g.firmas and g.firmas[e.id]
    if f then FL.Mandar("CF", FL.Esc(e.id) .. "^" .. f, "GUILD") end
  end
  for _, e in ipairs(l) do
    local t = FL.Serializar(e)
    if largo + #t > 900 then Vaciar() end
    bloque[#bloque + 1] = t
    largo = largo + #t + 1
  end
  Vaciar()
  FL.Diag("calendarioPasado")
end

-- Contesto dentro de un rato al azar (los oficiales antes); si mientras tanto otro manda lo mismo, no hace falta.
local function ProgramarCalendario()
  if calPendiente or GetTime() - calEnviado < 60 then return end
  local _, h = FL.CalendarioParaPasar()
  calPendiente = { huella = h }
  local espera = FL.EsOficial() and (1 + math.random() * 3) or (5 + math.random() * 10)
  C_Timer.After(espera, function()
    calPendiente = nil
    local l, ahora = FL.CalendarioParaPasar()
    if #l == 0 then return end
    if calVisto[ahora] and GetTime() - calVisto[ahora] < 60 then return end
    MandarCalendario()
  end)
end

function FL.PedirCalendario()
  if not FL.G() or not IsInGuild() then return end
  local _, h = FL.CalendarioParaPasar()
  FL.Mandar("CQ", tostring(h), "GUILD")
end

local function AlPedirCalendario(datos, de)
  local suya = tonumber(datos)
  if not suya or not FL.EnHermandad(de) then return end
  local l, h = FL.CalendarioParaPasar()
  if #l == 0 or h == suya then return end
  ProgramarCalendario()
end

local function AlCalendario(datos, de)
  local g = FL.G()
  if not g or not FL.EnHermandad(de) then return end
  local prov = Prestado()
  local partes = FL.Partir(datos, "`")
  local suya = tonumber(partes[1])
  if suya then calVisto[suya] = GetTime() end
  local corte = FL.Calcular().corte or 0
  local nuevos, cuenta = 0, 0
  for _ in pairs(prov) do cuenta = cuenta + 1 end
  for i = 2, #partes do
    local e = FL.Deserializar(partes[i])
    if e and FL.Valido(e) and (e.k == "evento" or e.k == "inscr") and e.t >= corte and e.t <= time() + 600 and not g.libro[e.id] then
      if e.k == "inscr" and e.a == de then
        -- su propia inscripción, de su mano: vale como siempre
        if FL.Guardar(e) then nuevos = nuevos + 1; if FL.SellarSiAtrasada then FL.SellarSiAtrasada(e) end end
      elseif e.k == "evento" or e.p[1] == e.a then
        local x = prov[e.id]
        if not x then
          if cuenta < 400 then
            prov[e.id] = { e = e, visto = time() }
            FL.AnotarLlegada(e)
            cuenta = cuenta + 1; nuevos = nuevos + 1
          end
        elseif FL.Serializar(x.e) == FL.Serializar(e) then
          x.visto = time()
        end
      end
    end
  end
  if nuevos > 0 then
    FL.Diag("calendarioRecibido", de)
    FL.Sucio(true)
  end
  -- Si después de esto sigo teniendo algo que él no ha mandado, lo paso yo (así todos acaban con lo mismo).
  local _, mia = FL.CalendarioParaPasar()
  if suya and mia ~= suya and not (calVisto[mia] and GetTime() - calVisto[mia] < 60) then ProgramarCalendario() end
end

-- Avales de otro miembro (nunca del propio autor de la inscripción).
local function AlAvales(datos, de)
  if not FL.G() or not FL.EnHermandad(de) or #datos > 2000 then return end
  local ahora = time()
  for _, s in ipairs(FL.Partir(datos, "`")) do
    local id, t = s:match("^(.-)%^(%d+)$")
    id = id or s
    if id ~= "" and id:sub(1, #de + 1) ~= de .. "#" then
      t = tonumber(t)
      if not t then avales[id] = true
      elseif t <= ahora + 600 and (not testigos[id] or t < testigos[id]) then testigos[id] = t end
      if FL.RevisarSello then FL.RevisarSello(id) end
    end
  end
end

-- Firma de una banda (de su autor o reenviada por cualquiera): se guarda y se comprueba al enseñar.
local function AlFirma(datos, de)
  if not FL.EnHermandad(de) or not FL.GuardarFirma then return end
  local id, f = datos:match("^(.-)%^(.+)$")
  if id then FL.GuardarFirma(FL.Desesc(id), f) end
end

-- Limpieza: lo prestado que ya está en el libro, lo anterior a «Empezar de cero» y lo que nadie ha vuelto a pasar en 14 días.
function FL.LimpiarPrestado()
  local g = FL.G()
  local prov = Prestado()
  if not prov then return end
  local corte = FL.Calcular().corte or 0
  for id, x in pairs(prov) do
    if g.libro[id] or type(x) ~= "table" or not x.e or (x.e.t or 0) < corte or time() - (x.visto or 0) > 14 * 86400 then prov[id] = nil; FL.cambios = FL.cambios + 1 end
  end
  if g.vistas then for id, t in pairs(g.vistas) do if time() - t > 30 * 86400 then g.vistas[id] = nil end end end
end

FL.Evento("PLAYER_ENTERING_WORLD", function()
  C_Timer.After(35 + math.random() * 15, function() pcall(FL.LimpiarPrestado); if FL.LimpiarFirmas then pcall(FL.LimpiarFirmas) end; pcall(FL.PedirCalendario) end)
end)
C_Timer.NewTicker(1800 + math.random(0, 300), function() if not InCombatLockdown() then pcall(FL.LimpiarPrestado); pcall(FL.PedirCalendario) end end)

-------------------------------------------------------------------------------
-- Fichas de relevo (PR, FR, FN, FA)
-- La ficha (con la lista de deseos) solo la mandaba su dueño, al entrar o al cambiarla: quien entraba más tarde se la
-- perdía, y la de alguien ya desconectado no le llegaba nunca. Ahora todos los addons guardan las fichas y cualquiera
-- se las pasa a quien entra: este dice a UNO (un oficial conectado si lo hay; si no, alguien con el addon) qué fichas
-- tiene y de cuándo (PR), y ese le manda solo las que le faltan o tiene más viejas (FR).
--   PR (susurro): «clave,hora;clave,hora…» de lo que tengo.
--   FN (susurro de vuelta): cuántas va a mandar (también 0): así sé que me ha oído y no hace falta pedir a todos.
--   FR (susurro, o hermandad si son muchas: así sirve a todos los que acaban de entrar): una ficha.
--   FA (hermandad): aviso de que alguien ha pasado una lista que su dueño no ha escrito.
-- Solo son fichas: puntos, botín, reglas y roles siguen saliendo solo de oficiales.
-- Las listas viajan sin firma: son informativas y no mueven puntos, así que se prefiere que lleguen rápido. Lo que sale gratis: la ficha que manda su dueño gana siempre,
-- y si alguien pasó una «más nueva» que la del propio dueño, o me llega una mía que yo no he escrito, se apunta
-- quién la pasó (g.alertas, en SavedVariables) y se avisa a los oficiales.
-------------------------------------------------------------------------------
local relevadas = {}       -- clave -> momento en que pasó por la hermandad (mandada por mí o por otro)
local relevoOido = true
local ultimaFichaPF = -1e9
local alertadas = {}

function FL.ListaFalsa(dueno, via, t, dice)
  local g = FL.G()
  if not g or not dueno or not via or via == dueno then return end
  local k = dueno .. "|" .. via .. "|" .. tostring(t)
  if alertadas[k] then return end
  alertadas[k] = true
  g.alertas = g.alertas or {}
  table.insert(g.alertas, { cuando = time(), lista = dueno, via = via, t = t, dice = dice or FL.Yo() })
  while #g.alertas > 60 do table.remove(g.alertas, 1) end
  FL.Diag("listaFalsa", via .. " -> " .. dueno)
  if not dice then FL.Mandar("FA", FL.Esc(dueno) .. "^" .. FL.Esc(via) .. "^" .. tostring(t or 0), "GUILD") end
  if FL.EsOficial() then
    FL.Msg((L["Aviso: %s ha pasado una lista de deseos de %s que %s no ha escrito. Queda apuntado."]):format(FL.Corto(via), FL.Corto(dueno), FL.Corto(dueno)))
  end
end

-- La ficha tal como hay que pasarla. La de otro personaje de mi cuenta lleva su lista guardada aquí, no la de la
-- ficha, que puede ser vieja (la vació y no ha vuelto a entrar con él).
local function FichaParaPasar(clave, f)
  if clave == FL.Yo() then return FL.MiFicha() end
  local mia = FL.db and FL.db.deseos and rawget(FL.db.deseos, clave)
  if type(mia) ~= "table" then return f end
  local c = {}
  for k, v in pairs(f) do c[k] = v end
  c.deseos = {}
  for id, v in pairs(mia) do if type(v) == "table" then c.deseos[id] = { r = v.r, n = v.n } end end
  return c
end

local reintentoRelevo = false
function FL.PedirFichas()
  local g = FL.G()
  if not g or not FL.rosterListo then return end
  local l = {}
  for clave, f in pairs(g.fichas) do if f.t and clave ~= FL.Yo() then l[#l + 1] = FL.Esc(clave) .. "," .. f.t end end
  -- a uno solo: un oficial conectado; si no hay, alguien conectado del que sé que lleva el addon
  local ofis, otros = {}, {}
  for clave, m in pairs(FL.roster) do
    if clave ~= FL.Yo() and m.conectado then
      -- solo sirve quien lleva una versión que entiende la petición (1.0.0.22 o posterior)
      local ver = FL.versiones[clave] or (g.fichas[clave] and g.fichas[clave].version)
      local sabe = ver and FL.CompararVersion(ver, "1.0.0.22") >= 0
      if sabe and FL.EsOficial(clave) then ofis[#ofis + 1] = clave
      elseif sabe then otros[#otros + 1] = clave end
    end
  end
  local lista = #ofis > 0 and ofis or otros
  local quien = lista[1] and lista[math.random(1, #lista)]
  if quien then FL.Mandar("PR", table.concat(l, ";"), "WHISPER", quien) end
  -- Si no hay a quién pedir o no contesta (versión anterior, ocupado), cada conectado manda la suya; y con eso ya sé
  -- quién lleva el addon, así que un rato después se vuelve a pedir, una vez, lo de los desconectados.
  relevoOido = false
  C_Timer.After(quien and 30 or 0, function()
    if relevoOido then return end
    relevoOido = true
    FL.Mandar("PF", "", "GUILD")
    if not reintentoRelevo then reintentoRelevo = true; C_Timer.After(60, function() FL.PedirFichas() end) end
  end)
end

local function AlPedirFichas(datos, de)
  local g = FL.G()
  if not g or not FL.EnHermandad(de) then return end
  if #cola > 40 then return end   -- ocupado (un historial a medias, un reparto): que se lo pida a otro
  local tiene = {}
  for _, x in ipairs(FL.Partir(datos, ";")) do
    local c, t = x:match("^(.-),(%d+)$")
    if c then tiene[FL.Desesc(c)] = tonumber(t) end
  end
  g.fichas[FL.Yo()] = g.fichas[FL.Yo()] or FL.MiFicha()
  local l = {}
  for clave, f in pairs(g.fichas) do
    if clave ~= de and f.t and FL.EnHermandad(clave) and (not tiene[clave] or tiene[clave] < f.t) then l[#l + 1] = clave end
  end
  table.sort(l)
  FL.Mandar("FN", tostring(#l), "WHISPER", de)
  local ahora = GetTime()
  for _, clave in ipairs(l) do
    local s = FL.SerializarFicha(FichaParaPasar(clave, g.fichas[clave]))
    if #l <= 4 or (relevadas[clave] and ahora - relevadas[clave] < 300) then
      FL.Mandar("FR", s, "WHISPER", de)
    else
      relevadas[clave] = ahora
      FL.Mandar("FR", s, "GUILD")
    end
  end
  FL.Diag("fichasRelevadas")
end

local function AlFichaRelevo(datos, de)
  if not FL.EnHermandad(de) then return end
  local f = FL.DeserializarFicha(datos)
  if not f or not FL.EnHermandad(f.clave) then return end
  relevadas[f.clave] = GetTime()
  if f.clave == de then FL.GuardarFicha(f, de) return end   -- la suya propia: como si la mandara con F
  if f.clave == FL.Yo() then
    -- una ficha mía que pasa otro: si dice ser más nueva que la mía, o es de la misma hora con otra lista, no es mía
    local mia = FL.MiFicha()
    local function Lista(x) local l = {} for id, v in pairs(x.deseos or {}) do l[#l + 1] = id .. v.r end table.sort(l) return table.concat(l, ",") end
    if f.t > mia.t or (f.t == mia.t and Lista(f) ~= Lista(mia)) then
      FL.ListaFalsa(f.clave, de, f.t)
      FL.EnviarFicha(mia)     -- y la buena, a todos
    end
    return
  end
  if rawget(FL.db.deseos, f.clave) then return end   -- otro personaje de mi cuenta: su lista buena la tengo yo
  f.via = de
  FL.GuardarFicha(f)
end

local function AlAlerta(datos, de)
  local p = FL.Partir(datos, "^")
  local dueno, via = FL.Desesc(p[1] or ""), FL.Desesc(p[2] or "")
  if dueno == "" or via == "" or not FL.EnHermandad(de) then return end
  FL.ListaFalsa(dueno, via, tonumber(p[3]), de)
end

-------------------------------------------------------------------------------
-- Libro firmado (MS, MQ, MP, ME, MF)
-- El libro solo nace de oficiales, pero sin ninguno conectado nadie podía pasarlo y el de quien entraba se quedaba
-- viejo. Ahora cada oficial firma de vez en cuando el ESTADO de su libro (un «manifiesto»: por cada autor, cuántos
-- apuntes tiene y el resumen encadenado de todos ellos) con la misma clave con que firma las bandas (Firma.lua).
-- Cualquiera guarda el manifiesto y puede pasar el libro a otro miembro; quien lo recibe comprueba la firma del
-- oficial y que los apuntes recibidos dan exactamente ese resumen ANTES de guardar nada. Un miembro puede pasar el
-- libro o no pasarlo, pero no puede cambiar ni un apunte: el resumen no saldría.
--   MS: un manifiesto (firmante ^ hora ^ líneas «autor,n,resumen;…» ^ firma). El oficial lo manda a la hermandad al
--       firmarlo; cualquiera lo manda por susurro a quien se lo pide.
--   MQ (susurro): «mándame el manifiesto más reciente que tengas».
--   MP (susurro): «de ese manifiesto me faltan estos autores; de cada uno tengo n apuntes con este resumen».
--   ME (susurro): apuntes de un autor.   MF: fin del envío.
-- Las inscripciones no entran (cambian a todas horas y ya viajan con el calendario prestado). El formato del libro no
-- cambia y las versiones anteriores ignoran estos mensajes.
-------------------------------------------------------------------------------
local function Manif() local g = FL.G(); if not g then return nil end g.manif = g.manif or {}; return g.manif end

-- Apuntes de cada autor (sin inscripciones), en el orden del libro.
local function ListasPorAutor()
  local por, n = {}, 0
  for _, e in ipairs(FL.Ordenados()) do
    n = n + 1
    if e.k ~= "inscr" then
      local x = por[e.a]
      if not x then x = {}; por[e.a] = x end
      x[#x + 1] = e
    end
  end
  return por, n
end

-- Cuántos apuntes que no son inscripciones tengo de cada autor (barato: sin resúmenes).
local sinInscr = { cambios = -1, n = {} }
function FL.CuantosSin(autor)
  local g = FL.G()
  if not g then return 0 end
  if sinInscr.cambios ~= FL.cambios or sinInscr.libro ~= g.libro then
    local n = {}
    for _, e in pairs(g.libro) do if e.k ~= "inscr" then n[e.a] = (n[e.a] or 0) + 1 end end
    sinInscr = { cambios = FL.cambios, libro = g.libro, n = n }
  end
  return autor and (sinInscr.n[autor] or 0) or sinInscr.n
end

-- Resumen encadenado de una lista de apuntes: P[i] resume los i primeros. Aprovecha lo ya calculado si «viejo»
-- (la cadena anterior de ese autor) es el principio de la lista.
local function Cadena(autor, l, viejo)
  local P, desde = {}, 0
  if viejo and #viejo.l <= #l then
    local igual = true
    for i = 1, #viejo.l do if viejo.l[i] ~= l[i] then igual = false break end end
    if igual then for i = 1, #viejo.l do P[i] = viejo.P[i] end; desde = #viejo.l end
  end
  local h = desde > 0 and P[desde] or ("OBL|" .. autor)
  for i = desde + 1, #l do h = FL.FirmaH(h .. "|" .. FL.Serializar(l[i])); P[i] = h end
  return { l = l, P = P }
end

local cadenas   -- { libro, n, a = { [autor] = { l, P } } }
function FL.CadenasLibro(fin)
  local g = FL.G()
  if not g or not FL.FirmaEncargar then fin(nil) return end
  local por, n = ListasPorAutor()
  if cadenas and cadenas.libro == g.libro and cadenas.n == n then fin(cadenas.a) return end
  local viejo = (cadenas and cadenas.libro == g.libro) and cadenas.a or {}
  local libro = g.libro
  FL.FirmaEncargar(function()
    local a = {}
    for autor, l in pairs(por) do a[autor] = Cadena(autor, l, viejo[autor]) end
    return a
  end, function(a)
    if a then cadenas = { libro = libro, n = n, a = a } end
    fin(a)
  end)
end

local function LineasDe(a)
  local l = {}
  for autor, c in pairs(a) do if #c.l > 0 then l[#l + 1] = FL.Esc(autor) .. "," .. #c.l .. "," .. c.P[#c.l] end end
  table.sort(l)
  return table.concat(l, ";")
end
local function LeerLineas(s)
  local r = {}
  for _, x in ipairs(FL.Partir(s, ";")) do
    local a, n, h = x:match("^(.-),(%d+),(%x+)$")
    if a then r[FL.Desesc(a)] = { n = tonumber(n), h = h } end
  end
  return r
end
local function TextoManif(firmante, t, lineas) return "OBM|" .. firmante .. "|" .. t .. "|" .. lineas end

-- El manifiesto más reciente que tengo de alguien que hoy es oficial.
local function MejorManif()
  local mejor, quien
  for s, x in pairs(Manif() or {}) do
    if type(x) == "table" and x.t and FL.EsOficial(s) and (not mejor or x.t > mejor.t) then mejor, quien = x, s end
  end
  return mejor, quien
end
function FL.ManifiestoT() local x = MejorManif(); return x and x.t or nil end

-- Oficiales: firmar el estado de mi libro. Gasta una firma de un solo uso (64 por clave), así que solo se hace con el
-- libro en calma: al salir de la banda, o tras 5 minutos sin apuntes nuevos fuera de banda, y como mucho cada 10.
local libroT            -- momento del último apunte que cambia lo que se firma (nil = lo firmado está al día)
local firmadoT = -1e9
local firmandoLibro = false
function FL.FirmarLibro()
  local m = Manif()
  if not m or firmandoLibro or not FL.rosterListo or not FL.EsOficial() or InCombatLockdown() or not FL.FirmarTexto then return end
  firmandoLibro = true
  FL.CadenasLibro(function(a)
    local yo = FL.Yo()
    local lineas = a and LineasDe(a) or ""
    if lineas == "" or (m[yo] and m[yo].l == lineas) then firmandoLibro = false; if a then libroT = nil end return end
    local t = time()
    FL.FirmarTexto(TextoManif(yo, t, lineas), function(f)
      firmandoLibro = false
      if not f then return end   -- aún no hay clave: se está preparando y se vuelve a intentar
      m[yo] = { t = t, l = lineas, f = f }
      libroT = nil; firmadoT = GetTime()
      FL.Mandar("MS", FL.Esc(yo) .. "^" .. t .. "^" .. lineas .. "^" .. f, "GUILD")
      FL.Diag("libroFirmado")
    end)
  end)
end

local Guardar0 = FL.Guardar
function FL.Guardar(e)
  local nuevo = Guardar0(e)
  if nuevo and e.k ~= "inscr" then libroT = GetTime() end
  if nuevo and e.k == "inscr" then FL.AnotarLlegada(e) elseif nuevo and e.k == "sello" then FL.AlSello(e) end
  return nuevo
end

C_Timer.NewTicker(60, function()
  if not libroT or not FL.G() or not FL.EsOficial() or IsInRaid() or InCombatLockdown() then return end
  if GetTime() - libroT > 300 and GetTime() - firmadoT > 600 then pcall(FL.FirmarLibro) end
end)

-- Ponerse al día con un manifiesto: qué autores me faltan y pedírselos a quien me lo ha pasado.
local enCurso            -- { de, firmante, t, lin, rec = { [autor] = { [id] = apunte } }, ultimo }
local comprobando = -1e9 -- momento en que empezó a comprobarse lo recibido (hasta que se guarda no se pide nada más)
local function Ocupado() return (enCurso and GetTime() - enCurso.ultimo < 120) or GetTime() - comprobando < 180 end
local fallidos = {}      -- firmante|t|autor|remitente -> veces que lo que mandó no dio el resumen firmado
local pedidoManif = {}   -- remitente -> momento en que le pedí su manifiesto
local servidoManif = {}  -- remitente -> momento en que le serví

local function Revisar(firmante, de)
  local m = Manif()
  local x = m and m[firmante]
  if not x or de == FL.Yo() or FL.EsOficial(de) then return end   -- con un oficial delante, el libro llega por la vía normal
  if Ocupado() then return end
  FL.CadenasLibro(function(a)
    if not a or Ocupado() then return end
    local lin, pide, rec = LeerLineas(x.l), {}, {}
    for autor, ln in pairs(lin) do
      local c = a[autor]
      local n = c and #c.l or 0
      if (n < ln.n or (n == ln.n and c.P[n] ~= ln.h)) and (fallidos[firmante .. "|" .. x.t .. "|" .. autor .. "|" .. de] or 0) < 2 then
        pide[#pide + 1] = FL.Esc(autor) .. "," .. n .. "," .. (n > 0 and c.P[n] or "0")
        rec[autor] = {}
      end
    end
    if #pide == 0 then return end
    enCurso = { de = de, firmante = firmante, t = x.t, lin = lin, rec = rec, ultimo = GetTime() }
    FL.Mandar("MP", FL.Esc(firmante) .. "^" .. x.t .. "^" .. table.concat(pide, ";"), "WHISPER", de)
    FL.Diag("libroPedido", de)
  end)
end

-- Fin de un envío: se guarda solo lo que da exactamente el resumen firmado.
local function Cerrar()
  local tr = enCurso
  enCurso = nil
  local g = FL.G()
  if not tr or not g then return end
  comprobando = GetTime()
  FL.CadenasLibro(function(a)
    if not a then comprobando = -1e9 return end
    FL.FirmaEncargar(function()
      local buenos = {}
      for autor, rec in pairs(tr.rec) do
        local ln = tr.lin[autor]
        local lista = {}
        for _, e in pairs(rec) do lista[#lista + 1] = e end
        if #lista > 0 and ln then
          table.sort(lista, FL.ApunteAntes)
          -- lo normal: lo mío más lo recibido es lo firmado
          local c = a[autor]
          local todo = {}
          if c then for _, e in ipairs(c.l) do todo[#todo + 1] = e end end
          for _, e in ipairs(lista) do if not g.libro[e.id] then todo[#todo + 1] = e end end
          table.sort(todo, FL.ApunteAntes)
          if #todo == ln.n and Cadena(autor, todo, c).P[ln.n] == ln.h then
            buenos[autor] = lista
          elseif #lista == ln.n and Cadena(autor, lista).P[ln.n] == ln.h then
            buenos[autor] = lista   -- yo tenía además otros apuntes suyos: lo recibido, solo, es lo firmado
          end
        end
      end
      return buenos
    end, function(buenos)
      comprobando = -1e9
      local n = 0
      for autor in pairs(tr.rec) do
        local l = buenos and buenos[autor]
        if l then
          for _, e in ipairs(l) do if FL.Guardar(e) then n = n + 1 end end
        else
          local k = tr.firmante .. "|" .. tr.t .. "|" .. autor .. "|" .. tr.de
          fallidos[k] = (fallidos[k] or 0) + 1
          FL.Diag("libroNoCuadra", tr.de .. " " .. autor)
        end
      end
      if n > 0 then FL.Diag("libroPrestado", tr.de .. " " .. n); FL.Sucio() end
    end)
  end)
end
C_Timer.NewTicker(10, function() if enCurso and GetTime() - enCurso.ultimo > 30 then pcall(Cerrar) end end)

local function AlManifiesto(datos, de)
  local m = Manif()
  if not m or not FL.EnHermandad(de) or not FL.ComprobarTexto then return end
  local p = FL.Partir(datos, "^")
  local firmante, t, lineas, f = FL.Desesc(p[1] or ""), tonumber(p[2]), p[3] or "", p[4]
  if firmante == "" or not t or not f or lineas == "" or #lineas > 6000 or t > time() + 600 or not FL.EsOficial(firmante) then return end
  if firmante == FL.Yo() then return end
  local ya = m[firmante]
  if ya and ya.t > t then return end
  if ya and ya.t == t then Revisar(firmante, de) return end
  FL.ComprobarTexto(TextoManif(firmante, t, lineas), f, firmante, function(bien)
    if not bien then FL.Diag("manifiestoMalo", de .. " " .. firmante) return end
    local ahora = m[firmante]
    if not ahora or ahora.t < t then m[firmante] = { t = t, l = lineas, f = f }; FL.cambios = FL.cambios + 1 end
    Revisar(firmante, de)
  end)
end

local function AlPedirManifiesto(datos, de)
  local m = Manif()
  if not m or not FL.EnHermandad(de) then return end
  if servidoManif[de] and GetTime() - servidoManif[de] < 30 then return end
  servidoManif[de] = GetTime()
  local x, s = m[FL.Yo()], FL.Yo()
  if not (x and FL.EsOficial()) then x, s = MejorManif() end
  if x then FL.Mandar("MS", FL.Esc(s) .. "^" .. x.t .. "^" .. x.l .. "^" .. x.f, "WHISPER", de) end
end

local servidoLibro = {}
local function AlPedirLibro(datos, de)
  local m = Manif()
  if not m or not FL.EnHermandad(de) or #cola > 40 then return end
  local p = FL.Partir(datos, "^")
  local firmante, t = FL.Desesc(p[1] or ""), tonumber(p[2])
  local x = m[firmante]
  if not x or x.t ~= t then return end
  if servidoLibro[de] and GetTime() - servidoLibro[de] < 20 then return end
  servidoLibro[de] = GetTime()
  FL.CadenasLibro(function(a)
    if not a then return end
    local lin = LeerLineas(x.l)
    for _, q in ipairs(FL.Partir(p[3] or "", ";")) do
      local autor, n2, h2 = q:match("^(.-),(%d+),(%x+)$")
      autor = autor and FL.Desesc(autor); n2 = tonumber(n2)
      local ln, c = autor and lin[autor], autor and a[autor]
      -- solo sirvo lo que yo mismo tengo tal como se firmó
      if ln and c and #c.l >= ln.n and c.P[ln.n] == ln.h then
        local desde = (n2 > 0 and n2 < ln.n and c.P[n2] == h2) and n2 or 0   -- si lo suyo es el principio de lo mío, solo lo que sigue
        local cuantos = ln.n - desde
        local tope = cuantos > 40 and 900 or 225
        local bloque, largo = { FL.Esc(autor) }, 0
        for i = desde + 1, ln.n do
          local s = FL.Serializar(c.l[i])
          if largo > 0 and largo + #s > tope then FL.Mandar("ME", table.concat(bloque, "`"), "WHISPER", de); bloque, largo = { FL.Esc(autor) }, 0 end
          bloque[#bloque + 1] = s
          largo = largo + #s + 1
        end
        if largo > 0 then FL.Mandar("ME", table.concat(bloque, "`"), "WHISPER", de) end
      end
    end
    FL.Mandar("MF", FL.Esc(firmante) .. "^" .. t, "WHISPER", de)
    FL.Diag("libroServido", de)
  end)
end

local function AlApuntesFirmados(datos, de)
  local tr = enCurso
  if not tr or tr.de ~= de then return end
  local partes = FL.Partir(datos, "`")
  local autor = FL.Desesc(partes[1] or "")
  local rec = tr.rec[autor]
  if not rec then return end
  tr.ultimo = GetTime()
  for i = 2, #partes do
    local e = FL.Deserializar(partes[i])
    if e and FL.Valido(e) and e.a == autor and e.k ~= "inscr" then rec[e.id] = e end
  end
end

-- El saludo de otro dice de cuándo es su manifiesto más reciente. Se lo pido si el suyo es más nuevo que el mío o si
-- a mi libro le falta algo de los que ya tengo (cuenta barata, sin resúmenes).
function FL.AlManifiestoAjeno(tm, de)
  local m = Manif()
  if not m or not FL.EnHermandad(de) then return end
  local ahora = GetTime()
  if Ocupado() or (pedidoManif[de] and ahora - pedidoManif[de] < 300) then return end
  local mio = MejorManif()
  local pedir = not mio or mio.t < tm
  if not pedir and not FL.EsOficial(de) then
    for s, x in pairs(m) do
      if type(x) == "table" and x.l and FL.EsOficial(s) and x.t <= tm then
        for autor, ln in pairs(LeerLineas(x.l)) do
          if FL.CuantosSin(autor) < ln.n and (fallidos[s .. "|" .. x.t .. "|" .. autor .. "|" .. de] or 0) < 2 then pedir = true end
        end
      end
    end
  end
  if not pedir then return end
  pedidoManif[de] = ahora
  C_Timer.After(1 + math.random() * 6, function() FL.Mandar("MQ", "", "WHISPER", de) end)
end

-- Manifiestos de quien ya no es oficial o ya no está: fuera.
function FL.LimpiarManifiestos()
  local m = Manif()
  if not m or not FL.rosterListo then return end
  for s in pairs(m) do if not FL.EsOficial(s) then m[s] = nil end end
end

Atender = function(tipo, datos, de)
  if tipo == "H" then AlHola(datos, de)
  elseif tipo == "Q" then AlPedir(datos, de)
  elseif tipo == "E" then AlApuntes(datos, de)
  elseif tipo == "CQ" then AlPedirCalendario(datos, de)
  elseif tipo == "CE" then AlCalendario(datos, de)
  elseif tipo == "CF" then AlFirma(datos, de)
  elseif tipo == "CV" then AlAvales(datos, de)
  elseif tipo == "CP" then AlPreguntaAvales(datos, de)
  elseif tipo == "F" then
    local f = FL.DeserializarFicha(datos)
    if f then relevadas[f.clave] = GetTime() end
    FL.GuardarFicha(f, de)
  elseif tipo == "PR" then AlPedirFichas(datos, de)
  elseif tipo == "FR" then AlFichaRelevo(datos, de)
  elseif tipo == "FN" then relevoOido = true
  elseif tipo == "FA" then AlAlerta(datos, de)
  elseif tipo == "MS" then AlManifiesto(datos, de)
  elseif tipo == "MQ" then AlPedirManifiesto(datos, de)
  elseif tipo == "MP" then AlPedirLibro(datos, de)
  elseif tipo == "ME" then AlApuntesFirmados(datos, de)
  elseif tipo == "MF" then if enCurso and enCurso.de == de then Cerrar() end
  elseif tipo == "PF" then
    -- como mucho una vez cada minuto y medio: va a toda la hermandad, así que sirve a todos los que acaban de entrar
    if GetTime() - ultimaFichaPF > 90 then
      ultimaFichaPF = GetTime()
      C_Timer.After(math.random(1, 12), function() local f = FL.MiFicha(); FL.GuardarFicha(f); FL.EnviarFicha(f) end)
    end
  elseif tipo == "RM" or tipo == "RC" then FL.RecibirRendimiento(tipo, datos, de)
  elseif tipo == "RP" then FL.RecibirPublico(datos, de)
  elseif tipo == "RQ" then FL.AlPedirMenciones(datos, de)
  elseif FL.MensajeReparto then FL.MensajeReparto(tipo, datos, de)
  end
end

FL.Evento("CHAT_MSG_ADDON", function(prefijo, msg, canal, remitente)
  if prefijo ~= FL.PREFIJO then return end
  local de = FL.Clave(remitente)
  if not de or de == FL.Yo() then return end
  local tipo, id, i, n, parte = msg:match("^(%a+):(%x+):(%d+):(%d+):(.*)$")
  if not tipo then FL.Diag("malformado", de); return end
  i = tonumber(i); n = tonumber(n)
  if i < 1 or i > n then FL.Diag("malformado", de); return end
  local datos
  if n == 1 then
    datos = parte
  else
    local k = de .. ":" .. tipo .. ":" .. id
    local t = trozos[k]
    -- otro mensaje con el mismo número (el remitente recargó y su cuenta volvió a empezar): se empieza de nuevo
    if t and (t.n ~= n or (t.partes[i] and t.partes[i] ~= parte)) then t = nil end
    if not t then t = { n = n, partes = {}, cuenta = 0 }; trozos[k] = t end
    t.t = GetTime()
    if not t.partes[i] then t.partes[i] = parte; t.cuenta = t.cuenta + 1 end
    if t.cuenta < t.n then return end
    datos = table.concat(t.partes)
    trozos[k] = nil
  end
  -- Los mensajes del reparto en banda no esperan a la hermandad (puede haber invitados).
  if not FL.rosterListo and tipo:sub(1, 1) ~= "L" then
    if #enEspera < 300 then enEspera[#enEspera + 1] = { tipo, datos, de } end
    FL.PedirRoster()
    return
  end
  Atender(tipo, datos, de)
end)

function FL.AlActualizarRoster()
  if #enEspera == 0 then return end
  local l = enEspera
  enEspera = {}
  for _, m in ipairs(l) do pcall(Atender, m[1], m[2], m[3]) end
end

-- Trozos que nunca se completan se tiran a los 2 minutos.
C_Timer.NewTicker(60, function()
  local ahora = GetTime()
  for k, t in pairs(trozos) do if ahora - t.t > 120 then trozos[k] = nil end end
end)

FL.Evento("PLAYER_LOGIN", function()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(FL.PREFIJO) end
  ultimoRelleno = GetTime()
  C_Timer.After(30, function()
    FL.Hola()
  end)
  -- las fichas (listas de deseos) que me falten o tenga viejas: al entrar y cada media hora
  C_Timer.After(40, function() FL.PedirFichas() end)
  -- oficiales: si mi libro ha cambiado desde lo último que firmé, se firma al rato de entrar
  C_Timer.After(120, function() pcall(FL.LimpiarManifiestos); if FL.EsOficial() and not IsInRaid() then pcall(FL.FirmarLibro) end end)
  C_Timer.NewTicker(1800 + math.random(0, 120), function() if not InCombatLockdown() then FL.PedirFichas() end end)
  C_Timer.NewTicker(900, function() FL.Hola() end)
  -- las menciones de los jefes que me perdí: una vez por sesión, cuando ya sé por los saludos qué oficiales hay
  -- (si aún no hay ninguno conectado, se vuelve a mirar al cabo de un rato, unas pocas veces)
  local intentos = 0
  local function Menciones()
    intentos = intentos + 1
    if InCombatLockdown() or FL.PedirMenciones() == false then
      if intentos < 6 then C_Timer.After(600, Menciones) end
    end
  end
  C_Timer.After(90 + math.random(0, 60), Menciones)
end)
-- Al entrar en una banda o grupo (quien llega tarde): comparar el libro sin esperar al cuarto de hora.
local enGrupo = false
FL.Evento("GROUP_ROSTER_UPDATE", function()
  local ahora = IsInGroup and IsInGroup() or IsInRaid()
  if ahora and not enGrupo and GetTime() - ultimoHola > 60 then C_Timer.After(3, FL.Hola) end
  -- al entrar en la banda, las listas de los presentes tienen que ser las de ahora: cada uno manda la suya
  if ahora and not enGrupo then C_Timer.After(6, function() if IsInRaid() then FL.Mandar("PF", "", "RAID"); FL.PedirFichas() end end) end
  -- al salir de la banda, el oficial firma el libro de la noche (antes de desconectarse)
  if enGrupo and not ahora then C_Timer.After(20, function() if not IsInRaid() and FL.EsOficial() then pcall(FL.FirmarLibro) end end) end
  enGrupo = ahora and true or false
end)
-- Un oficial en banda sin ninguna banda del calendario que toque: puede que no le haya llegado, y sin ella no hay EP para
-- nadie. Vuelve a comparar el libro cada 2 minutos, 5 veces como mucho por banda (si no la hay, no la hay).
local insistencias = 0
C_Timer.NewTicker(60, function()
  if not IsInRaid() then insistencias = 0 return end
  if insistencias >= 5 or GetTime() - ultimoHola < 115 or InCombatLockdown() then return end
  if not FL.EsOficial() or FL.EventoActivo() then return end
  insistencias = insistencias + 1
  FL.Hola()
end)

-------------------------------------------------------------------------------
-- Rendimiento: a los administradores conectados (por susurro); si no hay ninguno, se guarda para luego
-------------------------------------------------------------------------------
local function CodificarConsumo(enc, mios)
  local l = {}
  for id, n in pairs(mios or {}) do l[#l + 1] = id .. ":" .. n end
  return table.concat({ FL.Esc(enc.clave), FL.Esc(enc.jefe), FL.Esc(enc.banda or ""), enc.t, enc.exito and 1 or 0, table.concat(l, "~"), FL.Esc(enc.q or "") }, "^")
end

-- Cada uno manda a la banda los consumibles que ha gastado en el jefe: el oficial que mide los suma a las menciones.
-- El medidor completo ya no viaja: se queda en el addon del oficial que midió, que solo publica lo positivo.
function FL.EnviarRendimiento(enc)
  FL.Mandar("RC", CodificarConsumo(enc, enc.cons and enc.cons[FL.Yo()]), "RAID")
end

local function CodificarMenciones(l)
  local r = {}
  for _, m in ipairs(l or {}) do
    local q = {}
    for _, clave in ipairs(m.quien) do q[#q + 1] = FL.Esc(clave) end
    r[#r + 1] = m.clave .. ":" .. (m.det or "") .. ":" .. table.concat(q, ",")
  end
  return table.concat(r, "~")
end

-- Resumen público de un jefe ("lo mejor de cada uno"): lo manda el oficial que midió, a toda la hermandad.
-- (campos 9 y 10, menciones del jefe y mejor de la noche: las versiones anteriores los ignoran)
local function CodificarPublico(res)
  local l = {}
  for _, f in ipairs(res.filas or {}) do
    l[#l + 1] = table.concat({ FL.Esc(f.clave), FL.Esc(f.clase or ""), f.papel, f.puesto or 0, f.relativo and math.floor(f.relativo * 100 + 0.5) or 0, f.i or 0, f.di or 0 }, ":")
  end
  local gen = {}
  for _, clave in ipairs(res.general or {}) do gen[#gen + 1] = FL.Esc(clave) end
  return table.concat({ FL.Esc(res.clave), FL.Esc(res.jefe), FL.Esc(res.banda or ""), res.t, res.exito and 1 or 0, math.floor(res.dur or 0), table.concat(l, "~"), FL.Esc(res.q or ""),
    CodificarMenciones(res.menc), table.concat(gen, ",") }, "^")
end

function FL.PublicarRendimiento(enc)
  local r = {}
  for _, f in ipairs(FL.FilasPublicas(enc) or {}) do r[#r + 1] = { clave = f.clave, clase = f.clase, papel = f.papel, puesto = f.puesto, relativo = f.relativo, i = f.x.i, di = f.x.di } end
  local res = { clave = enc.clave, jefe = enc.jefe, banda = enc.banda, t = enc.t, exito = enc.exito, dur = enc.dur, q = enc.q, de = FL.Yo(), menc = FL.Menciones(enc), general = FL.GeneralNoche(enc), filas = r }
  local datos = CodificarPublico(res)
  FL.GuardarPublico(res)
  FL.Mandar("RP", datos, "GUILD")
end

-- Menciones que me perdí (no estaba conectado cuando se publicaron): al entrar digo a UN oficial conectado cuáles tengo
-- de los últimos 7 días (RQ) y él me manda por susurro las que me faltan, 8 como mucho (una noche de banda).
local RQ_DIAS, RQ_MAX = 7, 8
function FL.PedirMenciones()
  local g = FL.G()
  if not g or not FL.rosterListo or not g.rendimiento then return end
  local ofis = {}
  for clave, m in pairs(FL.roster) do
    local ver = FL.versiones[clave]
    if clave ~= FL.Yo() and m.conectado and FL.EsOficial(clave) and ver and FL.CompararVersion(ver, "1.0.0.24") >= 0 then ofis[#ofis + 1] = clave end
  end
  if #ofis == 0 then return false end
  local l, limite = {}, time() - RQ_DIAS * 86400
  for _, x in pairs(g.rendimiento.pub or {}) do if (x.t or 0) >= limite then l[#l + 1] = x.t end end
  table.sort(l, function(a, b) return a > b end)
  while #l > 60 do table.remove(l) end
  FL.Mandar("RQ", table.concat(l, ","), "WHISPER", ofis[math.random(1, #ofis)])
  return true
end

local mencServidas = {}   -- remitente -> momento
local function AlPedirMenciones(datos, de)
  local g = FL.G()
  if not g or not FL.EsOficial() or not FL.EnHermandad(de) or not g.rendimiento or #cola > 40 then return end
  local ahora = GetTime()
  if mencServidas[de] and ahora - mencServidas[de] < 300 then return end
  mencServidas[de] = ahora
  local tiene = {}
  for _, x in ipairs(FL.Partir(datos, ",")) do local t = tonumber(x); if t then tiene[#tiene + 1] = t end end
  local l, limite = {}, time() - RQ_DIAS * 86400
  for _, x in pairs(g.rendimiento.pub or {}) do
    if x.clave and x.jefe and (x.t or 0) >= limite then
      local ya = false
      for _, t in ipairs(tiene) do if math.abs(t - x.t) < 180 then ya = true break end end
      if not ya then l[#l + 1] = x end
    end
  end
  table.sort(l, function(a, b) return a.t > b.t end)
  for i = 1, math.min(#l, RQ_MAX) do FL.Mandar("RP", CodificarPublico(l[i]), "WHISPER", de) end
  if #l > 0 then FL.Diag("mencionesServidas") end
end
FL.AlPedirMenciones = AlPedirMenciones

function FL.RecibirPublico(datos, de)
  if not FL.roster[de] or not FL.EsOficial(de) then return end
  local p = FL.Partir(datos, "^")
  local res = { clave = FL.Desesc(p[1] or ""), jefe = FL.Desesc(p[2] or ""), banda = FL.Desesc(p[3] or ""), t = tonumber(p[4]), exito = p[5] == "1", dur = tonumber(p[6]), de = de, filas = {},
    q = (p[8] and p[8] ~= "") and FL.Desesc(p[8]) or nil }
  if res.clave == "" or not res.t then return end
  for _, x in ipairs(FL.Partir(p[7] or "", "~")) do
    local c = FL.Partir(x, ":")
    if #c == 7 then
      local puesto, rel = tonumber(c[4]) or 0, tonumber(c[5]) or 0
      res.filas[#res.filas + 1] = { clave = FL.Desesc(c[1]), clase = FL.Desesc(c[2]), papel = c[3], puesto = puesto > 0 and puesto or nil,
        relativo = rel > 0 and rel / 100 or nil, i = (tonumber(c[6]) or 0) > 0 and tonumber(c[6]) or nil, di = (tonumber(c[7]) or 0) > 0 and tonumber(c[7]) or nil }
    end
  end
  if p[9] then
    res.menc = {}
    for _, x in ipairs(FL.Partir(p[9], "~")) do
      local clave, det, quien = x:match("^(%a+):(%d*):(.*)$")
      if clave and FL.MENCION[clave] then
        local q = {}
        for _, k in ipairs(FL.Partir(quien, ",")) do if k ~= "" and #q < 3 then q[#q + 1] = FL.Desesc(k) end end
        if #q > 0 then res.menc[#res.menc + 1] = { clave = clave, det = tonumber(det), quien = q } end
      end
    end
    res.general = {}
    for _, k in ipairs(FL.Partir(p[10] or "", ",")) do if k ~= "" and #res.general < 3 then res.general[#res.general + 1] = FL.Desesc(k) end end
  end
  FL.GuardarPublico(res)
end

function FL.VaciarPendientes() end   -- ya no se guarda nada para mandar después

function FL.RecibirRendimiento(tipo, datos, de)
  if tipo ~= "RC" or not FL.EsOficial() or not FL.roster[de] then return end
  local p = FL.Partir(datos, "^")
  local enc = { clave = FL.Desesc(p[1] or ""), jefe = FL.Desesc(p[2] or ""), banda = FL.Desesc(p[3] or ""), t = tonumber(p[4]), exito = p[5] == "1" }
  if enc.clave == "" or not enc.t then return end
  if tipo == "RM" then
    if not FL.EsOficial(de) then return end
    enc.dur = tonumber(p[6])
    if p[8] and p[8] ~= "" then enc.q = FL.Desesc(p[8]) end
    enc.por = {}
    for _, x in ipairs(FL.Partir(p[7] or "", "~")) do
      local c = FL.Partir(x, ":")
      if #c == 8 then
        enc.por[FL.Desesc(c[1])] = { clase = FL.Desesc(c[2]), d = tonumber(c[3]), h = tonumber(c[4]), i = tonumber(c[5]),
          di = tonumber(c[6]), dt = tonumber(c[7]), m = tonumber(c[8]) }
      end
    end
  else
    local mios = {}
    for _, x in ipairs(FL.Partir(p[6] or "", "~")) do
      local id, n = x:match("^(%d+):(%d+)$")
      if id then mios[tonumber(id)] = math.min(tonumber(n), 50) end
    end
    enc.cons = { [de] = mios }
    if p[7] and p[7] ~= "" then enc.q = FL.Desesc(p[7]) end
  end
  FL.GuardarEncuentro(enc, de)
end
