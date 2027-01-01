-- Oathbound: estado de cada banda (progreso de la semana, entregas, listas de deseos atadas, asistencia),
-- descripción de objetos (quién lo quiere), aviso de jefe muerto, botón del minimapa y panel de opciones.

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L
local UI = FL.UI

-------------------------------------------------------------------------------
-- Nombres de banda: el libro guarda el nombre que da GetInstanceInfo, el diario el suyo. Se comparan con manga ancha.
-------------------------------------------------------------------------------
local Simple = FL.NombreSimple   -- (Botin.lua) sin mayúsculas ni signos, y con el español llevado al inglés
function FL.MismaBanda(a, b)
  if not a or not b then return false end
  a, b = Simple(a), Simple(b)
  if a == "" or b == "" then return false end
  return a == b or a:find(b, 1, true) ~= nil or b:find(a, 1, true) ~= nil
end

function FL.BandaPorNombre(nombre)
  for i, b in ipairs(FL.BANDAS or {}) do if FL.MismaBanda(b.nombre, nombre) then return i, b end end
end

function FL.BandaActual()
  local nombre, tipo = FL.Instancia()
  if tipo == "raid" then return FL.BandaPorNombre(nombre) end
end

-- Bloqueo de esta semana según el juego (RequestRaidInfo pide los datos; llegan con UPDATE_INSTANCE_INFO).
local bloqueos = {}
local function LeerBloqueos()
  wipe(bloqueos)
  if not GetNumSavedInstances then return end
  for i = 1, GetNumSavedInstances() do
    local nombre, _, reinicio, _, bloqueado, _, _, esBanda, _, _, nEnc, progreso = GetSavedInstanceInfo(i)
    if nombre and bloqueado and reinicio and reinicio > 0 then
      local b = { nombre = nombre, reinicio = time() + reinicio, nEnc = nEnc or 0, progreso = progreso or 0, muertos = {} }
      for j = 1, (GetSavedInstanceEncounterInfo and nEnc or 0) do
        local ok, jefe, _, muerto = pcall(GetSavedInstanceEncounterInfo, i, j)
        if ok and jefe and muerto then b.muertos[jefe] = true end
      end
      local bi = FL.BandaPorNombre(nombre)
      if bi then bloqueos[bi] = b end
    end
  end
  if FL.Refrescar then FL.Refrescar() end
end
FL.Evento("UPDATE_INSTANCE_INFO", LeerBloqueos)
FL.Evento("PLAYER_ENTERING_WORLD", function() if RequestRaidInfo then pcall(RequestRaidInfo) end end)

-------------------------------------------------------------------------------
-- Estado de una banda. Devuelve:
-- { banda, semana = { muertos, total, jefes = { [nombre] = { muerto, cuando, intentos, objetos = {} } }, asistentes = {clave=true}, nAsistentes, objetos = n, ep = n },
--   historico = { noches, muertes = {[jefe]=n}, objetos = n }, listas = { {clave, pr, deseos = {...}} }, bloqueo, enCurso }
-------------------------------------------------------------------------------
function FL.EstadoBanda(bi)
  local b = FL.BANDAS[bi]
  if not b then return end
  local c = FL.Calcular()
  local ahora = time()
  local semanaActual = FL.Semana(ahora)
  local S = { muertos = 0, total = #b.jefes, jefes = {}, asistentes = {}, nAsistentes = 0, objetos = 0, ep = 0, noches = {}, grupos = {} }
  -- grupos de esta semana: una banda partida en dos sale como dos grupos, cada uno con su líder (apunte.q)
  local function Grupo(e, noche)
    local clave = noche .. "|" .. (e.q or "")
    local gr = S.grupos[clave]
    if not gr then
      gr = { clave = clave, lider = e.q, noche = noche, desde = e.t, jefes = {}, nJefes = 0, miembros = {}, nMiembros = 0, ep = 0, objetos = 0 }
      S.grupos[clave] = gr
    end
    if e.t < gr.desde then gr.desde = e.t end
    return gr
  end
  local H = { noches = {}, muertes = {}, objetos = 0 }
  for _, j in ipairs(b.jefes) do S.jefes[j.nombre] = { muerto = false, intentos = 0, objetos = {} } end
  local jefeDe = function(nombre) for _, j in ipairs(b.jefes) do if FL.MismaBanda(j.nombre, nombre) then return S.jefes[j.nombre] end end end
  for _, e in ipairs(c.lista) do
    local deBanda = e.b and FL.MismaBanda(e.b, b.nombre)
    local ob = e.i and FL.ObjetoBanda(e.i)
    if not deBanda and ob and FL.MismaBanda(ob.banda, b.nombre) then deBanda = true end
    if deBanda and e.k ~= "anula" and not c.anuladas[e.id] then
      local estaSemana = FL.Semana(e.t) == semanaActual
      local noche = FL.Noche(e.t, e.b or b.nombre)
      H.noches[noche] = true
      if e.k == "ep" then
        if estaSemana then
          S.noches[noche] = true
          S.ep = S.ep + (tonumber(e.v) or 0)
          if e.r ~= "reserva" then
            for _, p in ipairs(e.p or {}) do S.asistentes[p] = true end
          end
          local gr = Grupo(e, noche)
          gr.ep = gr.ep + (tonumber(e.v) or 0)
          if e.r ~= "reserva" then
            for _, p in ipairs(e.p or {}) do if not gr.miembros[p] then gr.miembros[p] = true; gr.nMiembros = gr.nMiembros + 1 end end
          end
          if e.j and not gr.jefes[e.j] then gr.jefes[e.j] = e.t; gr.nJefes = gr.nJefes + 1 end
        end
        local sj = e.j and e.r ~= "reserva" and jefeDe(e.j)
        if sj then
          H.muertes[e.j] = (H.muertes[e.j] or 0) + 1
          if estaSemana and not sj.muerto then sj.muerto = true; sj.cuando = e.t; S.muertos = S.muertos + 1 end
          if not sj.ultima or e.t > sj.ultima then sj.ultima = e.t end
        end
      elseif e.k == "gp" then
        H.objetos = H.objetos + 1
        if estaSemana then S.objetos = S.objetos + 1; local gr = Grupo(e, noche); gr.objetos = gr.objetos + 1 end
        local sj = (e.j and jefeDe(e.j)) or (ob and jefeDe(ob.jefe))
        if sj then sj.objetos[#sj.objetos + 1] = e end
      end
    end
  end
  -- intentos de la semana (medidor de combates: solo lo ve quien lo tenga)
  local g = FL.G()
  if g and g.rendimiento then
    local vistos = {}
    for _, fuente in ipairs({ g.rendimiento.enc or {}, g.rendimiento.pub or {} }) do
      for clave, enc in pairs(fuente) do
        if not vistos[clave] and enc.t and FL.Semana(enc.t) == semanaActual and enc.banda and FL.MismaBanda(enc.banda, b.nombre) then
          vistos[clave] = true
          local sj = jefeDe(enc.jefe)
          if sj then sj.intentos = sj.intentos + 1 end
        end
      end
    end
  end
  -- bloqueo del juego: completa lo que el libro no sepa
  local bl = bloqueos[bi]
  if bl then
    for jefe in pairs(bl.muertos) do
      local sj = jefeDe(jefe)
      if sj and not sj.muerto then sj.muerto = true; sj.porBloqueo = true; S.muertos = S.muertos + 1 end
    end
  end
  for _ in pairs(S.asistentes) do S.nAsistentes = S.nAsistentes + 1 end
  local nH = 0 for _ in pairs(H.noches) do nH = nH + 1 end
  H.nNoches = nH
  local nS = 0 for _ in pairs(S.noches) do nS = nS + 1 end
  S.nNoches = nS
  -- listas atadas a esta banda
  local listas = {}
  local claves = {}
  -- quien tenga en su lista algún objeto de esta banda (solo esos objetos)
  if g then for k in pairs(g.fichas) do claves[k] = true end end
  claves[FL.Yo()] = true
  for k in pairs(claves) do
    local d = {}
    for _, x in ipairs(FL.DeseosOrdenados(FL.DeseosDe(k))) do
      local ob = FL.ObjetoBanda(x.id)
      if ob and FL.MismaBanda(ob.banda, b.nombre) then d[#d + 1] = x end
    end
    if #d > 0 then listas[#listas + 1] = { clave = k, pr = FL.Jugador(k).pr, deseos = d } end
  end
  table.sort(listas, function(x, y) if x.pr ~= y.pr then return x.pr > y.pr end return x.clave < y.clave end)
  local actual = FL.BandaActual()
  local listaGrupos = {}
  for _, gr in pairs(S.grupos) do listaGrupos[#listaGrupos + 1] = gr end
  table.sort(listaGrupos, function(x, y) return x.desde > y.desde end)
  S.listaGrupos = listaGrupos
  return { banda = b, indice = bi, semana = S, historico = H, listas = listas, bloqueo = bl, enCurso = actual == bi }
end

-- Los EP y GP del libro repartidos por banda del calendario, para no leerlo entero por cada una: { atados a un evento,
-- sueltos }, siempre en el orden del libro. Se rehace cuando cambia la cuenta.
local porEvento
local function PorEvento(c)
  if porEvento and porEvento.c == c then return porEvento end
  local r = { c = c, atados = {}, sueltos = {}, pos = {} }
  for i, e in ipairs(c.lista) do
    if (e.k == "ep" or e.k == "gp") and not c.anuladas[e.id] then
      local l = r.sueltos
      if e.x ~= nil then l = r.atados[e.x] or {}; r.atados[e.x] = l end
      l[#l + 1] = e; r.pos[e] = i
    end
  end
  porEvento = r
  return r
end

-- Estado de una banda creada en el calendario (x de FL.Eventos): jefes muertos, asistentes, EP y objetos
-- de esa noche. Cuentan los apuntes atados al evento (x = id) y los de esa banda entre 1 h antes y 6 h después.
function FL.EstadoEvento(x)
  local c = FL.Calcular()
  local _, b = FL.BandaPorNombre(x.banda)
  local ahora = time()
  local desde, hasta = (x.cuando or 0) - 3600, (x.cuando or 0) + 6 * 3600
  local E = { evento = x, banda = b, jefes = {}, muertos = 0, total = b and #b.jefes or 0, asistentes = {}, listaAsistentes = {}, nAsistentes = 0, ep = 0, objetos = {} }
  local porJefe = {}
  if b then for _, j in ipairs(b.jefes) do local sj = { nombre = j.nombre, retrato = j.retrato, muerto = false }; E.jefes[#E.jefes + 1] = sj; porJefe[j.nombre] = sj end end
  local function jefeDe(n)
    if not n then return nil end
    if porJefe[n] then return porJefe[n] end
    for nombre, sj in pairs(porJefe) do if FL.MismaBanda(nombre, n) then return sj end end
  end
  local P = PorEvento(c)
  local suyos = {}
  for _, e in ipairs(P.atados[x.id] or {}) do suyos[#suyos + 1] = e end
  local nAtados = #suyos
  -- los sueltos van por fecha: se salta a los de esa noche
  local n1, n2 = 1, #P.sueltos + 1
  while n1 < n2 do
    local m = math.floor((n1 + n2) / 2)
    if P.sueltos[m].t < desde then n1 = m + 1 else n2 = m end
  end
  for i = n1, #P.sueltos do
    local e = P.sueltos[i]
    if e.t > hasta then break end
    local ob = e.i and FL.ObjetoBanda(e.i)
    if b and ((e.b and FL.MismaBanda(e.b, b.nombre)) or (ob and FL.MismaBanda(ob.banda, b.nombre))) then suyos[#suyos + 1] = e end
  end
  if nAtados > 0 and #suyos > nAtados then table.sort(suyos, function(p, q) return P.pos[p] < P.pos[q] end) end
  for _, e in ipairs(suyos) do
    if e.k == "ep" then
      E.ep = E.ep + (tonumber(e.v) or 0)
      if e.r ~= "reserva" then
        for _, p in ipairs(e.p or {}) do
          if not E.asistentes[p] then E.asistentes[p] = true; E.nAsistentes = E.nAsistentes + 1; E.listaAsistentes[#E.listaAsistentes + 1] = p end
        end
      end
      local sj = e.r ~= "reserva" and jefeDe(e.j) or nil
      if sj and not sj.muerto then sj.muerto = true; sj.cuando = e.t; E.muertos = E.muertos + 1 end
    else
      E.objetos[#E.objetos + 1] = e
    end
  end
  table.sort(E.listaAsistentes)
  if x.cancelado then E.estado = "cancelada"
  elseif ahora < desde then E.estado = "proxima"
  elseif ahora <= hasta then E.estado = "encurso"
  else E.estado = "hecha" end
  return E
end

-- Una línea por banda para resúmenes: "Hyjal Summit: 5/13 esta semana · 3 listas".
function FL.ResumenBanda(bi)
  local E = FL.EstadoBanda(bi)
  if not E then return "" end
  return (L["%s: %d/%d jefes esta semana · %d entregas · %d listas"]):format(E.banda.nombre, E.semana.muertos, E.semana.total, E.semana.objetos, #E.listas)
end


-------------------------------------------------------------------------------
-- Jefe muerto: se recuerda para los apuntes y, si llevas la banda y eres oficial, un aviso da el EP con un clic.
-------------------------------------------------------------------------------
-- ¿Ya apuntó alguien el EP de este jefe hace poco? (para no darlo dos veces si hay dos oficiales)
-- (de mi grupo: con mi mismo líder o conmigo en la lista, porque el líder puede haber cambiado desde entonces)
local function DeMiGrupo(e)
  if not e.q or not FL.LiderBanda() or e.q == FL.LiderBanda() then return true end
  local yo = FL.Yo()
  for _, p in ipairs(e.p or {}) do if p == yo then return true end end
  return false
end
local function YaApuntado(jefe)
  local ahora = time()
  for _, e in ipairs(FL.Calcular().lista) do
    if e.k == "ep" and e.j and e.r ~= "reserva" and ahora - e.t < 900 and FL.MismoNombre(e.j, jefe) and DeMiGrupo(e) then return e end
  end
end

FL.YaApuntadoJefe = YaApuntado

local aviso
local function Aviso(jefe)
  if not aviso then
    aviso = UI.Dialogo("OathboundAviso", 340, 108, L["Oathbound"])
    aviso:SetPoint("TOP", 0, -160)
    aviso.retrato = UI.Retrato(aviso, 36); aviso.retrato:SetPoint("TOPLEFT", 14, -26)
    aviso.t = UI.Texto(aviso, "GameFontNormal", 260); aviso.t:SetPoint("TOP", 14, -36); aviso.t:SetJustifyH("CENTER")
    aviso.dar = UI.Boton(aviso, L["Dar EP"], 170, 24, function()
      local ya = YaApuntado(aviso.jefe)
      if ya and not aviso.confirmado then
        aviso.confirmado = true
        FL.Msg((L["Ojo: %s ya apuntó EP por %s hace %s. Pulsa otra vez si de verdad quieres darlo dos veces."]):format(FL.Corto(ya.a), aviso.jefe, FL.Hace(ya.t)))
        return
      end
      aviso.confirmado = nil
      local p = FL.MiembrosBanda()
      local v = FL.Reglas().epJefe or 10
      local nombre, tipo = FL.Instancia()
      local e, err = FL.Apuntar({ k = "ep", p = p, v = v, m = L["Jefe muerto: "] .. aviso.jefe, b = (tipo == "raid" or tipo == "party") and nombre or nil, j = aviso.jefe })
      if e then FL.Msg((L["%s EP a %d jugadores por %s."]):format(FL.Num(v), #p, aviso.jefe)) else FL.Msg(err) end
      aviso:Hide()
    end, L["Apunta el EP de jefe a todos los que están en la banda ahora mismo."])
    aviso.dar:SetPoint("BOTTOMLEFT", 16, 10); aviso.dar:Destacar()
    UI.Boton(aviso, L["Ahora no"], 100, 24, function() aviso:Hide() end):SetPoint("BOTTOMRIGHT", -16, 10)
  end
  aviso.jefe = jefe
  local jc = FL.JefeConocido(jefe)
  aviso.retrato:SetShown(jc and jc.jefe.retrato ~= nil)
  if jc and jc.jefe.retrato then aviso.retrato:Poner(jc.jefe.retrato) end
  aviso.t:SetText(L["Jefe muerto: |cffffffff"] .. jefe .. "|r")
  aviso.dar:SetText((L["Dar %s EP a la banda"]):format(FL.Num(FL.Reglas().epJefe or 10)))
  aviso:Show()
end

-- Cuando llega el apunte de otro oficial para este jefe, el aviso se cierra solo.
function FL.AlApunteNuevo(e)
  if e.k == "ep" and e.j and aviso and aviso:IsShown() and FL.MismoNombre(aviso.jefe, e.j) and e.a ~= FL.Yo() and DeMiGrupo(e) then
    aviso:Hide()
  end
end

-------------------------------------------------------------------------------
-- EP automático en las bandas del calendario (regla epAuto): lo apunta un solo addon, el del
-- «encargado» (líder si es oficial con addon; si no, maestro despojador; si no, el primer oficial
-- con addon de la banda). Jefe muerto: EP a los presentes. A la hora programada: puntualidad a los
-- presentes y reserva a los apuntados que están conectados y fuera de la banda.
-------------------------------------------------------------------------------
local function TieneAddon(clave)
  if clave == FL.Yo() then return true end
  local g = FL.G()
  return g and g.fichas and g.fichas[clave] ~= nil
end

-- Quién puede apuntar el EP automático en mi banda, en orden de relevo: líder, maestro despojador y después
-- los demás por su sitio en la banda. Solo oficiales con addon y conectados. El primero es el encargado; los
-- siguientes son suplentes y solo apuntan si al llegar su turno todavía no hay apunte.
function FL.CandidatosEP()
  local l, visto = {}, {}
  if not IsInRaid() then return l end
  local conectado = {}
  local orden = {}
  for i = 1, GetNumGroupMembers() do
    local n, _, _, _, _, _, _, online = GetRaidRosterInfo(i)
    local c = FL.ClaveUnidad("raid" .. i)
    if not c then c = n and not FL.Secreto(n) and FL.Clave(n) or nil end
    if c then orden[#orden + 1] = c; conectado[c] = online ~= false end
  end
  local function Mete(c)
    if c and not visto[c] and conectado[c] ~= false and FL.EsOficial(c) and TieneAddon(c) then visto[c] = true; l[#l + 1] = c end
  end
  Mete(FL.LiderBanda())
  Mete(FL.MaestroDespojador and FL.MaestroDespojador())
  for _, c in ipairs(orden) do Mete(c) end
  return l
end

-- Clave de quien apunta el EP automático en mi banda (nil fuera de banda o sin nadie que valga).
function FL.Encargado()
  return FL.CandidatosEP()[1]
end

-- Mi turno entre los candidatos: 0 = encargado, 1 = primer suplente... nil si no puedo apuntar.
function FL.TurnoEP()
  local yo = FL.Yo()
  for i, c in ipairs(FL.CandidatosEP()) do if c == yo then return i - 1 end end
  return nil
end

-- La banda del calendario que toca ahora: misma banda que la instancia (si estoy dentro) y hora
-- programada entre hace 6 h y dentro de 1 h. Fuera de instancia vale cualquier banda en esa ventana; en una
-- mazmorra, un campo de batalla u otra banda, ninguna (un jefe de UBRS tras la raid no es un jefe de la raid).
local function EsSuSitio(x)
  local _, tipo, plazas = FL.Instancia()
  if tipo == nil or tipo == "none" then return true, false end
  if tipo ~= "raid" then return false, true end
  local bi = FL.BandaActual()
  if bi then return FL.BANDAS[bi].nombre == x.banda, true end
  -- una banda que no reconozco: solo si es del tamaño de la programada (por si cambia de número de mapa)
  local _, b = FL.BandaPorNombre(x.banda)
  return b ~= nil and plazas == b.tam, true
end
function FL.EventoActivo()
  if not FL.G() then return nil end
  local ahora = time()
  local mejor
  for _, x in ipairs(FL.EventosProximos(false, true)) do   -- solo bandas del libro: de aquí salen puntos
    local c = x.cuando or 0
    if c - 3600 <= ahora and ahora <= c + 6 * 3600 and EsSuSitio(x) then
      if not mejor or math.abs(c - ahora) < math.abs((mejor.cuando or 0) - ahora) then mejor = x end
    end
  end
  return mejor
end

local function EPAutomatico()
  return (FL.Reglas().epAuto or 0) >= 1 and not FL.modoPrueba
end

-- ¿Ya hay apunte de puntualidad o reserva (r) para esta banda del calendario (x)?
-- (a alguien de esta gente: el de otro grupo no cuenta)
local function YaDado(idEvento, r, gente)
  local mia = {}
  for _, p in ipairs(gente) do mia[p] = true end
  for _, e in ipairs(FL.Calcular().lista) do
    if e.k == "ep" and e.x == idEvento and e.r == r and not e.j then
      for _, p in ipairs(e.p or {}) do if mia[p] then return e end end
    end
  end
end

-- ¿El grupo en el que estoy es el de la banda x? Dentro de ella, sí. Fuera, si al menos la mitad son de la hermandad y
-- ha venido un tercio de los apuntados: un oficial que a esa hora está en otra cosa no debe cobrarle la puntualidad.
local function EsElGrupo(x, presentes)
  local sitio, dentro = EsSuSitio(x)
  if not sitio then return false end
  if dentro then return true end
  local esta, nuestros, vienen = {}, 0, 0
  for _, c in ipairs(presentes) do esta[c] = true; if FL.roster[c] then nuestros = nuestros + 1 end end
  for _, i in ipairs(x.si or {}) do if esta[i.clave] then vienen = vienen + 1 end end
  return nuestros * 2 >= #presentes and vienen * 3 >= #(x.si or {})
end

-- Apuntados en reserva a la banda x que están conectados y no están entre los presentes.
function FL.ReservaDisponible(x, presentes)
  local dentro = {}
  for _, k in ipairs(presentes or {}) do dentro[k] = true end
  local l = {}
  for _, i in ipairs(x.reserva or {}) do if not dentro[i.clave] and FL.Conectado(i.clave) then l[#l + 1] = i.clave end end
  return l
end

-- Jefe muerto en una banda del calendario: apunta el EP sin pulsar nada el encargado; cada suplente espera
-- 6 s más que el anterior y solo apunta si sigue sin haber apunte (encargado caído, fuera del combate o sin
-- datos). Si aun así se cruzan dos apuntes, el libro cuenta solo el primero (ver FL.Calcular).
-- Devuelve true si este addon se ocupa (ahora o cuando le toque).
local ESPERA_SUPLENTE = 6
local function EPJefeAutomatico(jefe, alFallar, guardados)
  if not EPAutomatico() or not IsInRaid() or not FL.EsOficial() then return false end
  local x = FL.EventoActivo()
  local turno = FL.TurnoEP()
  if not x or not turno then return false end
  if FL.BandaSinPuntos(x.banda) then return true end   -- banda de 10: va a dados y sin puntos; «me ocupo» = no hay nada que apuntar
  local presentes = guardados or FL.MiembrosBanda()   -- los que estaban al morir el jefe, no los que queden cuando toque el turno
  local function Apuntar()
    if FL.db then FL.db.jefePendiente = nil end
    if YaApuntado(jefe) then return end
    local v = FL.Reglas().epJefe or 10
    local e, err = FL.Apuntar({ k = "ep", p = presentes, v = v, m = L["Jefe muerto: "] .. jefe, b = x.banda, j = jefe, x = x.id })
    if not e then FL.Msg(err); if alFallar then alFallar() end return end
    -- la reserva disponible cobra su parte de cada jefe (regla epReserva, % del EP de jefe)
    local parte = v * (tonumber(FL.Reglas().epReserva) or 0) / 100
    local reserva = FL.ReservaDisponible(x, presentes)
    if parte > 0 and #reserva > 0 then
      FL.Apuntar({ k = "ep", p = reserva, v = parte, m = L["Reserva disponible: "] .. jefe, b = x.banda, j = jefe, x = x.id, r = "reserva" })
    end
  end
  if turno == 0 then Apuntar() else C_Timer.After(math.min(turno, 5) * ESPERA_SUPLENTE, Apuntar) end
  return true
end

-- A la hora programada: puntualidad a los presentes y reserva a los apuntados conectados que no están.
local grupoDesde = {}   -- [id de la banda] = cuándo vi formado el grupo, ya pasada la hora
local function EPHoraAutomatico()
  if not EPAutomatico() or not IsInRaid() or not FL.EsOficial() or not FL.G() then return end
  local ahora = time()
  for _, x in ipairs(FL.EventosProximos(false, true)) do   -- solo bandas del libro: de aquí salen puntos
    local c = x.cuando or 0
    -- ventana de 10 minutos desde la hora programada; después ya no se da solo. Cada suplente entra un minuto después
    -- que el anterior, por si el addon del encargado no responde.
    local turno = c <= ahora and ahora < c + 600 and not FL.BandaSinPuntos(x.banda) and FL.TurnoEP()
    local p = turno and FL.MiembrosBanda()
    if p and EsElGrupo(x, p) then
      -- el minuto de cada suplente cuenta desde que la banda está formada: si se forma tarde, no apuntan todos a la vez
      grupoDesde[x.id] = grupoDesde[x.id] or ahora
      local v = FL.Reglas().epPuntual or 5
      if ahora >= grupoDesde[x.id] + math.min(turno, 5) * 60 and not YaDado(x.id, "puntual", p) then
        FL.Apuntar({ k = "ep", p = p, v = v, m = L["Puntualidad: "] .. x.banda, b = x.banda, x = x.id, r = "puntual" })
        local reserva = FL.ReservaDisponible(x, p)
        local parte = v * (tonumber(FL.Reglas().epReserva) or 0) / 100
        if #reserva > 0 and parte > 0 and not YaDado(x.id, "reserva", reserva) then
          FL.Apuntar({ k = "ep", p = reserva, v = parte, m = L["Reserva disponible: "] .. x.banda, b = x.banda, x = x.id, r = "reserva" })
        end
      end
    end
  end
end
C_Timer.NewTicker(30, function() pcall(EPHoraAutomatico) end)
FL.EPHoraAutomatico = EPHoraAutomatico

-- Banda a dados: no hay EP que diga quién estuvo dentro, así que el encargado deja un apunte «jugaron» con los
-- presentes que aún no constan esa noche. No mueve puntos ni asistencia; solo lo lee la vista de rotación. Cada
-- suplente espera 6 s más que el anterior, y quien llega después solo añade a quien falte.
local function ApuntarJugaron()
  if not IsInRaid() or not FL.EsOficial() or not FL.G() then return end
  local turno = FL.TurnoEP()
  if not turno then return end
  local presentes = FL.MiembrosBanda()
  C_Timer.After(2 + turno * 6, function()
    local x = FL.EventoActivo()
    if not x or not FL.BandaSinPuntos(x.banda) then return end
    local noche, ya = FL.Noche(time(), x.banda), {}
    local c = FL.Calcular()
    for i = #c.lista, 1, -1 do
      local e = c.lista[i]
      if e.t < time() - 12 * 3600 then break end
      if e.k == "jugaron" and e.x == x.id and not c.anuladas[e.id] and FL.Noche(e.t, e.b) == noche then
        for _, p in ipairs(e.p or {}) do ya[p] = true end
      end
    end
    local nuevos = {}
    for _, p in ipairs(presentes) do if not ya[p] then nuevos[#nuevos + 1] = p end end
    if #nuevos > 0 then FL.Apuntar({ k = "jugaron", p = nuevos, b = x.banda, x = x.id }) end
  end)
end

-- Al morir un jefe en una banda del calendario: qué apuntados («Voy» o «Reserva») que no están dentro siguen
-- conectados. No da ni quita nada: es el dato que ve el administrador para decidir la reserva a mano.
-- Lo deja el encargado; cada suplente espera 6 s más y solo apunta si sigue sin estar.
local function ApuntarConectados(jefe)
  if not IsInRaid() or not FL.EsOficial() or not FL.G() or FL.modoPrueba then return end
  local turno = FL.TurnoEP()
  local x = FL.EventoActivo()
  if not turno or not x then return end
  local dentro, fuera = {}, {}
  for _, k in ipairs(FL.MiembrosBanda()) do dentro[k] = true end
  for _, l in ipairs({ x.si or {}, x.reserva or {} }) do
    for _, i in ipairs(l) do
      if not dentro[i.clave] and FL.Conectado(i.clave) then fuera[#fuera + 1] = i.clave end
    end
  end
  local idEv, banda = x.id, x.banda
  C_Timer.After(3 + math.min(turno, 5) * 6, function()
    local c = FL.Calcular()
    for i = #c.lista, 1, -1 do
      local e = c.lista[i]
      if e.t < time() - 900 then break end
      if e.k == "conect" and e.x == idEv and e.n == jefe and not c.anuladas[e.id] then return end
    end
    FL.Apuntar({ k = "conect", b = banda, x = idEv, n = jefe, p = #fuera > 0 and fuera or nil })
  end)
end

FL.Evento("ENCOUNTER_END", function(id, nombre, _, _, exito)
  if FL.Secreto(nombre) then nombre = nil end
  if FL.Secreto(exito) then exito = nil end
  if exito ~= 1 and exito ~= true then return end
  nombre = FL.NombreJefe(id, nombre) or L["Jefe"]
  FL.ultimoJefe = { nombre = nombre, cuando = GetTime() }
  local llevo = UnitIsGroupLeader("player") or (FL.SoyMaestroDespojador and FL.SoyMaestroDespojador())
  ApuntarConectados(nombre)
  -- banda de 10: a dados y sin puntos, así que ni EP automático ni aviso para darlo
  local inst, tipoInst = FL.Instancia()
  if (tipoInst == "raid" or tipoInst == "party") and FL.BandaSinPuntos(inst) then
    ApuntarJugaron()
    if FL.Refrescar then FL.Refrescar() end
    return
  end
  -- Si recargo la interfaz (o se me cae el juego) antes de apuntar, al volver sigo donde estaba: ver ReanudarJefe.
  if FL.db and IsInRaid() and FL.EsOficial() then FL.db.jefePendiente = { j = nombre, t = time(), p = FL.MiembrosBanda() } end
  C_Timer.After(2, function()
    -- EP automático si es una banda del calendario; si no (o si no soy el encargado), el aviso de siempre
    -- a quien lleva la banda, y como red: si el encargado no apunta en 90 s, el aviso también.
    local auto = EPAutomatico() and IsInRaid() and FL.EventoActivo() ~= nil
    local puedoAvisar = tipoInst == "raid" and FL.op and FL.op.avisoJefe ~= false and IsInRaid() and llevo and FL.EsOficial()
    if auto and EPJefeAutomatico(nombre, function() if puedoAvisar then Aviso(nombre) end end) then
      -- red de seguridad: si al cabo de 90 s sigue sin apunte (nadie pudo), quien lleva la banda recibe el aviso con botón
      if puedoAvisar then C_Timer.After(90, function() if not YaApuntado(nombre) then Aviso(nombre) end end) end
      return
    end
    if FL.db then FL.db.jefePendiente = nil end   -- no me toca apuntarlo solo: nada que retomar tras una recarga
    if puedoAvisar then
      if auto then
        C_Timer.After(90, function() if not YaApuntado(nombre) then Aviso(nombre) end end)
      elseif not YaApuntado(nombre) then
        Aviso(nombre)
      end
    end
  end)
  if FL.Refrescar then FL.Refrescar() end
end)

-- Jefe muerto justo antes de recargar: lo guardado al morir (jefe y presentes) se retoma al volver, si han pasado
-- menos de 10 minutos y sigue sin apunte. Sin esto, con un solo oficial en la banda ese jefe se quedaba sin EP.
local function ReanudarJefe(intento)
  local x = FL.db and FL.db.jefePendiente
  if not x then return end
  local ahora = time()
  if type(x) ~= "table" or type(x.j) ~= "string" or type(x.t) ~= "number" or type(x.p) ~= "table" or ahora - x.t > 600 or ahora < x.t - 60 then
    FL.db.jefePendiente = nil
    return
  end
  if not IsInRaid() or not FL.G() or not FL.EsOficial() then   -- la hermandad y la banda tardan unos segundos en cargar
    if intento < 4 then C_Timer.After(10, function() ReanudarJefe(intento + 1) end) end
    return
  end
  FL.db.jefePendiente = nil
  local inst, tipoInst = FL.Instancia()
  if (tipoInst == "raid" or tipoInst == "party") and FL.BandaSinPuntos(inst) then return end
  if YaApuntado(x.j) then return end
  FL.ultimoJefe = FL.ultimoJefe or { nombre = x.j, cuando = GetTime() - (ahora - x.t) }
  local llevo = UnitIsGroupLeader("player") or (FL.SoyMaestroDespojador and FL.SoyMaestroDespojador())
  local puedoAvisar = tipoInst == "raid" and FL.op and FL.op.avisoJefe ~= false and llevo
  if EPAutomatico() and FL.EventoActivo() ~= nil and EPJefeAutomatico(x.j, function() if puedoAvisar then Aviso(x.j) end end, x.p) then return end
  if puedoAvisar then Aviso(x.j) end
end
FL.Evento("PLAYER_ENTERING_WORLD", function() C_Timer.After(5, function() ReanudarJefe(1) end) end)

-------------------------------------------------------------------------------
-- Botón del minimapa
-------------------------------------------------------------------------------
local mm = CreateFrame("Button", "OathboundMinimapa", Minimap)
mm:SetSize(32, 32); mm:SetFrameStrata("MEDIUM"); mm:SetFrameLevel(8); mm:SetMovable(true)
mm:RegisterForClicks("LeftButtonUp", "RightButtonUp"); mm:RegisterForDrag("LeftButton")
-- Misma receta que LibDBIcon (los botones de otros addons): fondo redondo, icono de 17 px sin máscara y el aro encima.
-- La máscara de retrato (SetMask) pintaba el icono a franjas en Forever.
-- Medido sobre capturas del juego: el hueco opaco del aro tiene 21,6 de diámetro con centro en (16.6, -15.75) y el aro llega
-- hasta 25,3. El logo mide 23, así que su canto rojo queda metido bajo el aro en todo el borde, aunque la escala lo redondee.
local mmFondo = mm:CreateTexture(nil, "BACKGROUND"); mmFondo:SetSize(23, 23); mmFondo:SetPoint("CENTER", mm, "TOPLEFT", 16.6, -15.75)
mmFondo:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
local mmTex = mm:CreateTexture(nil, "ARTWORK"); mmTex:SetSize(23, 23); mmTex:SetPoint("CENTER", mm, "TOPLEFT", 16.6, -15.75)
mmTex:SetTexture(UI.RUTA_ICONO_MINI); mmTex:SetTexCoord(0, 1, 0, 1)
FL.mmTex = mmTex
local mmAro = mm:CreateTexture(nil, "OVERLAY"); mmAro:SetSize(53, 53); mmAro:SetPoint("TOPLEFT"); mmAro:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
mm:Hide()

local function Colocar()
  if not FL.op or not FL.op.minimapa then mm:Hide() return end
  local a = math.rad(FL.op.angulo or 210)
  local r = ((Minimap:GetWidth() or 140) / 2) + 6
  mm:ClearAllPoints(); mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
    mm:Show()
end
FL.ColocarMinimapa = Colocar

mm:SetScript("OnDragStart", function(self)
  self:SetScript("OnUpdate", function()
    local mx, my = Minimap:GetCenter(); local cx, cy = GetCursorPosition(); local s = Minimap:GetEffectiveScale()
    if mx and cx then FL.op.angulo = math.deg(math.atan2(cy / s - my, cx / s - mx)); Colocar() end
  end)
end)
mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
-- Botín a medias de repartir: un número sobre el icono (y el botón de la barra lateral, que solo sale entonces).
local globo = CreateFrame("Frame", nil, mm); globo:SetSize(16, 16); globo:SetPoint("TOPRIGHT", 3, 3); globo:SetFrameLevel(12)
UI.Redondo(globo, UI.C.brasa[1], UI.C.brasa[2], UI.C.brasa[3], 1, 5)
globo.t = UI.Texto(globo, "GameFontNormalSmall", 16); globo.t:SetPoint("CENTER", 0, 0); globo.t:SetJustifyH("CENTER"); globo.t:SetWordWrap(false)
globo:Hide()
FL.mmGlobo = globo
function FL.PintarPendiente()
  local n = FL.BotinPendiente()
  globo:SetShown(n > 0); globo.t:SetText(UI.Color(UI.SOBRE, tostring(n)))
  if FL.PintarRepartir then FL.PintarRepartir(n) end
end
-- Clic: la ventana, o el reparto si hay botín a medias. Clic derecho: el reparto a los oficiales; a los demás, su lista.
function FL.ClicIcono(boton)
  FL.PintarPendiente()
  local oficial = FL.EsOficial()
  if boton == "RightButton" then
    if oficial then FL.AbrirReparto() else FL.Mostrar("inicio") end
  elseif FL.BotinPendiente() > 0 and not FL.RepartoAbierto() then FL.AbrirReparto()
  else FL.Alternar() end
end
mm:SetScript("OnClick", function(_, boton) FL.ClicIcono(boton) end)
mm:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:AddLine(L["|cff33cc99Oathbound|r"])
  if FL.G() then
    local j = FL.Jugador(FL.Yo())
    GameTooltip:AddDoubleLine(L["Tu prioridad"], (L["PR %s · EP %s · GP %s"]):format(FL.Num(j.pr, 2), FL.Num(j.ep, 1), FL.Num(j.gpTotal, 1)), 0.8, 0.8, 0.8, 1, 1, 1)
    local cupos, plan = FL.CuposDeseo()
    if #plan > 0 then
      GameTooltip:AddDoubleLine(L["Tu lista"], (L["%d objetos, tus puntos cubren %d"]):format(#plan, cupos), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    local bi = FL.BandaActual()
    if bi then GameTooltip:AddLine(FL.ResumenBanda(bi), 1, 0.54, 0.24) end
  end
  local prox = FL.ProximaBanda and FL.ProximaBanda()
  if prox then
    local mia = FL.MiInscripcion(prox)
    GameTooltip:AddDoubleLine(L["Próxima banda"], FL.TextoEvento(prox) .. " · " .. (mia and (FL.MiEstado(prox) == "si" and L["vas"] or FL.MiEstado(prox) == "reserva" and L["en reserva"] or L["no vas"]) or L["sin apuntar"]), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  FL.PintarPendiente()
  local n = FL.BotinPendiente()
  if n > 0 then GameTooltip:AddLine(n == 1 and L["1 objeto por repartir"] or (L["%d objetos por repartir"]):format(n), 1, 0.54, 0.24) end
  GameTooltip:AddLine(n > 0 and not FL.RepartoAbierto() and L["Clic: repartir el botín"]
    or (FL.EsOficial() and L["Clic: abrir · Clic derecho: repartir botín"] or L["Clic: abrir · Clic derecho: mi lista"]), 0.7, 0.7, 0.7)
  GameTooltip:Show()
end)
mm:SetScript("OnLeave", function() GameTooltip:Hide() end)
FL.Evento("PLAYER_LOGIN", Colocar)

-------------------------------------------------------------------------------
-- Opciones (Opciones > AddOns > Oathbound) y /ob opciones
-------------------------------------------------------------------------------
FL.OPCIONES = {
  { "minimapa", L["Botón en el minimapa"], L["Quítalo si usas otro acceso; /ob abre la ventana igual."] },
  { "avisoJefe", L["Aviso de EP al matar un jefe"], L["Solo si llevas la banda y eres oficial: un botón da el EP de jefe a todos."] },
  { "abrirReparto", L["Abrir el reparto al saquear como maestro despojador"], L["Al abrir el cadáver con objetos épicos, se abre la ventana de reparto (solo oficiales)."] },
  { "pedirBotin", L["Avisarme cuando el oficial reparte botín"], L["La ventana pequeña con Principal, Segunda o Paso. Si la quitas, no podrás pedir nada."] },
  { "anunciar", L["Anunciar las entregas en el chat de banda"], L["Quién se lo lleva, por qué y cuánto GP."] },
  { "elegidos", L["Ventana de botín del jefe para toda la banda"], L["Quien abre el cadáver manda la lista de objetos y a todos se les abre una ventana con, en cada objeto, a quién le toca, el segundo y el tercero."] },
}

local opciones
local function ConstruirOpciones()
  if opciones then return opciones end
  opciones = CreateFrame("Frame", "OathboundOpciones")
  opciones.name = L["Oathbound"]
  local t = opciones:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge"); t:SetPoint("TOPLEFT", 16, -16); t:SetText(L["Oathbound "] .. FL.VersionCompleta())
  local s = opciones:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"); s:SetPoint("TOPLEFT", 16, -40); s:SetWidth(560); s:SetJustifyH("LEFT")
  s:SetText(L["Reparto de botín por puntos (EPGP) con historial público. La ventana se abre con el botón del minimapa (o con /ob). Las reglas del reparto las cambian los administradores en la ventana, no aquí."])
  local y = -80
  opciones.casillas = {}
  for _, o in ipairs(FL.OPCIONES) do
    local cb = UI.Casilla(opciones, o[2], function(si) FL.op[o[1]] = si; if o[1] == "minimapa" then Colocar() end end, o[3])
    cb:SetPoint("TOPLEFT", 16, y)
    opciones.casillas[o[1]] = cb
    y = y - 30
  end
  opciones:SetScript("OnShow", function() for k, cb in pairs(opciones.casillas) do cb:SetChecked(FL.op[k] and true or false) end end)
  local b = UI.Boton(opciones, L["Abrir Oathbound"], 160, 24, function() FL.Mostrar() end)
  b:SetPoint("TOPLEFT", 16, y - 10)
  return opciones
end



local categoria
local function RegistrarOpciones()
  local p = ConstruirOpciones()
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, p, p.name)
    if ok and cat then categoria = cat; pcall(Settings.RegisterAddOnCategory, cat) return end
  end
  if InterfaceOptions_AddCategory then pcall(InterfaceOptions_AddCategory, p) end
end
FL.Evento("PLAYER_LOGIN", RegistrarOpciones)

function FL.AbrirOpciones()
  if categoria and Settings and Settings.OpenToCategory then pcall(Settings.OpenToCategory, categoria:GetID()) return end
  if InterfaceOptionsFrame_OpenToCategory and opciones then pcall(InterfaceOptionsFrame_OpenToCategory, opciones); pcall(InterfaceOptionsFrame_OpenToCategory, opciones) return end
  FL.Msg(L["Opciones: "] .. (FL.op and table.concat((function() local l = {} for _, o in ipairs(FL.OPCIONES) do l[#l + 1] = o[2] .. ": " .. (FL.op[o[1]] and "sí" or "no") end return l end)(), " · ") or ""))
end

-- Retratos de jefes: se pintan una vez al entrar en el juego y quedan guardados para toda la sesión.
local precalentado
FL.Evento("PLAYER_ENTERING_WORLD", function()
  if precalentado then return end
  precalentado = true
  C_Timer.After(30, function()   -- pasado el barullo de la entrada, y sin prisa: uno cada dos segundos
    local l = {}
    for _, b in ipairs(FL.BANDAS or {}) do for _, j in ipairs(b.jefes) do if j.retrato then l[#l + 1] = j.retrato end end end
    UI.PrecalentarRetratos(l)
  end)
end)

-------------------------------------------------------------------------------
-- Calendario de bandas: los oficiales crean la banda (fecha, plazas, nota); cada uno se apunta
-- si hay hueco (si no, queda en reserva) y todos ven quién va. Todo va en el libro.
-------------------------------------------------------------------------------
-- soloFirmes = true: solo lo que está en el libro (lo que llegó de un oficial). Es lo que usan los puntos.
-- Sin él se añade lo «prestado»: bandas e inscripciones que pasó otro miembro mientras no había oficiales
-- conectados (g.prov, ver Sync.lua). Lo prestado solo se enseña: nunca entra en el libro ni da puntos.
-- El resultado se guarda hasta que cambie algo (libro, préstamos, firmas o hermandad): una sola pantalla lo pide muchas
-- veces y cada vuelta lee el libro entero. Quien lo recibe no debe modificarlo.
local eventos = {}
function FL.Eventos(soloFirmes)
  local c = FL.Calcular()
  local g = FL.G()
  local cual = soloFirmes and "firmes" or "todos"
  local m = eventos[cual]
  if m and m.c == c and m.cambios == FL.cambios and m.prov == (g and g.prov) then return m.orden, m.ev end
  local lista, prestado = c.lista, nil
  if not soloFirmes and g and g.prov and next(g.prov) then
    local extra = {}
    for id, x in pairs(g.prov) do
      local e = x.e
      if not g.libro[id] and FL.Valido(e) and (e.k == "evento" or e.k == "inscr") and e.t >= (c.corte or 0) and not c.anuladas[id] then
        local vale
        if e.k == "evento" then
          -- una banda prestada solo vale si su autor es oficial hoy (rango del juego) y trae su firma
          vale = FL.FirmaValida ~= nil and FL.FirmaValida(e)
        else
          vale = e.p[1] == e.a
        end
        if vale then extra[#extra + 1] = e end
      end
    end
    if #extra > 0 then
      prestado = {}
      lista = {}
      for _, e in ipairs(c.lista) do lista[#lista + 1] = e end
      for _, e in ipairs(extra) do lista[#lista + 1] = e; prestado[e.id] = true end
      table.sort(lista, FL.ApunteAntes)
    end
  end
  local ev, orden = {}, {}
  for _, e in ipairs(lista) do
    local pr = prestado and prestado[e.id]
    if e.k == "evento" and not c.anuladas[e.id] then
      local id = e.x or e.id
      local x = ev[id]
      if not x then x = { id = id, inscritos = {}, creador = e.a, creado = e.t, prov = pr or nil }; ev[id] = x; orden[#orden + 1] = x end
      x.banda = e.b; x.cuando = e.l; x.plazas = e.v or 0; x.nota = e.m; x.autor = e.a; x.editado = e.t
      if e.z == "cancelado" then x.cancelado = true end
    elseif e.k == "inscr" and e.x and ev[e.x] and e.p and e.p[1] then
      ev[e.x].inscritos[e.p[1]] = { estado = e.z, t = e.t, nota = e.n, prov = pr or nil }
    elseif e.k == "sitio" and ev[e.x] and not c.anuladas[e.id] then
      local x = ev[e.x]
      x.sitio = x.sitio or {}; x.sitio[e.p[1]] = e.z == "reserva" or nil
    end
  end
  for _, x in ipairs(orden) do
    if x.prov then x.nota = (x.nota and x.nota ~= "" and (x.nota .. " · ") or "") .. L["sin confirmar por un oficial"] end
  end
  for _, x in ipairs(orden) do
    local l = {}
    for clave, i in pairs(x.inscritos) do if FL.EnHermandad(clave) then l[#l + 1] = { clave = clave, estado = i.estado, t = i.t, nota = i.nota } end end
    table.sort(l, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.clave < b.clave end)
    x.si, x.reserva, x.no = {}, {}, {}
    for _, i in ipairs(l) do
      if i.estado == "si" and x.sitio and x.sitio[i.clave] then
        -- un oficial lo ha dejado en reserva para esta banda: no ocupa hueco, aunque su inscripción siga siendo «Voy»
        i.porOficial = true; x.inscritos[i.clave].porOficial = true; x.reserva[#x.reserva + 1] = i
      elseif i.estado == "si" then
        -- los que no caben pasan a reserva por orden de llegada
        if #x.si < x.plazas then x.si[#x.si + 1] = i else i.sinHueco = true; x.inscritos[i.clave].sinHueco = true; x.reserva[#x.reserva + 1] = i end
      elseif i.estado == "reserva" then x.reserva[#x.reserva + 1] = i
      elseif i.estado == "no" then x.no[#x.no + 1] = i end
    end
    x.huecos = math.max(0, x.plazas - #x.si)
  end
  table.sort(orden, function(a, b) return (a.cuando or 0) < (b.cuando or 0) end)
  -- (una firma que aún se está comprobando avisa con FL.Sucio al acabar, y se vuelve a mirar)
  eventos[cual] = { c = c, cambios = FL.cambios, prov = g and g.prov, orden = orden, ev = ev }
  return orden, ev
end

-- Próximas (no canceladas, desde hace 6 h). Con todas = true, también las pasadas de las últimas 4 semanas y las canceladas.
function FL.EventosProximos(todas, soloFirmes)
  local l = {}
  local ahora = time()
  for _, x in ipairs(FL.Eventos(soloFirmes)) do
    if todas then
      if (x.cuando or 0) > ahora - 28 * 86400 then l[#l + 1] = x end
    elseif not x.cancelado and (x.cuando or 0) > ahora - 6 * 3600 then
      l[#l + 1] = x
    end
  end
  return l
end

function FL.EventoPorId(id)
  local _, ev = FL.Eventos()
  return ev[id]
end

function FL.TextoEvento(x)
  return ("%s · %s %s · %s"):format(x.banda or "?", FL.DiaSemana(x.cuando or 0), FL.Fecha(x.cuando), (L["%d plazas"]):format(x.plazas or 0))
end

-- "27/12" + "21:00" -> hora local. El año es el que toca: si la fecha ya pasó hace más de un día, el siguiente.
function FL.LeerFechaHora(fecha, hora)
  local d, m, a = tostring(fecha or ""):match("^%s*(%d%d?)[/%-%.](%d%d?)[/%-%.]?(%d*)%s*$")
  local h, mi = tostring(hora or ""):match("^%s*(%d%d?)[:%.h](%d%d)%s*$")
  if not h then h, mi = tostring(hora or ""):match("^%s*(%d%d?)%s*$"), "00" end
  if not d or not h then return nil end
  d, m, h, mi = tonumber(d), tonumber(m), tonumber(h), tonumber(mi)
  if d < 1 or d > 31 or m < 1 or m > 12 or h > 23 or mi > 59 then return nil end
  local ahora = time()
  local anio = (a and a ~= "" and tonumber(a)) or tonumber(date("%Y", ahora))
  if anio and anio < 100 then anio = anio + 2000 end
  local t = time({ year = anio, month = m, day = d, hour = h, min = mi, sec = 0 })
  if not t then return nil end
  if (not a or a == "") and t < ahora - 86400 then t = time({ year = anio + 1, month = m, day = d, hour = h, min = mi, sec = 0 }) end
  return t
end

-- Oficiales: crear (idOriginal nil) o cambiar una banda del calendario.
-- Una banda cancelada o que empezó hace más de 6 horas ya no admite cambios ni inscripciones.
function FL.EventoCerrado(x)
  return x ~= nil and (x.cancelado == true or (x.cuando or 0) < time() - 6 * 3600)
end

-- Una inscripción que llega de su autor con una fecha de hace más de 15 minutos. Si otro miembro la vio a su hora
-- (aval, ver Sync.lua) vale tal cual: nadie depende de que haya un oficial conectado para apuntarse. Si no, el oficial
-- deja un sello y la inscripción cuenta desde la primera vez que alguien la vio (o desde ahora, si no la vio nadie
-- más). Así no se cuela nadie en la cola de plazas poniendo una fecha vieja. Antes de sellar espero a haber oído los
-- avales de los demás (pregunto y contestan en unos segundos).
local entre = GetTime()
local function HoraSellada(id)      -- la hora más temprana de los sellos en pie de esa inscripción
  local c, mejor = FL.Calcular(), nil
  for _, o in pairs(FL.G().libro) do
    if o.k == "sello" and o.x == id and not c.anuladas[o.id] then
      local t = (type(o.l) == "number" and o.l < o.t) and o.l or o.t
      if not mejor or t < mejor then mejor = t end
    end
  end
  return mejor
end
local function Sellar(id, intento)
  local g = FL.G()
  local e = g and g.libro[id]
  if not e or not FL.EsOficial() or FL.modoPrueba then return end
  if FL.Avalada and FL.Avalada(id) then return end
  if (GetTime() - entre < 330 or (FL.Sincronizando and FL.Sincronizando(true))) and intento < 6 then
    C_Timer.After(60, function() Sellar(id, intento + 1) end)
    return
  end
  local vista = FL.VistaDesde and FL.VistaDesde(id)
  if vista and vista <= e.t + 900 then return end      -- alguien la vio casi a su hora: vale
  local ya = HoraSellada(id)
  local t = vista or time()
  if ya and ya <= t + 60 then return end      -- ya está sellada igual o mejor
  FL.Apuntar({ k = "sello", x = id, l = vista })
end
function FL.SellarSiAtrasada(e)
  if not e or e.k ~= "inscr" or e.t >= time() - 900 or FL.modoPrueba or not FL.EsOficial() then return end
  local id = e.id
  if FL.PreguntarAvales then FL.PreguntarAvales(id) end      -- ¿alguien la vio a su hora?
  local espera = 20 + (#FL.Yo() * 7 + (FL.Rango(FL.Yo()) or 0) * 3) % 5 * 4
  C_Timer.After(espera, function() Sellar(id, 0) end)
end
-- Llega un aval de una inscripción ya sellada: si alguien la vio a su hora, el sello sobra (se anula); si alguien la
-- vio antes de lo que dice el sello, se añade otro con esa hora (vale la más temprana).
local revisando = {}
function FL.RevisarSello(id)
  local g = FL.G()
  if not g or not g.libro[id] or not FL.EsOficial() or FL.modoPrueba or revisando[id] then return end
  if not HoraSellada(id) then return end
  revisando[id] = true
  C_Timer.After(3 + (#FL.Yo() * 7) % 5 * 3, function()
    revisando[id] = nil
    local c = FL.Calcular()
    if FL.Avalada(id) then
      for _, o in pairs(g.libro) do
        if o.k == "sello" and o.x == id and not c.anuladas[o.id] then FL.Apuntar({ k = "anula", x = o.id, m = L["Otro miembro vio la inscripción a su hora"] }) end
      end
    else
      Sellar(id, 6)
    end
  end)
end

function FL.CrearEvento(banda, cuando, plazas, nota, idOriginal)
  if not FL.EsOficial() then return nil, L["El calendario lo llevan los oficiales."] end
  if not banda or banda == "" then return nil, L["Falta la banda."] end
  if type(cuando) ~= "number" then return nil, L["Fecha u hora mal escritas: día/mes y hora:minutos, por ejemplo 27/12 y 21:00."] end
  plazas = tonumber(plazas)
  if not plazas or plazas < 1 or plazas > 40 then return nil, L["Las plazas tienen que estar entre 1 y 40."] end
  if idOriginal then
    local x = FL.EventoPorId(idOriginal)
    if not x then return nil, L["Esa banda ya no está en el calendario."] end
    if FL.EventoCerrado(x) then return nil, L["Esa banda ya pasó o está cancelada: no se puede cambiar."] end
  end
  -- la misma banda, con la misma nota y a menos de media hora, es la misma raid creada dos veces (en Discord tampoco sale dos veces)
  local function Limpia(t) return (t or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower() end
  for _, e in ipairs(FL.Eventos()) do
    if e.id ~= idOriginal and not e.cancelado and e.banda == banda and math.abs((e.cuando or 0) - cuando) <= 1800 and Limpia(e.nota) == Limpia(nota) then
      return nil, L["Esa banda ya está en el calendario a esa hora. Si es otro grupo, escríbelo en la nota."]
    end
  end
  return FL.Apuntar({ k = "evento", b = banda, l = math.floor(cuando), v = math.floor(plazas), m = nota and nota:sub(1, 120) or nil, x = idOriginal })
end

function FL.CancelarEvento(id)
  local x = FL.EventoPorId(id)
  if not x then return nil, L["Esa banda ya no está en el calendario."] end
  if FL.EventoCerrado(x) then return nil, L["Esa banda ya pasó o está cancelada: no se puede cambiar."] end
  return FL.Apuntar({ k = "evento", b = x.banda, l = x.cuando, v = x.plazas, m = x.nota, x = id, z = "cancelado" })
end

-- Cualquiera: apuntarse (si | reserva | no) a una banda del calendario.
function FL.Inscribirse(id, estado, nota)
  local x = FL.EventoPorId(id)
  if not x or x.cancelado then return nil, L["Esa banda ya no está en el calendario."] end
  if not FL.ESTADOS_INSCR[estado or ""] then return nil, L["Apunte incompleto."] end
  if (x.cuando or 0) < time() - 6 * 3600 then return nil, L["Esa banda ya pasó."] end
  return FL.Apuntar({ k = "inscr", x = id, z = estado, n = nota and nota:sub(1, 60) or nil })
end

-- Oficiales: dejar en reserva para ESTA banda a alguien que puso «Voy» (reserva = true) o devolverle su sitio.
function FL.SitioEnRaid(id, clave, reserva)
  local x = FL.EventoPorId(id)
  if not x then return nil, L["Esa banda ya no está en el calendario."] end
  if FL.EventoCerrado(x) then return nil, L["Esa banda ya pasó o está cancelada: no se puede cambiar."] end
  local i = x.inscritos[clave]
  if not i or i.estado == "no" then return nil, L["No se ha apuntado a esta banda."] end
  if i.estado == "reserva" then return nil, L["Eligió «Reserva» por su cuenta: solo esa persona puede cambiarlo."] end
  local ya = x.sitio and x.sitio[clave] or false
  if ya == (reserva and true or false) then return true end
  return FL.Apuntar({ k = "sitio", x = id, p = { clave }, z = reserva and "reserva" or "libre" })
end

function FL.MiInscripcion(x) return x and x.inscritos[FL.Yo()] end
-- Dónde estoy de verdad en esa banda: quien puso «Voy» y no tiene hueco, o a quien un oficial dejó en reserva, está en reserva.
function FL.MiEstado(x)
  local mia = FL.MiInscripcion(x)
  if not mia then return nil end
  if mia.estado == "si" and (mia.porOficial or mia.sinHueco) then return "reserva" end
  return mia.estado
end

-- Siguiente banda del calendario (para el minimapa y Mi resumen).
function FL.ProximaBanda()
  local l = FL.EventosProximos()
  return l[1]
end
