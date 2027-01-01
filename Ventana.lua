-- Oathbound: ventana principal.
-- Una barra lateral fija con las secciones y, a la derecha, la vista con su título y sus pestañas. Secciones: Mi resumen · Botín · Clasificación · Historial ·
-- Calendario · Bandas · Reglas · Roster y Oficial (oficiales) · Administración (admins).

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L
local UI = FL.UI

local ANCHO, ALTO = 940, 600
local W = ANCHO - 40           -- ancho útil de las vistas
local F                         -- marco
local vistas, vistaActual, vistaPrevia = {}, nil, nil
-- Secciones en tres grupos, de lo más usado a lo menos (lo tuyo · la hermandad · gestión). Cada grupo es un botón de la barra lateral.
local PESTANAS = {
  { "botin", L["Botín de banda"], "miembro", con = L["Botín"] },
  { "inicio", L["Mi lista"], "miembro", con = L["Botín"] },
  { "clasif", L["Clasificación"], "miembro", con = L["Puntos"] },
  { "historial", L["Historial"], "miembro", con = L["Puntos"] },
  { "calendario", L["Calendario"], "miembro", con = L["Bandas"] },
  { "bandas", L["Progreso"], "miembro", con = L["Bandas"] },
  { "reglas", L["Reglas"], "miembro" },
  { "roster", L["Roster"], "oficial", con = L["Oficiales"] },
  { "oficial", L["Puntos a mano"], "oficial", con = L["Oficiales"] },
  { "admin", L["Administración"], "admin", con = L["Oficiales"] },
}
FL.SECCIONES = PESTANAS
-- Las secciones con el mismo «con» comparten un solo botón en la barra lateral y salen como pestañas en la cabecera.
-- Para deshacer una fusión basta quitar «con» de sus filas: vuelven a ser botones sueltos.
local ultimaDeCon = {}

local function Puede(nivel)
  if nivel == "miembro" then return true end
  if nivel == "oficial" then return FL.EsOficial() end
  return FL.EsAdmin()
end

-------------------------------------------------------------------------------
-- Lista desplazable con filas reutilizables
-------------------------------------------------------------------------------
-- Solo se crean y se pintan las filas que caben en pantalla (y un margen); el resto, según se desplaza. Con meses de
-- libro una lista tiene cientos de filas y pintarlas todas en cada clic era lo que más pesaba de la ventana.
local MARGEN = 120
local function Lista(padre, nombre, alto, crear, poner)
  local s = UI.Desplazable(padre, nombre)
  local lista = { s = s, filas = {}, alto = alto }
  local datos, tops, altos, total = {}, {}, {}, 0
  local pintada = {}   -- [i] = true si la fila i ya enseña el dato i
  local function Fila(i, ancho)
    local f = lista.filas[i]
    if not f then f = CreateFrame("Button", nil, s.contenido); crear(f); lista.filas[i] = f end
    if f._y ~= tops[i] then f._y = tops[i]; f:ClearAllPoints(); f:SetPoint("TOPLEFT", 0, -tops[i]) end
    if f._an ~= ancho or f._al ~= altos[i] then f._an, f._al = ancho, altos[i]; f:SetSize(ancho, altos[i]) end
    local ok, err = pcall(poner, f, datos[i], i)
    if not ok then FL.Diag("fila:" .. (nombre or "?"), tostring(err)) end
    f:Show()
    pintada[i] = true
  end
  local function Pintar(desde)
    local n = #datos
    if n == 0 then return end
    local ancho, ventana = s.contenido:GetWidth(), s:GetHeight() or 0
    if ventana < 40 then ventana = total end   -- aún sin medidas: se pinta entera
    desde = math.max(0, math.min(tonumber(desde) or s:GetVerticalScroll() or 0, total - ventana))
    local hasta = desde + ventana + MARGEN
    desde = desde - MARGEN
    -- primera fila que asoma (las posiciones van en orden)
    local a, b = 1, n
    while a < b do
      local m = math.floor((a + b) / 2)
      if tops[m] + altos[m] < desde then a = m + 1 else b = m end
    end
    for i = a, n do
      if tops[i] > hasta then break end
      if not pintada[i] then Fila(i, ancho) end
    end
  end
  function lista:Poner(nuevos)
    datos = nuevos
    local y = 0
    for i = 1, #datos do
      local h = (type(alto) == "function") and alto(datos[i]) or alto
      tops[i], altos[i] = y, h
      y = y + h + 2
    end
    total = y
    wipe(pintada)
    s.contenido:SetHeight(math.max(10, y))
    Pintar()
    for i, f in pairs(self.filas) do if not pintada[i] and f:IsShown() then f:Hide() end end
  end
  s.alMover = Pintar
  return lista
end

local function Ancla(s, x1, y1, x2, y2, ancho)
  s:SetPoint("TOPLEFT", x1, y1)
  s:SetPoint("BOTTOMRIGHT", x2, y2)
  s.contenido:SetWidth(ancho)
  s:BarraEn(ancho)
end

local function Resaltar(f)
  f.hi = UI.Resalte(f)
end

FL.vistas = vistas
FL.vistaAyuda = { Lista = Lista, Ancla = Ancla, Resaltar = Resaltar }   -- para RosterVista.lua

-- "1 noche" / "3 noches"
local function Pl(n, uno, varios) return n .. " " .. (n == 1 and uno or varios) end

-- Imagen de una banda: el retrato (del juego) de su último jefe. nil si no se conoce.
local function RetratoBanda(nombre)
  for _, b in ipairs(FL.BANDAS or {}) do
    if b.nombre == nombre then
      for i = #b.jefes, 1, -1 do if b.jefes[i].retrato then return b.jefes[i].retrato end end
    end
  end
end
FL.RetratoBanda = RetratoBanda

-- Nombre de pila, con el color de su clase
local function Pila(clave) return UI.Color(FL.ColorClase(FL.ClaseDe(clave)), FL.Corto(clave):match("^(%S+)") or clave) end
-- Tarjeta de una banda con su escena de fondo, para las listas de Calendario y Progreso: título, dos líneas y estado.
-- La elegida lleva marco de brasa.
local function TarjetaBanda(f, ancho, alto)
  local C = UI.C
  UI.Fondo(f, C.panel[1], C.panel[2], C.panel[3], 1)
  local AE = math.floor(ancho * 0.76)   -- la escena, a la derecha; el texto, sobre lo oscuro
  f.escena = UI.Escena(f, AE, alto - 4); f.escena:SetPoint("RIGHT", -2, 0); f.escena:SetVertexColor(0.86, 0.86, 0.86)
  f.velo = UI.Fundido(f, "derecha", C.panel[1], C.panel[2], C.panel[3], 1, "ARTWORK"); f.velo:SetPoint("TOPLEFT", f.escena, "TOPLEFT"); f.velo:SetPoint("BOTTOMLEFT", f.escena, "BOTTOMLEFT"); f.velo:SetWidth(AE * 0.95)
  -- segundo velo, más corto: bajo el título y la fecha queda oscuro aunque la escena tenga zonas claras
  f.velo2 = UI.Fundido(f, "derecha", C.panel[1], C.panel[2], C.panel[3], 1, "ARTWORK"); f.velo2:SetPoint("TOPLEFT", f.escena, "TOPLEFT"); f.velo2:SetPoint("BOTTOMLEFT", f.escena, "BOTTOMLEFT"); f.velo2:SetWidth(AE * 0.80)
  f.filete = UI.Borde(f, 0, 0, 0, 1, 2)
  f.t = UI.Texto(f, "GameFontNormalLarge", ancho - 24); f.t:SetPoint("TOPLEFT", 12, -10); f.t:SetWordWrap(false); UI.LetraTitulo(f.t, 17)
  f.l1 = UI.Texto(f, "GameFontNormal", ancho - 24); f.l1:SetPoint("TOPLEFT", 12, -33); f.l1:SetWordWrap(false)
  f.l2 = UI.Texto(f, "GameFontHighlightSmall", ancho - 24); f.l2:SetPoint("BOTTOMLEFT", 12, 10); f.l2:SetWordWrap(false)
  f.hi = UI.Resalte(f)
  function f:Tarjeta(banda, linea, abajo, elegida)
    self.escena:Banda(banda)
    self.t:SetText(banda or "?"); self.l1:SetText(linea or ""); self.l2:SetText(abajo or "")
    UI.PonerColorBorde(self.filete, elegida and "ffff7a2e" or "ff000000")
  end
end
local function PuestoTexto(n) return n and (n .. ".º") or "-" end
local nPlan = 0
local fichaSel                  -- de quién es la ficha abierta

-------------------------------------------------------------------------------
-- Menciones: lo mejor de cada combate y de cada noche (clic en un jefe caído de Progreso). Todos ven lo mismo y solo
-- lo bueno. Los datos salen de FL.MencionesDe(jefe, banda, t) y FL.MencionesNoche(banda, t) (Rendimiento.lua): lista de
-- { clave, titulo, icono, quien = { hasta 3 jugadores }, detalle }.
-------------------------------------------------------------------------------
local function Menciones(fn, ...)
  if not fn then return {} end
  local ok, l = pcall(fn, ...)
  if not ok then FL.Diag("menciones", tostring(l)) end
  return ok and type(l) == "table" and l or {}
end
-- Ficha de una mención: icono, título y de uno a tres nombres (el primero, el que más).
local function FichaMencion(padre, ancho)
  local f = CreateFrame("Frame", nil, padre); f:SetSize(ancho, 54)
  UI.Panel(f)
  f.icono = f:CreateTexture(nil, "ARTWORK"); f.icono:SetSize(34, 34); f.icono:SetPoint("LEFT", 10, 0); f.icono:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.t = UI.Texto(f, "GameFontDisableSmall", ancho - 62); f.t:SetPoint("TOPLEFT", 54, -10); f.t:SetWordWrap(false)
  f.quien = UI.Texto(f, "GameFontNormal", ancho - 62); f.quien:SetPoint("TOPLEFT", 54, -27); f.quien:SetWordWrap(false)
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(self)
    local m = self.mencion
    if not m then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(m.titulo or "", 1, 0.54, 0.24)
    for i, k in ipairs(m.quien or {}) do GameTooltip:AddLine(i .. ". " .. FL.Color(k)) end
    if m.detalle then GameTooltip:AddLine(m.detalle, 0.88, 0.90, 0.93, true) end
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  function f:Poner(m)
    self.mencion = m
    self:SetShown(m ~= nil)
    if not m then return end
    self.icono:SetTexture(m.icono or 134400)
    self.t:SetText((m.titulo or "") .. (m.detalle and UI.Color("ffa0aab6", "  ·  " .. m.detalle) or ""))
    local n = {}
    for i, k in ipairs(m.quien or {}) do
      if i > 3 then break end
      -- con varios, solo el nombre de pila para que quepan
      n[i] = #m.quien == 1 and FL.Color(k) or Pila(k)
    end
    self.quien:SetText(table.concat(n, UI.Color("ffa0aab6", ", ")))
  end
  return f
end

local vc
function FL.VerCombate(jefe, banda, t)
  if not vc then
    vc = UI.Dialogo("OathboundCombate", 620, 200, L["Lo mejor del combate"])
    vc:SetPoint("CENTER", 0, 60)
    tinsert(UISpecialFrames, "OathboundCombate")
    vc.retrato = UI.Retrato(vc, 52); vc.retrato:SetPoint("TOPLEFT", 16, -30)
    vc.jefeT = UI.Texto(vc, "GameFontNormalLarge", 520); vc.jefeT:SetPoint("TOPLEFT", 82, -34); vc.jefeT:SetWordWrap(false); UI.LetraTitulo(vc.jefeT, 20)
    vc.sub = UI.Texto(vc, "GameFontDisableSmall", 520); vc.sub:SetPoint("TOPLEFT", 82, -62); vc.sub:SetWordWrap(false)
    vc.vacio = UI.Texto(vc, "GameFontDisable", 580); vc.vacio:SetPoint("TOPLEFT", 18, -100)
    vc.vacio:SetText(L["Todavía no hay datos de este combate. Los manda el addon del oficial que lo mide al caer el jefe."])
    vc.fichas = {}
  end
  local jc = FL.JefeConocido(jefe)
  local r = jc and jc.jefe.retrato
  vc.retrato:SetShown(r ~= nil); if r then vc.retrato:Poner(r) end
  vc.jefeT:SetText(jefe or "?")
  vc.sub:SetText((banda or "") .. (t and ("  ·  " .. FL.DiaSemana(t) .. " " .. FL.Fecha(t)) or ""))
  local l = Menciones(FL.MencionesDe, jefe, banda, t)
  for i = 1, math.max(#l, #vc.fichas) do
    local f = vc.fichas[i]
    if not f then f = FichaMencion(vc, 290); f:SetPoint("TOPLEFT", 16 + ((i - 1) % 2) * 298, -96 - math.floor((i - 1) / 2) * 60); vc.fichas[i] = f end
    f:Poner(l[i])
  end
  vc.vacio:SetShown(#l == 0)
  vc:SetHeight(#l == 0 and 150 or 102 + math.ceil(#l / 2) * 60)
  vc:Show()
end

-------------------------------------------------------------------------------
-- Vista: Mi resumen
-------------------------------------------------------------------------------
vistas.inicio = { construir = function(v, c)
  -- últimos movimientos de puntos: retrato del jefe (o icono del objeto) y valor
  local m = CreateFrame("Frame", nil, c); m:SetPoint("TOPLEFT", 8, -8); m:SetPoint("BOTTOMLEFT", 8, 8); m:SetWidth(330)
  UI.Panel(m)
  local cabm = UI.Cabecera(m, L["Últimos movimientos"]); cabm:SetPoint("TOPLEFT", 4, -4); cabm:SetPoint("TOPRIGHT", -4, -4)
  v.panMovs = m
  v.movs = {}
  for i = 1, 18 do
    local f = CreateFrame("Button", nil, m); f:SetSize(306, 22); f:SetPoint("TOPLEFT", 12, -36 - (i - 1) * 22)
    Resaltar(f)
    f.retrato = UI.Retrato(f, 20); f.retrato:SetPoint("LEFT", 0, 0)
    f.icono = UI.IconoObjeto(f, 20); f.icono:SetPoint("LEFT", 0, 0)
    f.valor = UI.Texto(f, "GameFontHighlight", 64); f.valor:SetPoint("LEFT", 26, 0); f.valor:SetJustifyH("RIGHT")
    f.texto = UI.Texto(f, "GameFontHighlightSmall", 156); f.texto:SetPoint("LEFT", 96, 0); f.texto:SetWordWrap(false)
    f.fecha = UI.Texto(f, "GameFontDisableSmall", 56); f.fecha:SetPoint("RIGHT", -2, 0); f.fecha:SetJustifyH("RIGHT")
    f:SetScript("OnClick", function(self) if UI.ClicFila(self) then return end; if self.jefe and self.banda then FL.VerCombate(self.jefe, self.banda, self.t) end end)
    v.movs[i] = f
  end
  v.sinMovs = UI.Texto(m, "GameFontDisableSmall", 300); v.sinMovs:SetPoint("TOPLEFT", 12, -38)
  -- lista de deseos
  local d = CreateFrame("Frame", nil, c); d:SetPoint("TOPLEFT", 350, -8); d:SetPoint("BOTTOMRIGHT", -8, 8)
  UI.Panel(d)
  local cab = UI.Cabecera(d, L["Mi lista de deseos"]); cab:SetPoint("TOPLEFT", 4, -4); cab:SetPoint("TOPRIGHT", -4, -4)
  v.listaInfo = UI.Texto(d, "GameFontHighlightSmall", 560); v.listaInfo:SetPoint("TOPLEFT", 10, -32)
  v.ir = UI.Boton(d, L["Añadir objetos"], 110, 20, function() FL.Mostrar("botin") end, L["Abre la sección Botín para marcar lo que quieres."])
  v.ir:SetPoint("TOPRIGHT", -8, -6)
  v.deseos = Lista(d, "OathboundInicioDeseos", 36, function(f)
    Resaltar(f)
    f.n = UI.Texto(f, "GameFontNormal", 24); f.n:SetPoint("LEFT", 2, 0); f.n:SetJustifyH("RIGHT")
    f.icono = UI.IconoObjeto(f, 26); f.icono:SetPoint("LEFT", 30, 0)
    f:SetScript("OnClick", UI.ClicFila)
    f.nombre = UI.Texto(f, "GameFontHighlightSmall", 190); f.nombre:SetPoint("LEFT", 60, 8)
    f.sub = UI.Texto(f, "GameFontDisableSmall", 190); f.sub:SetPoint("LEFT", 60, -9)
    f.estado = UI.Texto(f, "GameFontHighlightSmall", 182); f.estado:SetPoint("LEFT", 255, 0)
    UI.Tip(f, L["Mi lista de deseos"], L["La prioridad y el puesto de cada fila son los que tendrías al llegar a ese objeto: después de recibir, y pagar en GP, todos los que llevas por encima. Los demás se cuentan con su prioridad de hoy."])
    f.sube = UI.BotonIcono(f, "subir", 22, function() FL.MoverDeseo(f.id, -1) end, L["Subir en tu lista"]); f.sube:SetPoint("RIGHT", -70, 0)
    f.baja = UI.BotonIcono(f, "bajar", 22, function() FL.MoverDeseo(f.id, 1) end, L["Bajar en tu lista"]); f.baja:SetPoint("RIGHT", -46, 0)
    f.quita = UI.BotonIcono(f, "quitar", 20, function() FL.PonerDeseo(f.id, nil) end, L["Quitar de tu lista"]); f.quita:SetPoint("RIGHT", -22, 0)
  end, function(f, x, i)
    f.id = x.id
    f.sube:SetEnabled(i > 1); f.baja:SetEnabled(i < nPlan)
    f.n:SetText(x.n .. ".")
    f.icono:Poner(x.id)
    f.nombre:SetText(UI.NombreObjeto(x.id))
    f.sub:SetText((x.r == "os" and L["2.ª espec."] or L["Principal"]) .. " · " .. (x.dados and L["a dados"] or (x.coste and (FL.Num(x.coste) .. " GP") or L["coste ?"])))
    -- prioridad y puesto que tendrías al llegar a este objeto, es decir, después de recibir (y pagar) todos los de arriba
    local l, mio = FL.QuienLoQuiere(x.id)
    local puesto = mio
    if mio and i > 1 then
      for k = mio + 1, #l do
        if l[k].resp == l[mio].resp and (FL.Jugador(l[k].clave).pr or 0) > (x.prAntes or 0) then puesto = puesto + 1 end
      end
    end
    -- una sola cosa: en qué puesto vas para ese objeto entre quienes lo quieren (contando lo que recibirías antes)
    if x.dados then
      f.estado:SetText(UI.Color("ffe0b483", L["Se tira a dados en la banda"]))
    elseif puesto and puesto == mio and select(2, FL.PuestosCandidatos(l))[mio] then
      -- empate: no hay puesto que dar, lo deciden los dados
      f.estado:SetText(UI.Color("ffffc44d", (L["Empate en el %s · a dados"]):format(PuestoTexto((FL.PuestosCandidatos(l))[mio]))))
    elseif puesto then
      f.estado:SetText(UI.Color(puesto == 1 and "ff66d19e" or "ffffc44d", (L["Vas %s de %d que lo quieren"]):format(PuestoTexto(puesto), #l))
        .. (i > 1 and ("\n" .. UI.Color("ffb4bdc9", L["contando lo que recibirías antes"])) or ""))
    else f.estado:SetText("") end
  end)
  Ancla(v.deseos.s, 8, -56, -30, 8, 534)
  v.deseos.s:SetParent(d)
end, actualizar = function(v)
  local c = FL.Calcular()
  local j = FL.Jugador(FL.Yo())
  -- últimos movimientos míos: EP ganados por jefe (con su cara) y GP gastados en objetos (con su icono)
  local movs = {}
  for i = #j.apuntes, 1, -1 do
    local e = j.apuntes[i]
    if not c.anuladas[e.id] then movs[#movs + 1] = e end
    if #movs >= #v.movs then break end
  end
  for i, fr in ipairs(v.movs) do
    local e = movs[i]
    if e then
      local v0 = tonumber(e.v) or 0
      local jc = e.j and FL.JefeConocido(e.j)
      local ob = e.i and FL.ObjetoBanda(e.i)
      if not jc and ob then jc = FL.JefeConocido(ob.jefe) end
      fr.jefe, fr.banda, fr.t = e.j or (ob and ob.jefe), e.b or (jc and jc.banda.nombre), e.t
      if e.k == "gp" and e.i then
        fr.icono:Poner(e.i); fr.icono:Show(); fr.retrato:Hide()
        fr.valor:SetText(UI.Color("ffff9933", (v0 >= 0 and "-" or "+") .. FL.Num(math.abs(v0)) .. " GP"))
        fr.texto:SetText(UI.NombreObjeto(e.i))
      else
        fr.icono:Hide()
        if jc and jc.jefe.retrato then fr.retrato:Poner(jc.jefe.retrato); fr.retrato:Show() else fr.retrato:Hide() end
        local col = e.k == "ep" and "ff66d19e" or "ffff9933"
        fr.valor:SetText(UI.Color(col, (v0 >= 0 and "+" or "-") .. FL.Num(math.abs(v0)) .. " " .. (e.k == "ep" and "EP" or "GP")))
        fr.texto:SetText(e.j or e.m or "")
      end
      fr.fecha:SetText(FL.Fecha(e.t, true))
      fr:Show()
    else
      fr:Hide()
    end
  end
  v.sinMovs:SetShown(#movs == 0)
  v.sinMovs:SetText(L["Aquí saldrán tus EP por jefe y lo que gastes en objetos."])
  -- lista
  local plan, corte = FL.PlanDeseos()
  local cupos = 0
  for _, x in ipairs(plan) do if x.alcanza then cupos = cupos + 1 end end
  -- lo primero que se reparte por puntos: en qué puesto vas y qué te separa (FL.TextoCercaDeseo no promete nada que dependa de otros)
  local cerca = #plan > 0 and FL.TextoCercaDeseo and FL.TextoCercaDeseo()
  v.listaInfo:SetText(cerca or #plan > 0 and (L["%d objetos, en el orden en que los quieres. Súbelos o bájalos con las flechas."]):format(#plan)
    or L["Marca en la sección Botín lo que quieres, de cualquier banda. Aquí sale en orden y en qué puesto vas para cada cosa."])
  nPlan = #plan
  v.deseos:Poner(plan)
end }

-------------------------------------------------------------------------------
-- Cabecera grande de Inicio y Botín: color de la banda, el jefe en grande a la derecha y una capa encima para los textos
-------------------------------------------------------------------------------
-- Con escena (Inicio), la ilustración de la banda en vez del jefe en 3D.
local TINTE = { { 0.07, 0.12, 0.22 }, { 0.24, 0.12, 0.05 }, { 0.22, 0.06, 0.04 } }   -- por banda: hielo, brasa, fuego
local function Cabezal(padre, alto, anchoModelo, conEscena)
  local h = CreateFrame("Frame", nil, padre); h:SetPoint("TOPLEFT", 0, 0); h:SetPoint("TOPRIGHT", 0, 0); h:SetHeight(alto)
  h.fondo = UI.Fondo(h, 0.1, 0.12, 0.15, 1)
  local F1 = UI.C.fondo
  if conEscena then
    h.escena = UI.Escena(h, anchoModelo, alto); h.escena:SetPoint("TOPRIGHT")
    h.junta = UI.Fundido(h, "derecha", F1[1], F1[2], F1[3], 1, "ARTWORK"); h.junta:SetPoint("TOPLEFT", h.escena, "TOPLEFT"); h.junta:SetPoint("BOTTOMLEFT", h.escena, "BOTTOMLEFT"); h.junta:SetWidth(anchoModelo * 0.62)
  else
    h.modelo = UI.Modelo(h, UI.HUECO_JEFE[1], UI.HUECO_JEFE[2], UI.HUECO_JEFE.caja); h.modelo:SetPoint("BOTTOMRIGHT", 0, 0)   -- a la derecha de «Trash», bajo los botones de cerrar y sobre los filtros
  end
  local c = CreateFrame("Frame", nil, h); c:SetAllPoints()
  c:SetFrameLevel((h:GetFrameLevel() or 1) + 8)   -- por encima del modelo
  h.capa = c
  if not conEscena then local izq = UI.Fundido(c, "derecha", F1[1], F1[2], F1[3], 1, "BACKGROUND"); izq:SetPoint("TOPLEFT"); izq:SetPoint("BOTTOMLEFT"); izq:SetWidth(640) end
  local ab = UI.Fundido(c, "arriba", F1[1], F1[2], F1[3], 1, "BACKGROUND"); ab:SetPoint("BOTTOMLEFT"); ab:SetPoint("BOTTOMRIGHT"); ab:SetHeight(conEscena and 64 or 46)
  function h:Banda(nombre, apariencia)
    local t = { 0.10, 0.12, 0.15 }
    for i, b in ipairs(FL.BANDAS or {}) do if b.nombre == nombre then t = TINTE[i] or t end end
    if conEscena then
      local hay = self.escena:Banda(nombre)
      self.junta:SetShown(hay)
      if hay then t = F1 end
    else self.modelo:Poner(apariencia); self.modelo:Fondo(t[1], t[2], t[3]) end
    self.fondo:SetVertexColor(t[1], t[2], t[3], 1)
  end
  return h
end

-------------------------------------------------------------------------------
-- Vista: Inicio (la próxima banda en grande con apuntarse ahí mismo, tus cifras y lo último que se ha repartido)
-------------------------------------------------------------------------------
local ESTADO_INSCR = {
  { "si", L["Voy"], L["Te apuntas a la banda."], 150 },
  { "reserva", L["Reserva"], L["Te apuntas como reserva: disponible por si falta alguien. Quien descansa entra el primero en la siguiente raid."], 110 },
  { "no", L["No puedo"], L["Avisas de que no vas."], 110 },
}
-- «2/2 tanques  3/4 sanadores  9/14 daño» según la plantilla de la hermandad; de 40, solo los apuntados.
local function PapelesDe(x)
  local tam = tostring(x.plazas or 0)
  local pl = FL.PLANTILLA and FL.PLANTILLA[tam]
  if not pl or not FL.PapelDe then return (L["Apuntados %d de %d"]):format(#x.si, x.plazas or 0) end
  local n = { tank = 0, heal = 0, dps = 0 }
  for _, i in ipairs(x.si) do local p = FL.PapelEnRaid(i.clave, x.plazas) or "dps"; n[p] = (n[p] or 0) + 1 end
  local t = {}
  for _, p in ipairs({ { "tank", L["tanques"] }, { "heal", L["sanadores"] }, { "dps", L["daño"] } }) do
    local quiere = FL.Plantilla(pl[p[1]])
    t[#t + 1] = UI.Color(n[p[1]] >= quiere and "ff66d19e" or "ffffffff", n[p[1]] .. "/" .. quiere) .. " " .. UI.Color("ffccd3db", p[2])
  end
  return table.concat(t, "      ")
end
local FILAS_INICIO = 6
vistas.menu = { entera = true, construir = function(v, c)
  local p = Cabezal(c, 206, 560, true)
  v.prox = p
  local q = p.capa
  p.rotulo = UI.Texto(q, "GameFontNormal", 560); p.rotulo:SetPoint("TOPLEFT", 18, -24); p.rotulo:SetWordWrap(false)
  p.titulo = UI.Texto(q, "GameFontNormalHuge", 580); p.titulo:SetPoint("TOPLEFT", 18, -42); p.titulo:SetWordWrap(false)
  UI.LetraTitulo(p.titulo, 30)
  p.papeles = UI.Texto(q, "GameFontNormal", 560); p.papeles:SetPoint("TOPLEFT", 18, -84); p.papeles:SetWordWrap(false)
  p.botones = {}
  local x = 18
  for _, e in ipairs(ESTADO_INSCR) do
    local b = UI.Boton(q, e[2], e[4], 32, function()
      if not p.evento then return end
      local ok, err = FL.Inscribirse(p.evento, e[1])
      if not ok then FL.Nota(err, true) else FL.Nota((L["Apuntado: %s"]):format(e[2])) end
      FL.Refrescar()
    end, e[3])
    b:SetPoint("TOPLEFT", x, -112); x = x + e[4] + 8
    p.botones[e[1]] = b
  end
  -- quién va: abre esa misma banda en el Calendario, con los apuntados por papel (lo ve cualquiera de la hermandad)
  p.ver = UI.Boton(q, L["Ver apuntados"], 138, 32, function() if p.evento then FL.VerEvento(p.evento) end end, L["Abre esta banda en el Calendario: quién va, quién está en reserva y qué papeles faltan."])
  p.ver:SetPoint("TOPLEFT", x, -112)
  p.programar = UI.Boton(q, L["Programar una banda"], 190, 32, function() FL.Mostrar("calendario") end, L["Abre el calendario para crear la próxima banda."])
  p.programar:SetPoint("TOPLEFT", 18, -112)
  p.linea = UI.Texto(q, "GameFontHighlightSmall", 560); p.linea:SetPoint("TOPLEFT", 18, -156); p.linea:SetWordWrap(false)
  -- cuatro cifras
  v.cifras = {}
  for i, k in ipairs({ { "ep", L["Esfuerzo (EP)"], "clasif" }, { "gp", L["Botín (GP)"], "clasif" }, { "asist", L["Asistencia"], "clasif" }, { "lista", L["Objetos en tu lista"], "inicio" } }) do
    local f = CreateFrame("Button", nil, c); f:SetSize(218, 62); f:SetPoint("TOPLEFT", 16 + (i - 1) * 227, -214)
    UI.PanelPulsable(f)
    f.n = UI.Texto(f, "GameFontNormalHuge", 170); f.n:SetPoint("TOPLEFT", 14, -9)
    f.t = UI.Texto(f, "GameFontHighlightSmall", 170); f.t:SetPoint("BOTTOMLEFT", 14, 9); f.t:SetText(k[2])
    f:SetScript("OnClick", function() FL.Mostrar(k[3]) end)
    v.cifras[k[1]] = f
  end
  -- lo último que se ha repartido
  local u = UI.Texto(c, "GameFontNormal", 400); u:SetPoint("TOPLEFT", 18, -298); u:SetText(L["Últimos repartos"])
  v.todo = UI.Chip(c, L["Ver todo"], function() FL.Mostrar("historial") end); v.todo:SetPoint("TOPRIGHT", -10, -292)
  v.ultimos = {}
  for i = 1, FILAS_INICIO do
    local f = CreateFrame("Button", nil, c); f:SetSize(900, 38); f:SetPoint("TOPLEFT", 16, -322 - (i - 1) * 41)
    UI.PanelPulsable(f)
    f.icono = UI.IconoObjeto(f, 28); f.icono:SetPoint("LEFT", 10, 0)
    f.nombre = UI.Texto(f, "GameFontNormal", 330); f.nombre:SetPoint("LEFT", 50, 0); f.nombre:SetWordWrap(false)
    f.quien = UI.Texto(f, "GameFontNormal", 220); f.quien:SetPoint("LEFT", 400, 0); f.quien:SetWordWrap(false)
    f.det = UI.Texto(f, "GameFontDisableSmall", 230); f.det:SetPoint("RIGHT", -30, 0); f.det:SetJustifyH("RIGHT"); f.det:SetWordWrap(false)
    f:SetScript("OnClick", function(self) if UI.ClicFila(self) then return end; if self.clave then FL.VerFicha(self.clave) end end)
    v.ultimos[i] = f
  end
  v.sinUltimos = UI.Texto(c, "GameFontDisable", 700); v.sinUltimos:SetPoint("TOPLEFT", 18, -330); v.sinUltimos:SetText(L["Todavía no se ha repartido nada."])
end, actualizar = function(v)
  local c = FL.Calcular()
  local j = FL.Jugador(FL.Yo())
  -- próxima banda
  local p = v.prox
  local prox = FL.ProximaBanda and FL.ProximaBanda()
  p.evento = prox and prox.id
  for _, b in pairs(p.botones) do b:SetShown(prox ~= nil) end
  p.ver:SetShown(prox ~= nil)
  p.programar:SetShown(prox == nil and FL.EsOficial())
  p.papeles:SetShown(prox ~= nil)
  p:Banda(prox and prox.banda, prox and RetratoBanda(prox.banda))
  if prox then
    p.rotulo:SetText(UI.Color("ffff8a3c", L["Próxima banda"] .. "  ·  " .. FL.DiaSemana(prox.cuando or 0) .. " " .. FL.Fecha(prox.cuando)))
    p.titulo:SetText(prox.banda or "?")
    p.papeles:SetText(PapelesDe(prox))
    local mia = FL.MiInscripcion(prox)
    local estado = mia and FL.MiEstado(prox)
    local tu = estado == "si" and UI.Color("ff66d19e", L["vas"]) or estado == "reserva" and UI.Color("ffffc44d", L["en reserva"])
      or estado == "no" and UI.Color("ffff7f50", L["no vas"]) or UI.Color("ffffc44d", L["aún no has contestado"])
    p.linea:SetText(L["Tú: "] .. tu .. UI.Color("ffc0c8d2", "   ·   " .. (L["Apuntados %d de %d"]):format(#prox.si, prox.plazas or 0) .. (#prox.reserva > 0 and (" · " .. (L["reserva %d"]):format(#prox.reserva)) or "")
      .. ((prox.nota and prox.nota ~= "") and ("   ·   " .. prox.nota) or "")))
    for clave, b in pairs(p.botones) do b:Destacar(clave == estado) end
  else
    p.rotulo:SetText(UI.Color("ffff8a3c", L["Próxima banda"]))
    p.titulo:SetText(L["Sin programar"])
    p.linea:SetText(UI.Color("ffc0c8d2", FL.EsOficial() and L["Cuando programes una, toda la hermandad podrá apuntarse desde aquí."] or L["Cuando un oficial programe una, podrás apuntarte desde aquí."]))
  end
  -- cifras
  v.cifras.ep.n:SetText(FL.Num(j.ep, 1)); v.cifras.gp.n:SetText(FL.Num(j.gpTotal, 1))
  v.cifras.asist.n:SetText(j.asist and (FL.Num(j.asist * 100) .. " %") or "-")
  local nLista = #(FL.PlanDeseos())
  v.cifras.lista.n:SetText(tostring(nLista))
  v.cifras.lista.t:SetText(nLista == 1 and L["Objeto en tu lista"] or L["Objetos en tu lista"])
  -- últimos repartos
  local l = {}
  for i = #c.lista, 1, -1 do
    local e = c.lista[i]
    -- lo repartido a dados (banda de 10) sale también, aunque no mueva puntos y aunque lo gane alguien de fuera
    if e.k == "gp" and e.i and not c.anuladas[e.id] and e.p and e.p[1] and (e.r == "dados" or not FL.EnHermandad or FL.EnHermandad(e.p[1])) then
      l[#l + 1] = e
      if #l >= FILAS_INICIO then break end
    end
  end
  for i, f in ipairs(v.ultimos) do
    local e = l[i]
    f:SetShown(e ~= nil)
    if e then
      f.clave = e.p[1]
      f.icono:Poner(e.i)
      f.nombre:SetText(UI.NombreObjeto(e.i))
      f.quien:SetText(FL.Color(e.p[1]))
      f.det:SetText(((e.r == "dados" and (e.v or 0) == 0) and L["a dados"] or (FL.Num(e.v or 0) .. " GP")) .. "  ·  " .. FL.Fecha(e.t, true))
    end
  end
  v.sinUltimos:SetShown(#l == 0); v.todo:SetShown(#l > 0)
end }

-------------------------------------------------------------------------------
-- Vista: Clasificación
-------------------------------------------------------------------------------
local soloBanda, buscarClasif = false, ""
local clasifSel
function FL.ClasifElegir(clave) clasifSel = clave; FL.Refrescar() end
vistas.clasif = { construir = function(v, c)
  FL.vistaClasif = v
  v.banda = UI.Casilla(c, L["Solo mi banda"], function(si) soloBanda = si; FL.Refrescar() end, L["Muestra solo a quien está ahora en tu banda o grupo."])
  v.banda:SetPoint("TOPLEFT", 8, -6)
  v.resumen = UI.Texto(c, "GameFontDisableSmall", 480); v.resumen:SetPoint("TOPLEFT", 150, -12); v.resumen:SetWordWrap(false)
  v.buscar = UI.Buscar(c, 170, L["Buscar por nombre"], function(t) buscarClasif = t; FL.Refrescar() end); v.buscar:SetPoint("TOPRIGHT", -12, -6)
  UI.Columnas(c, -36, { { "#", 12, 28, "CENTER" }, { L["Jugador"], 76, 150 }, { "EP", 268, 60, "CENTER" }, { "GP", 338, 60, "CENTER" },
    { L["Prioridad"], 418, 166, "CENTER" }, { L["Para subir"], 596, 76, "CENTER" }, { L["Asistencia"], 680, 64, "CENTER" }, { L["Objetos"], 750, 50, "CENTER" }, { L["Último objeto"], 800, 84, "CENTER" } }, 8, W - 30)
  v.lista = Lista(c, "OathboundClasif", 26, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.n = UI.Texto(f, "GameFontNormal", 28); f.n:SetPoint("LEFT", 4, 0); f.n:SetJustifyH("CENTER")
    f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(20, 20); f.clase:SetPoint("LEFT", 40, 0)
    f.nombre = UI.Texto(f, "GameFontHighlight", 150); f.nombre:SetPoint("LEFT", 68, 0); f.nombre:SetWordWrap(false)
    f.ins = UI.Insignia(f); f.ins:SetPoint("LEFT", 196, 0)
    f.ep = UI.Texto(f, "GameFontHighlight", 60); f.ep:SetPoint("LEFT", 260, 0); f.ep:SetJustifyH("CENTER")
    f.gp = UI.Texto(f, "GameFontHighlight", 60); f.gp:SetPoint("LEFT", 330, 0); f.gp:SetJustifyH("CENTER")
    f.barra = UI.Barra(f, 120, 8); f.barra:SetPoint("LEFT", 410, 0)
    f.pr = UI.Texto(f, "GameFontNormal", 50); f.pr:SetPoint("LEFT", 536, 0)
    f.sube = UI.Texto(f, "GameFontHighlightSmall", 76); f.sube:SetPoint("LEFT", 588, 0); f.sube:SetJustifyH("CENTER")
    f.asist = UI.Texto(f, "GameFontHighlightSmall", 64); f.asist:SetPoint("LEFT", 672, 0); f.asist:SetJustifyH("CENTER")
    f.obj = UI.Texto(f, "GameFontHighlightSmall", 50); f.obj:SetPoint("LEFT", 742, 0); f.obj:SetJustifyH("CENTER")
    f.ult = UI.IconoObjeto(f, 22); f.ult:SetPoint("LEFT", 823, 0)
    f.sinUlt = UI.Texto(f, "GameFontDisableSmall", 30); f.sinUlt:SetPoint("LEFT", 819, 0); f.sinUlt:SetJustifyH("CENTER"); f.sinUlt:SetText("-")
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", function(self, boton) if boton == "RightButton" then FL.VerFicha(self.clave) else FL.ClasifElegir(self.clave) end end)
  end, function(f, j, i)
    f.clave = j.clave
    f.n:SetText(j.puesto or i)
    UI.PonerIconoClase(f.clase, FL.ClaseDe(j.clave))
    f.nombre:SetText(FL.Color(j.clave) .. (j.clave == FL.Yo() and UI.Color("ffb4bdc9", L[" (tú)"]) or ""))
    local tq = FL.Tanque(j.clave)
    if tq then f.ins:Poner(tq == "mt" and L["Tanque 1"] or L["Tanque 2"], "ff6fa8ff")
    else f.ins:Hide() end
    f.ep:SetText(FL.Num(j.ep, 1)); f.gp:SetText(FL.Num(j.gpTotal, 1))
    f.barra:Poner(v.maxPR > 0 and j.pr / v.maxPR or 0)
    f.pr:SetText((j.prioridad and "|cff66d19e" or "|cffa0aab6") .. FL.Num(j.pr, 2) .. "|r")
    local falta = v.falta[j.clave]
    f.sube:SetText(falta == nil and UI.Color("ffa0aab6", "-") or (falta <= 0 and UI.Color("ffc0c8d2", L["empate"]) or ("+" .. FL.Num(falta, 1) .. " EP")))
    f.asist:SetText(j.asist and (FL.Num(j.asist * 100) .. " %") or "-")
    f.obj:SetText(#j.objetos)
    f.ult:SetShown(j.ultimo ~= nil); f.sinUlt:SetShown(j.ultimo == nil); if j.ultimo then f.ult:Poner(j.ultimo.i) end
    local sel = j.clave == v.sel
    UI.PintarFila(f.bg, sel, i % 2 == 0 and 0.05 or 0.02)
  end)
  Ancla(v.lista.s, 8, -58, -30, 164, W - 30)
  -- detalle del jugador elegido (al abrir, tú)
  local d = CreateFrame("Frame", nil, c); d:SetPoint("BOTTOMLEFT", 8, 8); d:SetPoint("BOTTOMRIGHT", -8, 8); d:SetHeight(148)
  UI.Panel(d)
  v.panDet = d
  v.dClase = d:CreateTexture(nil, "ARTWORK"); v.dClase:SetSize(36, 36); v.dClase:SetPoint("TOPLEFT", 10, -10)
  v.dNombre = UI.Texto(d, "GameFontNormalLarge", 250); v.dNombre:SetPoint("TOPLEFT", 54, -10); v.dNombre:SetWordWrap(false)
  v.dSub = UI.Texto(d, "GameFontHighlightSmall", 250); v.dSub:SetPoint("TOPLEFT", 54, -32); v.dSub:SetWordWrap(false)
  v.dDatos = UI.Texto(d, "GameFontHighlightSmall", 290); v.dDatos:SetPoint("TOPLEFT", 12, -56); v.dDatos:SetSpacing(4); v.dDatos:SetJustifyV("TOP")
  v.dFicha = UI.Boton(d, L["Ficha completa"], 120, 20, function() if v.sel then FL.VerFicha(v.sel) end end, L["Todos sus apuntes, uno a uno."])
  v.dFicha:SetPoint("BOTTOMLEFT", 12, 10)
  local function Tira(x, titulo, n)
    local t = UI.Texto(d, "GameFontNormalSmall", 270); t:SetPoint("TOPLEFT", x, -10); t:SetText(titulo)
    local l = {}
    for i = 1, n do l[i] = UI.IconoObjeto(d, 30); l[i]:SetPoint("TOPLEFT", x + (i - 1) * 34, -28) end
    l.vacio = UI.Texto(d, "GameFontDisableSmall", 270); l.vacio:SetPoint("TOPLEFT", x, -36)
    l.pie = UI.Texto(d, "GameFontHighlightSmall", 270); l.pie:SetPoint("TOPLEFT", x, -70); l.pie:SetSpacing(4); l.pie:SetJustifyV("TOP")
    return l
  end
  v.dObj = Tira(320, L["Últimos objetos recibidos"], 8)
  v.dLista = Tira(616, L["Su lista de deseos"], 8)
end, actualizar = function(v)
  local c = FL.Calcular()
  local banda
  if soloBanda then banda = {} for _, k in ipairs(FL.MiembrosBanda()) do banda[k] = true end end
  local l = {}
  v.maxPR = c.filas[1] and c.filas[1].pr or 1
  -- EP que le faltan a cada uno para alcanzar la prioridad del de arriba (con su GP de ahora)
  v.falta = {}
  for i, j in ipairs(c.filas) do
    local arriba = c.filas[i - 1]
    if arriba then v.falta[j.clave] = arriba.pr * j.gpTotal - j.ep end
    if (not banda or banda[j.clave]) and (buscarClasif == "" or FL.Corto(j.clave):lower():find(buscarClasif, 1, true)) then l[#l + 1] = j end
  end
  v.sel = clasifSel or FL.Yo()
  v.lista:Poner(l)
  v.resumen:SetText("")   -- la línea de resumen (jugadores, noches, GP base, decaimiento) sobraba: está en Reglas
  -- detalle
  local j = FL.Jugador(v.sel)
  UI.PonerIconoClase(v.dClase, FL.ClaseDe(v.sel))
  v.dNombre:SetText(FL.Color(v.sel))
  v.dSub:SetText(j.puesto and (L["Puesto %d de %d · prioridad %s"]):format(j.puesto, #c.filas, UI.Color("ff66d19e", FL.Num(j.pr, 2))) or L["Sin puntos aún"])
  local jefes, epJefes, epOtros = 0, 0, 0
  for _, e in ipairs(j.apuntes) do
    if e.k == "ep" and not c.anuladas[e.id] then
      local x = tonumber(e.v) or 0
      if e.j then jefes = jefes + 1; epJefes = epJefes + x else epOtros = epOtros + x end
    end
  end
  local falta = v.falta[v.sel]
  local arriba = j.puesto and c.filas[j.puesto - 1]
  v.dDatos:SetText(table.concat({
    (L["EP (esfuerzo): |cffffffff%s|r   ·   GP (botín): |cffffffff%s|r"]):format(FL.Num(j.ep, 1), FL.Num(j.gpTotal, 1)),
    (L["Asistencia: |cffffffff%s|r · %s"]):format(j.asist and (FL.Num(j.asist * 100) .. " % (" .. (j.nNoches or 0) .. "/" .. ((j.nNoches or 0) + (j.faltas or 0)) .. ")") or "-", Pl(jefes, L["jefe"], L["jefes"])),
    arriba and (falta <= 0 and (L["Empatado con %s"]):format(FL.Color(arriba.clave)) or (L["Le faltan |cffffffff%s EP|r para pasar a %s"]):format(FL.Num(falta, 1), FL.Color(arriba.clave)))
      or (j.puesto and UI.Color("ffff8a3c", L["Va primero en la hermandad"]) or ""),
  }, "\n"))
  local function Poner(tira, ids, vacio, pie)
    for i = 1, #tira do
      local id = ids[i]
      tira[i]:SetShown(id ~= nil); if id then tira[i]:Poner(id) end
    end
    tira.vacio:SetText(#ids == 0 and vacio or "")
    tira.pie:SetText(pie or "")
  end
  local ids = {}
  for i = #j.objetos, 1, -1 do ids[#ids + 1] = j.objetos[i].i end
  Poner(v.dObj, ids, L["Todavía no ha recibido nada."],
    (L["De jefes: |cffffffff+%s EP|r · de lo demás: |cffffffff%s EP|r"]):format(FL.Num(epJefes, 1), (epOtros >= 0 and "+" or "") .. FL.Num(epOtros, 1)))
  local plan = FL.PlanDeseos(v.sel)
  local idsL, cupos = {}, 0
  for _, x in ipairs(plan) do idsL[#idsL + 1] = x.id; if x.alcanza then cupos = cupos + 1 end end
  Poner(v.dLista, idsL, L["No ha marcado nada en Botín."], #plan > 0 and (L["%s en su lista"]):format(Pl(#plan, L["objeto"], L["objetos"])) or "")
end }

-------------------------------------------------------------------------------
-- Vista: Historial (por noches, con tarjetas)
-------------------------------------------------------------------------------
local filtroHist, buscarHist = "todo", ""
vistas.historial = { construir = function(v, c)
  -- filtros a la izquierda y el buscador a la derecha
  v.filtros, v.ordenFiltros = {}, {}
  for _, fl in ipairs({ { "todo", L["Todo"] }, { "obj", L["Objetos"] }, { "ep", L["Puntos"] } }) do
    local b = UI.Chip(c, fl[2], function() filtroHist = fl[1]; FL.limiteHist = 200; FL.Refrescar() end)
    v.filtros[fl[1]] = b; v.ordenFiltros[#v.ordenFiltros + 1] = b
  end
  v.buscar = UI.Buscar(c, 170, L["Buscar por jugador u objeto"], function(t) buscarHist = t; FL.limiteHist = 200; FL.Refrescar() end); v.buscar:SetPoint("TOPRIGHT", -12, -6)
  v.lista = Lista(c, "OathboundHistorial", function(d) return d.tipo == "obj" and 40 or (d.tipo == "noche" and 26 or 22) end, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.icono = UI.IconoObjeto(f, 32); f.icono:SetPoint("LEFT", 8, 0)
    f.titulo = UI.Texto(f, "GameFontHighlight", 340); f.titulo:SetPoint("TOPLEFT", 48, -5); f.titulo:SetWordWrap(false)
    f.sub = UI.Texto(f, "GameFontDisableSmall", 340); f.sub:SetPoint("TOPLEFT", 48, -22); f.sub:SetWordWrap(false)
    f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(20, 20); f.clase:SetPoint("LEFT", 400, 0)
    f.quien = UI.Texto(f, "GameFontHighlight", 150); f.quien:SetPoint("LEFT", 424, 0); f.quien:SetWordWrap(false)
    f.motivo = UI.Insignia(f); f.motivo:SetPoint("LEFT", 584, 0)
    f.gp = UI.Texto(f, "GameFontNormal", 70); f.gp:SetPoint("RIGHT", -10, 0); f.gp:SetJustifyH("RIGHT")
    f.linea = UI.Texto(f, "GameFontNormal", W - 60); f.linea:SetPoint("LEFT", 12, 0); f.linea:SetWordWrap(false)
    -- apuntes que no son objetos, en columnas: hora · qué · a quién · detalle · quién lo apuntó
    f.hora = UI.Texto(f, "GameFontDisableSmall", 38); f.hora:SetPoint("LEFT", 12, 0)
    f.etq = UI.Texto(f, "GameFontHighlightSmall", 104); f.etq:SetPoint("LEFT", 54, 0); f.etq:SetWordWrap(false)
    f.quienL = UI.Texto(f, "GameFontHighlightSmall", 160); f.quienL:SetPoint("LEFT", 164, 0); f.quienL:SetWordWrap(false)
    f.det = UI.Texto(f, "GameFontHighlightSmall", 420); f.det:SetPoint("LEFT", 330, 0); f.det:SetWordWrap(false)
    f.por = UI.Texto(f, "GameFontDisableSmall", 104); f.por:SetPoint("RIGHT", -10, 0); f.por:SetJustifyH("RIGHT"); f.por:SetWordWrap(false)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", function(self, boton)
      local e = self.e
      if self.mas then FL.limiteHist = (FL.limiteHist or 200) + 200; FL.Refrescar() return end
      if not e then return end
      if boton ~= "RightButton" and UI.ClicFila(self) then return end
      if boton == "RightButton" then
        if e.p and #e.p >= 1 then FL.VerFicha(e.p[1]) end
        return
      end
      if FL.EsOficial() and e.k ~= "anula" and not FL.Calcular().anuladas[e.id] then
        FL.seleccion = (FL.seleccion and FL.seleccion.id == e.id) and nil or e
        FL.Refrescar()
      elseif e.p and #e.p == 1 then FL.VerFicha(e.p[1]) end
    end)
    f:SetScript("OnEnter", function(self)
      local e = self.e
      if not e then return end
      local c = FL.Calcular()
      GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
      if e.i then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. e.i); GameTooltip:AddLine(" ") end
      GameTooltip:AddLine(FL.DiaSemana(e.t) .. " " .. FL.Fecha(e.t) .. L[" · apuntado por "] .. FL.Color(e.a), 1, 1, 1)
      if e.m then GameTooltip:AddLine(L["Motivo: "] .. e.m, 1, 1, 1, true) end
      if e.b then GameTooltip:AddLine(e.b .. (e.j and (" · " .. e.j) or ""), 0.8, 0.8, 0.8) end
      if e.p and #e.p > 1 then
        local n = {}
        for _, p in ipairs(e.p) do n[#n + 1] = FL.Color(p) end
        GameTooltip:AddLine(table.concat(n, ", "), 1, 1, 1, true)
      end
      local anu = c.anuladas[e.id]
      if anu then GameTooltip:AddLine((L["ANULADO por %s el %s: %s"]):format(FL.Corto(anu.a), FL.Fecha(anu.t), anu.m or ""), 1, 0.3, 0.3, true) end
      if FL.EsOficial() and e.k ~= "anula" and not anu then GameTooltip:AddLine(L["Clic: elegir para anular (abajo)"], 0.6, 0.6, 0.6) end
      if e.p and #e.p >= 1 then GameTooltip:AddLine(L["Clic derecho: ficha de "] .. FL.Corto(e.p[1]), 0.6, 0.6, 0.6) end
      GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(f, d)
    f.e = d.e
    f.mas = d.mas
    local partesObj = { f.icono, f.titulo, f.sub, f.clase, f.quien, f.motivo, f.gp }
    local partesLinea = { f.hora, f.etq, f.quienL, f.det, f.por }
    for _, p in ipairs(partesObj) do p:Hide() end
    for _, p in ipairs(partesLinea) do p:Hide() end
    f.linea:Hide()
    f:SetAlpha(d.anulado and 0.45 or 1)
    UI.FilaTitulo(f, d.tipo == "noche")
    if d.tipo == "noche" then
      f.linea:Show(); f.linea:SetText(d.texto)
      return
    end
    local e = d.e
    local sel = FL.seleccion and FL.seleccion.id == e.id
    UI.PintarFila(f.bg, sel, 0.03)
    if d.tipo == "obj" then
      for _, p in ipairs(partesObj) do p:Show() end
      f.icono:Poner(e.i)
      f.titulo:SetText(UI.NombreObjeto(e.i) .. (d.anulado and UI.Color("ffff5555", L["  (anulado)"]) or ""))
      -- el motivo puede traer el caso concreto detrás: en la fila va lo principal y el resto al pasar el ratón
      local motivo = e.m
      if motivo and e.k == "gp" then local corto = motivo:match("^(.-) · "); if corto then motivo = corto .. " …" end end
      f.sub:SetText(date("%H:%M", e.t) .. (e.j and (" · " .. e.j) or "") .. L[" · por "] .. FL.Corto(e.a) .. (motivo and (" · " .. motivo) or ""))
      UI.PonerIconoClase(f.clase, FL.ClaseDe(e.p[1]))
      f.quien:SetText(FL.Color(e.p[1]))
      local m = FL.MOTIVO[e.r or ""] or (e.o == "os" and FL.MOTIVO.segunda) or FL.MOTIVO.puntos
      f.motivo:Poner(m.nombre, m.color)
      f.gp:SetText((e.r == "dados" and (e.v or 0) == 0) and L["a dados"] or (FL.Num(e.v) .. " GP"))   -- lo de la banda de 10 no mueve puntos
    else
      for _, p in ipairs(partesLinea) do p:Show() end
      local p = e.p or {}
      local quien = #p == 1 and FL.Color(p[1]) or (#p > 1 and (#p .. L[" jugadores"]) or "")
      local etq, det = "", e.m or ""
      if e.k == "ep" or e.k == "gp" then
        local valor = tonumber(e.v) or 0
        if e.j and not det:find(e.j, 1, true) then det = det .. (det ~= "" and " · " or "") .. UI.Color("ffdfe4ea", e.j) end
        if e.b and not det:find(e.b, 1, true) then det = det .. (det ~= "" and " · " or "") .. UI.Color("ffc0c8d2", e.b) end
        etq = UI.Color(e.k == "ep" and "ff66d19e" or "ffff9933", (valor >= 0 and "+" or "") .. FL.Num(valor, 1) .. (e.k == "ep" and " EP" or " GP"))
      elseif e.k == "anula" then
        etq = UI.Color("ffff5555", L["Anulación"])
      elseif e.k == "reglas" then
        local l = {}
        for _, k in ipairs(FL.REGLAS_ORDEN) do if e.c[k] then l[#l + 1] = FL.REGLAS_NOMBRE[k] .. ": " .. FL.Num(e.c[k]) end end
        for _, k in ipairs(FL.PLANTILLA_ORDEN) do if e.c[k] then l[#l + 1] = FL.PLANTILLA_NOMBRE[k] .. ": " .. FL.Num(e.c[k]) end end
        etq, quien, det = UI.Color("ff66bbff", L["Reglas"]), "", (e.z ~= "cero" and #l > 0) and table.concat(l, ", ") or (e.m or "")
      elseif e.k == "inicio" then
        etq, quien, det = UI.Color("ffff8a3c", L["Registro"]), "", (L["Hermandad registrada: %s"]):format(e.m or "?")
      elseif e.k == "enlace" then
        etq, quien, det = UI.Color("ffa0aab6", L["Enlace"]), "", UI.Color("ffa0aab6", (L["Enlace antiguo (ya no se usa) de %s"]):format(e.b or "?"))
      elseif e.k == "evento" then
        etq = e.z == "cancelado" and UI.Color("ffff5555", L["Banda cancelada"]) or UI.Color("ffff8a3c", e.x and L["Banda cambiada"] or L["Banda nueva"])
        quien, det = "", FL.TextoEvento({ banda = e.b, cuando = e.l, plazas = e.v }) .. ((e.m and e.z ~= "cancelado") and UI.Color("ffc0c8d2", " · " .. e.m) or "")
      elseif e.k == "inscr" then
        local ev = FL.EventoPorId(e.x)
        local est = { si = L["va"], reserva = L["en reserva"], no = L["no va"] }
        etq = UI.Color(e.z == "si" and "ff66d19e" or (e.z == "no" and "ffff7f50" or "ffffc44d"), (est[e.z] or e.z):gsub("^%l", string.upper))
        quien, det = FL.Color(e.a), (ev and FL.TextoEvento(ev) or "?") .. (e.n and UI.Color("ffc0c8d2", " · " .. e.n) or "")
      elseif e.k == "plaza" then
        local pd = {}
        if e.z then pd[#pd + 1] = FL.PLAZA_NOMBRE[e.z] end
        if e.r then pd[#pd + 1] = FL.NOMBRE_PAPEL[e.r] end
        if e.s then pd[#pd + 1] = L["también "] .. (FL.NOMBRE_PAPEL[e.s] or "") end
        if e.o then pd[#pd + 1] = L["grupo "] .. e.o:sub(1, 1) end
        etq, det = UI.Color("ffd08cff", L["Roster"]), #pd > 0 and table.concat(pd, ", ") or L["sin decidir"]
      elseif e.k == "rol" then
        local nombres = { admin = L["administrador"], oficial = L["oficial"], miembro = L["miembro"], mt = L["tanque principal"], ot = L["tanque secundario"], notanque = L["sin tanque"] }
        etq, det = UI.Color("ffd08cff", L["Rol"]), (L["pasa a %s"]):format(nombres[e.z] or e.z or "?")
      end
      f.hora:SetText(date("%H:%M", e.t))
      f.etq:SetText(etq)
      f.quienL:SetText(quien)
      f.det:SetText(det .. (d.anulado and UI.Color("ffff5555", L["  (anulado)"]) or ""))
      -- quién lo apuntó, salvo cuando es el propio jugador (inscripciones)
      f.por:SetText((e.k ~= "inscr" and not (#p == 1 and p[1] == e.a)) and FL.Corto(e.a) or "")
    end
  end)
  Ancla(v.lista.s, 8, -34, -30, 8, W - 30)
  -- barra de anular (oficiales): solo aparece con un apunte elegido
  v.anular = CreateFrame("Frame", nil, c); v.anular:SetPoint("BOTTOMLEFT", 8, 6); v.anular:SetPoint("BOTTOMRIGHT", -8, 6); v.anular:SetHeight(28)
  v.selTxt = UI.Texto(v.anular, "GameFontHighlightSmall", 330); v.selTxt:SetPoint("LEFT", 4, 0); v.selTxt:SetWordWrap(false)
  v.motivoT = UI.Texto(v.anular, "GameFontDisableSmall", 60); v.motivoT:SetPoint("LEFT", 340, 0); v.motivoT:SetJustifyH("RIGHT"); v.motivoT:SetText(L["Motivo"])
  v.motivoAnular = UI.Caja(v.anular, 300, L["Por qué se anula (queda a la vista de todos)"]); v.motivoAnular:SetPoint("LEFT", 410, 0)
  v.btnAnular = UI.Boton(v.anular, L["Anular"], 100, 22, function()
    local s = FL.seleccion
    if not s then return end
    local e, err = FL.Apuntar({ k = "anula", x = s.id, m = v.motivoAnular:GetText(), p = s.p })
    if not e then FL.Msg(err) return end
    FL.seleccion = nil; v.motivoAnular:SetText("")
    FL.Nota(L["Anulado. Sigue en el historial, en gris, con tu motivo."])
  end, L["Anula el apunte elegido. No se borra: queda en gris con tu motivo."])
  v.btnAnular:SetPoint("LEFT", v.motivoAnular, "RIGHT", 8, 0)
end, actualizar = function(v)
  local c = FL.Calcular()
  for k, b in pairs(v.filtros) do b:Activar(k == filtroHist) end
  UI.FilaChips(v.ordenFiltros, 8, -6)
  local datos, nocheActual = {}, nil
  local resumenNoche
  -- Con meses de libro no se pinta todo de golpe (una fila por apunte haría esperar al abrir y a cada cambio):
  -- salen los 200 más recientes y, al final, una fila para ver otros 200.
  local limite, quedan = FL.limiteHist or 200, false
  local dePuntos = {}
  for _, e in ipairs(c.lista) do if e.k == "ep" or e.k == "gp" then dePuntos[e.id] = true end end
  for i = #c.lista, 1, -1 do
    local e = c.lista[i]
    if #datos >= limite then quedan = true break end
    -- Solo sale lo que mueve puntos y botín : ni calendario, ni roster, ni reglas, ni roles.
    -- Una anulación sale si lo anulado eran puntos: sin ella las cuentas no cuadrarían a la vista.
    local puntos = e.k == "ep" or e.k == "gp" or (e.k == "anula" and dePuntos[e.x] == true)
    local pasa = puntos and (filtroHist == "todo" or (filtroHist == "obj" and e.k == "gp" and e.i) or (filtroHist == "ep" and not (e.k == "gp" and e.i)))
    if pasa and buscarHist ~= "" then
      local txt = (e.m or "") .. " " .. table.concat(e.p or {}, " ") .. " " .. ((e.i and (FL.InfoObjeto(e.i) or {}).nombre) or "")
      pasa = txt:lower():find(buscarHist, 1, true) ~= nil
    end
    if pasa then
      local noche = FL.Noche(e.t, nil)
      if noche ~= nocheActual then
        nocheActual = noche
        resumenNoche = { tipo = "noche", obj = 0, ep = 0, bandas = {} }
        datos[#datos + 1] = resumenNoche
        resumenNoche.t = e.t
      end
      if e.b then resumenNoche.bandas[e.b] = true end
      if e.k == "gp" and e.i then resumenNoche.obj = resumenNoche.obj + 1 end
      if e.k == "ep" then resumenNoche.ep = resumenNoche.ep + 1 end
      datos[#datos + 1] = { tipo = (e.k == "gp" and e.i) and "obj" or "linea", e = e, anulado = c.anuladas[e.id] ~= nil }
    end
  end
  for _, d in ipairs(datos) do
    if d.tipo == "noche" then
      local b = {}
      for k in pairs(d.bandas) do b[#b + 1] = k end
      local dia = FL.DiaSemana(d.t):gsub("^%l", string.upper)
      d.texto = dia .. " " .. date("%d/%m/%Y", d.t) .. (#b > 0 and ("  ·  " .. table.concat(b, ", ")) or "")
        .. UI.Color("ffccd3db", (d.obj > 0 and ("  ·  " .. Pl(d.obj, L["objeto"], L["objetos"])) or "") .. (d.ep > 0 and ("  ·  " .. Pl(d.ep, L["apunte de EP"], L["apuntes de EP"])) or ""))
    end
  end
  if #datos == 0 then datos[1] = { tipo = "noche", texto = L["Nada que mostrar con este filtro."] } end
  if quedan then datos[#datos + 1] = { tipo = "noche", mas = true, texto = UI.Color("ff66d19e", L["Ver apuntes más antiguos (pulsa aquí)"]) } end
  v.lista:Poner(datos)
  local oficial = FL.EsOficial()
  local s = oficial and FL.seleccion or nil
  v.anular:SetShown(s ~= nil)
  v.lista.s:SetPoint("BOTTOMRIGHT", -30, s and 40 or 8)
  if s then
    v.selTxt:SetText(L["Elegido: "] .. FL.Fecha(s.t) .. " · " .. (s.k == "gp" and s.i and UI.NombreObjeto(s.i) or (s.k .. " " .. FL.Num(s.v or 0, 1))))
  end
end }

-------------------------------------------------------------------------------
-- Vista: Botín (bandas, jefes y objetos; aquí se marca la lista de deseos)
-------------------------------------------------------------------------------
local bandaSel, jefeSel = 1, 1   -- jefeSel -1 = toda la banda, 0 = trash
local filtroTipos, filtroTexto = {}, ""
local function HayFiltroTipo() return next(filtroTipos) ~= nil end
local filtroMios = false
local filtroCat                  -- nil = todo; "armadura" | "armas" | "accesorios" | "otros"
-- Media parte del selector Principal | Segunda. Sin marcar, un botón más; marcada, en su color (brasa o azul) con el
-- puesto en tu lista.
local function Mitad(padre, texto, ancho, color, fn, tip)
  local b = CreateFrame("Button", nil, padre)
  b:SetSize(ancho, 26)
  local C = UI.C.boton
  UI.Redondo(b, C[1], C[2], C[3], 1, 4)
  b.hi = UI.ResalteDentro(b, 0.08)
  b.t = UI.Texto(b, "GameFontHighlightSmall", ancho - 8); b.t:SetPoint("CENTER", 0, 0); b.t:SetJustifyH("CENTER"); b.t:SetWordWrap(false)
  b.texto = texto
  b:SetScript("OnClick", function(self) pcall(fn, not self.marcado) end)
  function b:Poner(marcado, extra)
    self.marcado = marcado
    UI.Encender(self.t, marcado)
    self.t:SetText(marcado and UI.Color(UI.SOBRE, self.texto .. (extra and (" " .. extra) or "")) or UI.Color("ffffffff", self.texto))
    local c = marcado and color or C
    self:Colores(c[1], c[2], c[3], 1)
  end
  -- el texto de ayuda puede cambiar según el objeto (b.tip): lo de la banda de 10 va a dados y no cuesta puntos
  b.tip = tip
  b:HookScript("OnEnter", function(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(texto, 1, 1, 1)
    GameTooltip:AddLine(self.tip, 0.88, 0.90, 0.93, true)
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

-- Los 21 tipos de objeto se agrupan en cuatro familias: así los filtros caben en una fila y los tipos
-- concretos solo salen al elegir la familia.
local FAMILIAS = { { "armadura", L["Armadura"], L["Todas"] }, { "armas", L["Armas"], L["Todas"] }, { "accesorios", L["Accesorios"], L["Todos"] }, { "otros", L["Otros"], L["Todos"] } }
local FAMILIA_DE = {
  set = "armadura", tela = "armadura", cuero = "armadura", malla = "armadura", placas = "armadura",
  espadas = "armas", hachas = "armas", mazas = "armas", dagas = "armas", punos = "armas", armasAsta = "armas",
  bastones = "armas", distancia = "armas", arrojadizas = "armas", varitas = "armas",
  escudos = "accesorios", sostenidos = "accesorios", reliquias = "accesorios", joyas = "accesorios", capas = "accesorios",
}
local function Familia(g) return FAMILIA_DE[g] or "otros" end

local Y_FILTROS = 186   -- los filtros van en su propia franja, bajo la cabecera del jefe
vistas.botin = { entera = true, construir = function(v, c)
  FL.vistaBotin = v
  -- arriba, a todo el ancho: la banda, el jefe elegido en grande y los retratos para pasar de uno a otro
  local h = Cabezal(c, 176)
  v.cabezal = h
  local q = h.capa
  v.bandas = {}
  v.titulo = UI.Texto(q, "GameFontNormalHuge"); v.titulo:SetPoint("TOPLEFT", 18, -87); v.titulo:SetWordWrap(false)
  UI.LetraTitulo(v.titulo, 24)
  v.sub = UI.Texto(q, "GameFontHighlightSmall", 200); v.sub:SetPoint("BOTTOMLEFT", v.titulo, "BOTTOMRIGHT", 12, 4); v.sub:SetWordWrap(false)
  v.retratos = {}
  -- filtros (todo, mi lista y las familias; debajo, los tipos de la familia elegida) y buscador
  v.filtros = CreateFrame("Frame", nil, c); v.filtros:SetPoint("TOPLEFT", 10, -Y_FILTROS); v.filtros:SetSize(W - 236, 24)
  v.franja = UI.Fondo(c, UI.C.panel[1], UI.C.panel[2], UI.C.panel[3], 1); v.franja:ClearAllPoints()
  v.franja:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -176); v.franja:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, -176); v.franja:SetHeight(44)
  v.chips, v.subchips = {}, {}
  -- «Solo mi lista» se suma a lo demás: va con casilla, aparte de las familias
  v.mios = UI.ChipMarca(v.filtros, L["Solo mi lista"], function() filtroMios = not filtroMios; FL.Refrescar() end, L["Enseña solo lo que has marcado. Se suma a los demás filtros."])
  -- los tipos de la familia elegida van en su propio recuadro, debajo
  v.tipos = CreateFrame("Frame", nil, v.filtros); v.tipos:SetSize(W - 12, 34)
  UI.Redondo(v.tipos, UI.C.fondo[1], UI.C.fondo[2], UI.C.fondo[3], 1, 5)
  v.tiposT = UI.Texto(v.tipos, "GameFontHighlightSmall"); v.tiposT:SetPoint("TOPLEFT", 10, -10); v.tiposT:SetText(UI.Color("ffc0c8d2", L["Marca uno o varios:"]))
  v.todos = UI.Chip(v.tipos, "", function() wipe(filtroTipos); FL.Refrescar() end); v.todos:SetHeight(22)
  v.buscar = UI.Caja(c, 190, L["Escribe parte del nombre del objeto o del jefe."]); v.buscar:SetPoint("TOPRIGHT", -40, -Y_FILTROS)
  v.buscar:Pista(L["Buscar"])
  v.limpiar = UI.BotonIcono(c, "quitar", 18, function()
    v.buscar:SetText(""); v.buscar:ClearFocus(); filtroTexto = ""; wipe(filtroTipos); filtroMios = false; filtroCat = nil; FL.Refrescar()
  end, L["Quitar la búsqueda y los filtros"])
  v.limpiar:SetPoint("LEFT", v.buscar, "RIGHT", 4, 0)
  v.buscar:SetScript("OnTextChanged", function(self, porUsuario)
    local t = (self:GetText() or ""):lower()
    if t ~= filtroTexto then filtroTexto = t; if porUsuario ~= false then FL.Refrescar() end end
  end)
  -- lista de objetos, a lo ancho
  v.colCab = CreateFrame("Frame", nil, c); v.colCab:SetHeight(21); UI.Franja(v.colCab)
  for _, x in ipairs({ { L["Objeto"], 54, 200 }, { L["Ranura y coste"], 372, 168 }, { L["Quién lo pide"], 548, 114 } }) do
    local t = UI.TextoColumna(v.colCab, x[3]); t:SetPoint("LEFT", x[2], 0); t:SetText(x[1]); if x[2] > 54 then t:SetJustifyH("CENTER") end
  end
  v.colTu = UI.TextoColumna(v.colCab, 206); v.colTu:SetPoint("RIGHT", -8, 0); v.colTu:SetJustifyH("CENTER"); v.colTu:SetText(L["Tu lista"])
  v.objetos = Lista(c, "OathboundBotinObjetos", function(d) return d.cabecera and 26 or 40 end, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, UI.C.panel[1], UI.C.panel[2], UI.C.panel[3], 1)
    f.filete = UI.Borde(f, 0, 0, 0, 1, 1.5)
    f.grupo = UI.Texto(f, "GameFontNormal", 400); f.grupo:SetPoint("BOTTOMLEFT", 10, 5)
    f.marca = f:CreateTexture(nil, "ARTWORK"); f.marca:SetTexture("Interface\\Buttons\\WHITE8X8"); f.marca:SetVertexColor(1, 0.86, 0.62, 1); f.marca:SetSize(3, 15); f.marca:SetPoint("BOTTOMLEFT", 0, 5)   -- título de grupo: no se pulsa
    f.icono = UI.IconoObjeto(f, 32); f.icono:SetPoint("LEFT", 8, 0)
    f:SetScript("OnClick", UI.ClicFila)
    f.nombre = UI.Texto(f, "GameFontNormal", 306); f.nombre:SetPoint("LEFT", 54, 0); f.nombre:SetWordWrap(false)
    f.ranura = UI.Texto(f, "GameFontDisableSmall", 168); f.ranura:SetJustifyH("CENTER"); f.ranura:SetPoint("LEFT", 372, 0); f.ranura:SetWordWrap(false)
    f.jefeT = UI.Texto(f, "GameFontDisableSmall", 306); f.jefeT:SetPoint("LEFT", 54, -9); f.jefeT:SetWordWrap(false)
    f.quieren = UI.Texto(f, "GameFontHighlightSmall", 114); f.quieren:SetJustifyH("CENTER"); f.quieren:SetPoint("LEFT", 548, 0); f.quieren:SetWordWrap(false)
    -- al pasar el ratón por los nombres sale la lista entera de quién lo quiere (aquí solo caben dos y «+N»)
    f.quierenZona = CreateFrame("Button", nil, f); f.quierenZona:SetSize(114, 34); f.quierenZona:SetPoint("LEFT", 548, 0)
    f.quierenZona._sinAuditar = true   -- zona invisible sobre los nombres: no tapa nada
    f.quierenZona:SetScript("OnEnter", function() if f.id then FL.TipQuienLoQuiere(f.quierenZona, f.id) end end)
    f.quierenZona:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.quierenZona:SetScript("OnClick", function() local fn = f:GetScript("OnClick"); if fn then fn(f) end end)
    f.entregado = UI.Texto(f, "GameFontDisableSmall", 114); f.entregado:SetJustifyH("CENTER"); f.entregado:SetPoint("LEFT", 548, -9); f.entregado:SetWordWrap(false)
    -- Principal | Segunda. Marcar uno quita el otro; volver a pulsarlo lo saca de la lista.
    f.ms = Mitad(f, L["Principal"], 104, UI.C.brasa, function(si)
      local ok, err = FL.PonerDeseo(f.id, si and "ms" or nil)
      if ok == false then FL.Msg(err) end
    end, L["Lo quieres para tu especialización principal: coste completo y prioridad normal. Vuelve a pulsar para quitarlo."])
    f.ms:SetPoint("RIGHT", -110, 0)
    f.os = Mitad(f, L["Segunda"], 96, UI.C.azul, function(si)
      local ok, err = FL.PonerDeseo(f.id, si and "os" or nil)
      if ok == false then FL.Msg(err) end
    end, L["Lo quieres para tu segunda especialización: cuesta menos pero va detrás de cualquier Principal."])
    f.os:SetPoint("RIGHT", -8, 0)
    f.noEquipo = UI.Texto(f, "GameFontDisableSmall", 194); f.noEquipo:SetPoint("RIGHT", -8, 0); f.noEquipo:SetJustifyH("CENTER"); f.noEquipo:SetText(L["No entra en el reparto por puntos"])
  end, function(f, o)
    local cab = o.cabecera
    f.grupo:SetShown(cab); f.marca:SetShown(cab); f.hi:SetShown(not cab)
    f.icono:SetShown(not cab); f.nombre:SetShown(not cab); f.ranura:SetShown(not cab); f.quieren:SetShown(not cab); f.entregado:SetShown(not cab); f.jefeT:SetShown(not cab)
    f.bg:SetAlpha(cab and 0 or 1)
    for _, t in ipairs(f.filete) do t:SetShown(not cab) end
    if cab then
      f.id = nil
      f.quierenZona:Hide()
      f.grupo:SetText(o.texto .. UI.Color("ffa0aab6", "  " .. o.n))
      f.ms:Hide(); f.os:Hide(); f.noEquipo:Hide()
      return
    end
    f.id = o[1]
    f.icono:Poner(o[1])
    f.icono.extra = nil
    -- el nombre, en el idioma del juego de cada uno; el de la lista (en inglés) solo mientras el juego no lo ha dado
    local delJuego = (FL.InfoObjeto(o[1]) or {}).nombre
    f.nombre:SetText(UI.Color(UI.CALIDAD[o[4]] or "ffffffff", delJuego or o[2]))
    f.nombre:ClearAllPoints(); f.nombre:SetPoint("LEFT", 54, o.jefe and 8 or 0)   -- viendo toda la banda, debajo va el jefe
    f.jefeT:SetText(o.jefe or "")
    local info = FL.InfoObjeto(o[1])
    -- la ranura basta: el tipo (tela, mazas...) ya lo dice la cabecera del grupo
    local det = (o[3] ~= "" and (FL.RanuraTexto(o[3]):match("^([^,]+)") or o[3]) or L["Otro"])
    if FL.ObjetoADados(o[1]) then det = det .. " · " .. L["a dados"]
    elseif info and info.ilvl then det = det .. " · " .. FL.Num(FL.CosteGP(info.ilvl, info.ranura)) .. " GP" end
    f.ranura:SetText(det)
    local l = FL.QuienLoQuiere(o[1])
    -- solo el nombre de pila para que quepan en una línea: los dos primeros y «+N»
    local nombres = {}
    for k = 1, math.min(2, #l) do nombres[#nombres + 1] = Pila(l[k].clave) end
    local recibido = FL.Calcular().porObjeto[o[1]]
    f.quieren:SetText(#l > 0 and (table.concat(nombres, ", ") .. (#l > 2 and UI.Color("ffc0c8d2", " +" .. (#l - 2)) or "")) or "")
    f.quieren:ClearAllPoints(); f.quieren:SetPoint("LEFT", 548, recibido and 8 or 0)
    f.quierenZona:SetShown(#l > 0)
    f.entregado:ClearAllPoints(); f.entregado:SetPoint("LEFT", 548, #l > 0 and -9 or 0)
    f.entregado:SetText(recibido and (#recibido == 1 and L["Entregado 1 vez"] or (L["Entregado %d veces"]):format(#recibido)) or "")
    local mi = FL.MisDeseos()[o[1]]
    local equipo = FL.EsEquipo(o)
    f.ms:SetShown(equipo); f.os:SetShown(equipo); f.noEquipo:SetShown(not equipo)
    -- el puesto en tu lista va en el lado marcado: «Principal n.º 2»
    local aDados = FL.ObjetoADados(o[1]) == true
    f.ms.tip = aDados and L["Lo quieres para tu especialización principal. Esta banda se tira a dados y no cuesta puntos. Vuelve a pulsar para quitarlo."]
      or L["Lo quieres para tu especialización principal: coste completo y prioridad normal. Vuelve a pulsar para quitarlo."]
    f.os.tip = aDados and L["Lo quieres para tu segunda especialización. Esta banda se tira a dados, detrás de quien lo pida de Principal, y no cuesta puntos."]
      or L["Lo quieres para tu segunda especialización: cuesta menos pero va detrás de cualquier Principal."]
    f.ms:Poner(mi ~= nil and mi.r == "ms", mi and ("n.º " .. mi.n))
    f.os:Poner(mi ~= nil and mi.r == "os", mi and ("n.º " .. mi.n))
  end)
  Ancla(v.objetos.s, 16, -210, -8, 28, W - 10)
  v.colCab:SetPoint("BOTTOMLEFT", v.objetos.s, "TOPLEFT", 0, 4); v.colCab:SetWidth(W - 10)   -- lo mismo que las filas
  -- pie: cómo va tu lista
  v.estado = UI.Texto(c, "GameFontDisableSmall", W - 20); v.estado:SetPoint("BOTTOMLEFT", 18, 8); v.estado:SetWordWrap(false)
  v.vacio = UI.Texto(c, "GameFontDisable", 600); v.vacio:SetPoint("TOPLEFT", 20, -240); v.vacio:Hide()
end, actualizar = function(v)
  if FL.PonerRanuraSet then FL.PonerRanuraSet() end
  local misDeseos = FL.MisDeseos()
  if not FL.BANDAS[bandaSel] then bandaSel = 1 end
  local b = FL.BANDAS[bandaSel]
  if not b then return end
  if jefeSel > #b.jefes or (jefeSel == 0 and #(b.basura or {}) == 0) then jefeSel = -1 end
  -- bandas
  local x = 18
  for i, bn in ipairs(FL.BANDAS) do
    local t = v.bandas[i]
    if not t then
      t = UI.Chip(v.cabezal.capa, bn.nombre, function() if bandaSel ~= i then bandaSel = i; jefeSel = 1; FL.Refrescar() end end)
      v.bandas[i] = t
    end
    t.nombre, t.texto = bn.nombre, bn.nombre
    t:Activar(bandaSel == i)
    t:ClearAllPoints(); t:SetPoint("TOPLEFT", x, -54); x = x + t:GetWidth() + 6
  end
  -- fila de retratos: toda la banda, cada jefe y el trash
  local d = { { texto = L["Toda la banda"], corto = L["Todo"], jefe = -1 } }
  for ji, j in ipairs(b.jefes) do d[#d + 1] = { texto = j.nombre, jefe = ji, retrato = j.retrato, n = #(j.objetos or {}) } end
  if b.basura and #b.basura > 0 then d[#d + 1] = { texto = L["Trash de la banda"], corto = L["Trash"], jefe = 0, n = #b.basura } end
  x = 18
  for i, dd in ipairs(d) do
    local r = v.retratos[i]
    if not r then
      r = CreateFrame("Button", nil, v.cabezal.capa); r:SetHeight(40)
      r.retrato = UI.Retrato(r, 36); r.retrato:SetPoint("CENTER")
      r.capa = CreateFrame("Frame", nil, r); r.capa:SetAllPoints()   -- el aro, por encima del retrato
      r.aro = r.capa:CreateTexture(nil, "OVERLAY"); r.aro:SetTexture(UI.CARPETA .. "Texturas\\Aro"); r.aro:SetSize(42, 42); r.aro:SetPoint("CENTER")
      r.t = UI.Texto(r, "GameFontHighlightSmall"); r.t:SetPoint("CENTER"); r.t:SetJustifyH("CENTER")
      r:SetScript("OnClick", function(self) jefeSel = self.jefe; FL.Refrescar() end)
      r:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:AddLine(self.nombre, 1, 1, 1)
        if self.n then GameTooltip:AddLine((L["%d objetos"]):format(self.n), 0.88, 0.90, 0.93) end
        GameTooltip:Show()
        if self.jefe ~= jefeSel then self.aro:SetVertexColor(1, 1, 1, 1); self.retrato:SetAlpha(1) end
      end)
      r:SetScript("OnLeave", function(self) GameTooltip:Hide(); self:Pintar() end)
      function r:Pintar()
        local sel = self.jefe == jefeSel
        if sel then self.aro:SetVertexColor(1, 0.42, 0.12, 1) else self.aro:SetVertexColor(0.50, 0.56, 0.64, 1) end
        self.retrato:SetAlpha(sel and 1 or 0.85)
        UI.Encender(self.t, sel)
        self.t:SetText(self.corto and UI.Color(UI.SOBRE, self.corto) or "")
      end
      v.retratos[i] = r
    end
    r.jefe, r.nombre, r.corto, r.n = dd.jefe, dd.texto, not dd.retrato and (dd.corto or dd.texto) or nil, dd.n
    r.retrato:SetShown(dd.retrato ~= nil); r.aro:SetShown(dd.retrato ~= nil)
    if dd.retrato then r.retrato:Poner(dd.retrato) end
    if not rawget(r, "esRedondo") and not dd.retrato then UI.Redondo(r, 0.243, 0.282, 0.337, 1, 5); r.cuadro = UI.ResalteDentro(r) end
    -- el mismo botón puede ser «Trash» en una banda y un jefe en otra: el resalte cuadrado, solo cuando es un botón de texto
    local cuadro = rawget(r, "cuadro"); if cuadro then cuadro:SetShown(dd.retrato == nil) end
    r:Pintar()
    if r.Colores and rawget(r, "Colores") then
      local c = r.jefe == jefeSel and UI.C.brasa or UI.C.boton
      r:Colores(c[1], c[2], c[3], dd.retrato and 0 or 1)
    end
    local w = dd.retrato and 40 or math.max(48, math.floor((r.t:GetStringWidth() or 40) + 20))
    r:SetSize(w, dd.retrato and 40 or 28)
    r:ClearAllPoints(); r:SetPoint("LEFT", v.cabezal.capa, "TOPLEFT", x, -143); r:Show()
    x = x + w + 6
  end
  for i = #d + 1, #v.retratos do v.retratos[i]:Hide() end
  local objetos = {}
  if jefeSel == 0 then objetos = b.basura or {}
  elseif jefeSel == -1 then
    -- toda la banda: cada objeto lleva el nombre de su jefe
    for _, j in ipairs(b.jefes) do
      for _, o in ipairs(j.objetos or {}) do
        local copia = { jefe = j.nombre }
        for k, x in pairs(o) do copia[k] = x end
        objetos[#objetos + 1] = copia
      end
    end
  else objetos = (b.jefes[jefeSel] or b.jefes[1]).objetos end
  local cupos, plan = FL.CuposDeseo()
  FL.cuadro.plan = plan
  -- lo que deja pasar la búsqueda y «Solo mi lista»: los números de los filtros cuentan justo lo que van a enseñar
  local function Coincide(o)
    if filtroTexto == "" then return true end
    -- se busca por el nombre del juego y por el inglés de la lista
    local delJuego = (FL.InfoObjeto(o[1]) or {}).nombre or ""
    return ((o[2] or "") .. " " .. delJuego .. " " .. (o.jefe or "") .. " " .. (o[3] or "")):lower():find(filtroTexto, 1, true) ~= nil
  end
  local hay, familias, cuenta, porFamilia, total, nMios = {}, {}, {}, {}, 0, 0
  for _, o in ipairs(objetos) do
    local g = FL.GrupoBotin(o); local fam = Familia(g)
    hay[g], familias[fam] = true, true
    if Coincide(o) then
      local mio = misDeseos[o[1]] ~= nil
      if mio then nMios = nMios + 1 end
      if mio or not filtroMios then
        total = total + 1
        cuenta[g] = (cuenta[g] or 0) + 1
        porFamilia[fam] = (porFamilia[fam] or 0) + 1
      end
    end
  end
  if filtroCat and not familias[filtroCat] then filtroCat = nil end
  for g in pairs(filtroTipos) do if not hay[g] or Familia(g) ~= filtroCat then filtroTipos[g] = nil end end
  v.limpiar:SetShown(filtroMios or filtroCat ~= nil or next(filtroTipos) ~= nil or filtroTexto ~= "")
  -- coloca chips uno tras otro; lo que no cabe pasa a la fila siguiente. Devuelve dónde acaba
  local function PonerChips(padre, lista, datos, x0, y, ancho, crear)
    local x = x0
    for i, ch in ipairs(datos) do
      local f = lista[i]
      if not f then f = crear(); lista[i] = f end
      f.clave, f.texto = ch.clave, ch.texto
      f:Activar(ch.activo, ch.n)
      if x > x0 and x + f.ancho > ancho then x = x0; y = y + 28 end
      f:ClearAllPoints(); f:SetPoint("TOPLEFT", padre, "TOPLEFT", x, -y); f:Show()
      x = x + f.ancho + 6
    end
    for i = #datos + 1, #lista do lista[i]:Hide() end
    return x, y
  end
  -- primera fila: una sola opción (todo o una familia)
  local chips, famSel = { { clave = "todo", texto = L["Todo"], n = total, activo = not filtroCat } }, nil
  for _, fam in ipairs(FAMILIAS) do
    if familias[fam[1]] then
      chips[#chips + 1] = { clave = fam[1], texto = fam[2], n = porFamilia[fam[1]] or 0, activo = filtroCat == fam[1] }
      if filtroCat == fam[1] then famSel = fam end
    end
  end
  local xm = PonerChips(v.filtros, v.chips, chips, 0, 0, 2000, function()
    return UI.Chip(v.filtros, "", function(self)
      if self.clave == "todo" then filtroCat = nil else filtroCat = self.clave end
      wipe(filtroTipos); FL.Refrescar()
    end)
  end)
  v.mios:SetShown(nMios > 0 or filtroMios); v.mios:Activar(filtroMios, nMios)
  v.mios:ClearAllPoints(); v.mios:SetPoint("TOPLEFT", xm + 12, -1)
  -- dentro de la familia elegida, sus tipos (si tiene más de uno)
  local sub = {}
  if famSel then
    for _, g in ipairs(FL.GRUPOS_BOTIN) do
      if hay[g[1]] and Familia(g[1]) == filtroCat then sub[#sub + 1] = { clave = g[1], texto = g[3] or g[2], n = cuenta[g[1]] or 0, activo = filtroTipos[g[1]] == true } end
    end
    if #sub < 2 then sub = {} end
  end
  local altoFiltros = 24
  v.tipos:SetShown(#sub > 0)
  if #sub > 0 then
    v.tipos:ClearAllPoints(); v.tipos:SetPoint("TOPLEFT", 0, -30)
    v.todos.texto = famSel[3]; v.todos:Activar(not HayFiltroTipo())
    local xt = 10 + math.ceil(v.tiposT:GetStringWidth() or 110) + 10
    v.todos:ClearAllPoints(); v.todos:SetPoint("TOPLEFT", xt, -6)
    local _, y = PonerChips(v.tipos, v.subchips, sub, xt + v.todos.ancho + 10, 6, W - 20, function()
      return UI.ChipMarca(v.tipos, "", function(self) filtroTipos[self.clave] = (not filtroTipos[self.clave]) or nil; FL.Refrescar() end)
    end)
    v.tipos:SetHeight(y + 28)
    altoFiltros = 30 + y + 28
  end
  v.filtros:SetHeight(altoFiltros)
  v.franja:SetHeight(altoFiltros + 20)
  v.objetos.s:SetPoint("TOPLEFT", 16, -(Y_FILTROS + altoFiltros + 42))
  -- título: el jefe elegido, o la banda entera (con su último jefe en grande)
  local jefe = jefeSel > 0 and b.jefes[jefeSel] or nil
  v.cabezal:Banda(b.nombre, jefe and jefe.retrato or RetratoBanda(b.nombre))
  -- filtro por familia, tipo, mi lista y texto
  local vistos = {}
  for _, o in ipairs(objetos) do
    local g = FL.GrupoBotin(o)
    local pasa = (not filtroCat or Familia(g) == filtroCat) and (not HayFiltroTipo() or filtroTipos[g])
    if pasa and filtroMios and not misDeseos[o[1]] then pasa = false end
    pasa = pasa and Coincide(o)
    if pasa then vistos[#vistos + 1] = o end
  end
  -- el título cuenta lo que se ve: «28 de 228 objetos» cuando hay filtro o búsqueda
  v.titulo:SetText(jefe and jefe.nombre or (jefeSel == 0 and L["Trash de la banda"] or b.nombre))
  v.sub:SetText(UI.Color("ffc0c8d2", (#vistos < #objetos and ((L["%d de %d"]):format(#vistos, #objetos)) or tostring(#objetos)) .. " " .. L["objetos"]))
  local filas = FL.AgruparBotin(vistos)
  v.vacio:SetShown(#filas == 0); v.vacio:SetPoint("TOPLEFT", 20, -(Y_FILTROS + altoFiltros + 26))
  v.vacio:SetText(#objetos > 0 and L["Nada coincide con la búsqueda o los filtros. Pulsa el aspa de la derecha para quitarlos."] or L["Elige un jefe arriba."])
  v.objetos:Poner(filas)
  FL.cuadro.filasBotin = filas
  v.estado:SetText(#plan > 0 and (L["Tu lista: |cffff8a3c%d|r marcados. El orden se cambia en Mi lista."]):format(#plan)
    or L["Pulsa Principal o Segunda en lo que quieras; se quita volviendo a pulsar."])
  v.colCab:SetShown(#filas > 0)
end }

-- Selección y filtro de la sección Botín desde fuera (comandos y pruebas). tipo nil = quitar filtro.
function FL.BotinSeleccionar(banda, jefe) bandaSel, jefeSel = banda or bandaSel, jefe == nil and -1 or jefe; FL.Refrescar() end
function FL.BotinBandas() jefeSel = -1; FL.Refrescar() end   -- la banda entera
function FL.BotinFiltrar(tipo, texto)
  if tipo == nil then wipe(filtroTipos); filtroMios = false; filtroCat = nil
  elseif tipo == "mios" then filtroMios = not filtroMios
  elseif FAMILIA_DE[tipo] or tipo == "recetas" or tipo == "otros" then
    local fam = Familia(tipo)
    if filtroCat ~= fam then filtroCat = fam; wipe(filtroTipos) end
    filtroTipos[tipo] = (not filtroTipos[tipo]) or nil
  else filtroCat = (filtroCat ~= tipo) and tipo or nil; wipe(filtroTipos) end
  if texto ~= nil then filtroTexto = texto:lower() end
  FL.Refrescar()
end

-------------------------------------------------------------------------------
-- Vista: Bandas (cada banda creada en el calendario: tarjetas por fecha arriba y su estado debajo)
-------------------------------------------------------------------------------
local bandaSelId
local verCanceladas = false
local function EstadoTexto(E)
  if E.estado == "cancelada" then return L["Cancelada"], "ffff5555" end
  if E.estado == "encurso" then return L["En curso"], "ff66d19e" end
  if E.estado == "proxima" then return L["Próxima"], "ffff8a3c" end
  return L["Hecha"], "ffc0c8d2"
end
local ORDEN_ESTADO = { encurso = 1, proxima = 2, hecha = 3, cancelada = 4 }
local JEFES_FILA = 3
-- A la izquierda, las bandas (en curso, próximas por fecha, hechas de la más reciente a la más antigua; las canceladas,
-- solo si se pide). A la derecha, la elegida: cabecera fija y debajo lo que toca según su estado.
vistas.bandas = { construir = function(v, c)
  FL.vistaBandas = v
  v.lista = Lista(c, "OathboundBandasLista", function(d) return d.grupo and 24 or 84 end, function(f)
    f.tarj = CreateFrame("Frame", nil, f); f.tarj:SetAllPoints()   -- la tarjeta entera, para esconderla en los rótulos de grupo
    TarjetaBanda(f.tarj, 212, 84)
    f.grupo = UI.Texto(f, "GameFontNormalSmall", 200); f.grupo:SetPoint("BOTTOMLEFT", 4, 3)
    f:SetScript("OnClick", function(self) if self.id then bandaSelId = self.id; FL.Refrescar() end end)
  end, function(f, d)
    f.id = d.id
    local g = d.grupo ~= nil
    f.grupo:SetShown(g); f.tarj:SetShown(not g)
    if g then f.grupo:SetText(d.grupo); return end
    local x, E = d.x, d.E
    local et, ec = EstadoTexto(E)
    f.tarj:Tarjeta(x.banda, FL.DiaSemana(x.cuando or 0) .. " " .. FL.Fecha(x.cuando),
      UI.Color(ec, et) .. UI.Color("ffdfe4ea", E.estado == "proxima" and (" · " .. #x.si .. "/" .. (x.plazas or 0)) or ((E.estado == "hecha" or E.estado == "encurso") and (" · " .. E.muertos .. "/" .. E.total .. " " .. L["jefes"]) or "")),
      x.id == bandaSelId)
    f:SetAlpha(E.estado == "cancelada" and 0.6 or 1)
  end)
  Ancla(v.lista.s, 8, -8, -(W - 212), 34, 212)
  v.canceladas = UI.Casilla(c, L["Ver canceladas"], function(si) verCanceladas = si; FL.Refrescar() end)
  v.canceladas:SetPoint("BOTTOMLEFT", 6, 4)
  -- cabecera fija de la banda elegida
  local h = CreateFrame("Frame", nil, c); h:SetPoint("TOPLEFT", 232, -8); h:SetPoint("TOPRIGHT", -8, -8); h:SetHeight(84)
  UI.Panel(h)
  v.escena = UI.Escena(h, 250, 80, "BORDER"); v.escena:SetPoint("RIGHT", -2, 0)
  local vel = UI.Fundido(h, "derecha", UI.C.panel[1], UI.C.panel[2], UI.C.panel[3], 1, "ARTWORK"); vel:SetPoint("TOPLEFT", v.escena); vel:SetPoint("BOTTOMLEFT", v.escena); vel:SetWidth(200)
  v.cabecera = h
  v.ret = UI.Retrato(h, 60); v.ret:SetPoint("LEFT", 10, 0)
  v.titulo = UI.Texto(h, "GameFontNormalLarge", 380); v.titulo:SetPoint("TOPLEFT", 82, -10); v.titulo:SetWordWrap(false)
  v.estadoIns = UI.Insignia(h); v.estadoIns:SetPoint("TOPRIGHT", -12, -10)
  v.sub = UI.Texto(h, "GameFontHighlightSmall", 560); v.sub:SetPoint("TOPLEFT", 82, -32); v.sub:SetWordWrap(false)
  v.barra = UI.Barra(h, 420, 8); v.barra:SetPoint("TOPLEFT", 82, -54)
  v.barraT = UI.Texto(h, "GameFontHighlightSmall", 150); v.barraT:SetPoint("LEFT", v.barra, "RIGHT", 10, 0); v.barraT:SetWordWrap(false)
  v.nota = UI.Texto(h, "GameFontHighlightSmall", 580); v.nota:SetPoint("TOPLEFT", 82, -66); v.nota:SetWordWrap(false)
  -- detalle: lista con filas de varios tipos
  v.detalle = Lista(c, "OathboundBandasDetalle", function(d) return d.alto or 24 end, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.cab = UI.Cabecera(f, ""); f.cab:SetPoint("TOPLEFT", 0, 0); f.cab:SetPoint("TOPRIGHT", 0, 0)
    f.t = UI.Texto(f, "GameFontHighlightSmall", W - 270); f.t:SetPoint("TOPLEFT", 8, -4); f.t:SetSpacing(4); f.t:SetJustifyV("TOP")
    f.icono = UI.IconoObjeto(f, 22); f.icono:SetPoint("LEFT", 6, 0)
    f:SetScript("OnClick", UI.ClicFila)
    f.nombre = UI.Texto(f, "GameFontHighlight", 250); f.nombre:SetPoint("LEFT", 34, 0); f.nombre:SetWordWrap(false)
    f.estado = UI.Texto(f, "GameFontHighlightSmall", 340); f.estado:SetPoint("LEFT", 292, 0); f.estado:SetWordWrap(false)
    -- jefes en rejilla: retrato, nombre y hora a la que cayó (apagado si no ha caído)
    f.celdas = {}
    for i = 1, JEFES_FILA do
      local b = CreateFrame("Button", nil, f); b:SetSize(212, 30); b:SetPoint("LEFT", (i - 1) * 216, 0)
      b.bg = UI.Fondo(b, 1, 1, 1, 0.04)
      b.hi = UI.Resalte(b)
      b.retrato = UI.Retrato(b, 24); b.retrato:SetPoint("LEFT", 4, 0)
      b.nombre = UI.Texto(b, "GameFontHighlightSmall", 132); b.nombre:SetPoint("LEFT", 32, 0); b.nombre:SetWordWrap(false)
      b.hora = UI.Texto(b, "GameFontHighlightSmall", 40); b.hora:SetPoint("RIGHT", -6, 0); b.hora:SetJustifyH("RIGHT")
      b:SetScript("OnClick", function(self) if self.muerto then FL.VerCombate(self.jefe, self.banda, self.cuando) end end)
      UI.Tip(b, L["Jefe"], L["Con hora: cayó en esta banda; clic para ver lo mejor del combate. Apagado: todavía no."])
      f.celdas[i] = b
    end
    f.menciones = {}
    f:SetScript("OnClick", function(self) if self.clave then FL.VerFicha(self.clave) end end)
  end, function(f, d)
    f.clave = d.clave
    for i = 1, JEFES_FILA do
      local m = d.tipo == "menciones" and d.menciones[i] or nil
      if m and not f.menciones[i] then f.menciones[i] = FichaMencion(f, 212); f.menciones[i]:SetPoint("LEFT", (i - 1) * 216, 0) end
      if f.menciones[i] then f.menciones[i]:Poner(m) end
    end
    f.cab:SetShown(d.tipo == "cab"); f.cab.t:SetText(d.texto or "")
    f.t:SetShown(d.tipo == "texto"); f.t:SetText(d.tipo == "texto" and (d.texto or "") or "")
    local obj = d.tipo == "objeto"
    f.hi:SetShown(obj)
    f.icono:SetShown(obj); f.nombre:SetShown(obj); f.estado:SetShown(obj)
    f.bg:SetVertexColor(1, 1, 1, obj and 0.04 or 0)
    if obj then
      f.icono:Poner(d.id)
      f.nombre:SetText(UI.NombreObjeto(d.id))
      f.estado:SetText(d.estado or "")
    end
    for i, b in ipairs(f.celdas) do
      local sj = d.tipo == "jefes" and d.jefes[i]
      b:SetShown(sj and true or false)
      if sj then
        b.jefe, b.banda, b.cuando, b.muerto = sj.nombre, d.banda, sj.cuando, sj.muerto
        b.retrato:SetShown(sj.retrato ~= nil); if sj.retrato then b.retrato:Poner(sj.retrato) end
        b.retrato:SetAlpha(sj.muerto and 1 or 0.35)
        b.nombre:SetText(sj.muerto and sj.nombre or UI.Color("ffa0aab6", sj.nombre))
        b.hora:SetText(sj.muerto and UI.Color("ff66d19e", date("%H:%M", sj.cuando)) or "")
        b.bg:SetVertexColor(1, 1, 1, sj.muerto and 0.08 or 0.03)
      end
    end
  end)
  Ancla(v.detalle.s, 232, -100, -30, 8, W - 250)
  v.vacio = UI.Texto(c, "GameFontHighlight", W - 60); v.vacio:SetPoint("TOPLEFT", 20, -40); v.vacio:SetSpacing(4); v.vacio:Hide()
end, actualizar = function(v)
  -- bandas creadas en el calendario: futuras y de los últimos 60 días
  local ahora = time()
  local eventos, nCanceladas = {}, 0
  for _, x in ipairs(FL.Eventos()) do
    if (x.cuando or 0) > ahora - 60 * 86400 then
      local E = FL.EstadoEvento(x)
      if E.estado == "cancelada" then nCanceladas = nCanceladas + 1 end
      -- las que aún no han empezado están en Calendario (allí se apunta la gente): aquí, solo lo ya jugado
      if E.estado == "proxima" then
      elseif E.estado ~= "cancelada" or verCanceladas or x.id == bandaSelId then eventos[#eventos + 1] = { id = x.id, x = x, E = E } end
    end
  end
  table.sort(eventos, function(a, b)
    local oa, ob = ORDEN_ESTADO[a.E.estado] or 9, ORDEN_ESTADO[b.E.estado] or 9
    if oa ~= ob then return oa < ob end
    local ta, tb = a.x.cuando or 0, b.x.cuando or 0
    if ta == tb then return a.id < b.id end
    if a.E.estado == "proxima" then return ta < tb end   -- la más cercana primero
    return ta > tb                                        -- lo pasado, de lo más reciente a lo más antiguo
  end)
  v.canceladas:SetShown(nCanceladas > 0)
  v.canceladas.etiqueta:SetText(L["Ver canceladas"] .. UI.Color("ffb4bdc9", " (" .. nCanceladas .. ")"))
  -- selección por defecto: la primera de la lista (en curso; si no, la próxima; si no, la última hecha)
  local sel
  for _, d in ipairs(eventos) do if d.id == bandaSelId then sel = d end end
  if not sel then sel = eventos[1]; bandaSelId = sel and sel.id or nil end
  local filas, grupo = {}, nil
  local NOMBRE_GRUPO = { encurso = L["En curso"], proxima = L["Próximas"], hecha = L["Hechas"], cancelada = L["Canceladas"] }
  for _, d in ipairs(eventos) do
    if d.E.estado ~= grupo then grupo = d.E.estado; filas[#filas + 1] = { grupo = NOMBRE_GRUPO[grupo] or grupo } end
    filas[#filas + 1] = d
  end
  v.lista:Poner(filas)
  v.cabecera:SetShown(sel ~= nil)
  if not sel then
    v.detalle:Poner({})
    FL.cuadro.filasBandas = {}
    v.vacio:SetText(UI.Color("ffb4bdc9", L["Todavía no se ha jugado ninguna banda del calendario. Cuando empiece una, aquí verás sus jefes, quién fue y qué se repartió. Las próximas están en Calendario."]))
    v.vacio:Show()
    return
  end
  v.vacio:Hide()
  local x, E = sel.x, sel.E
  local et, ec = EstadoTexto(E)
  local futura = E.estado == "proxima"
  local jugada = E.estado == "encurso" or E.estado == "hecha"
  -- cabecera
  local r = RetratoBanda(x.banda)
  v.ret:SetShown(r ~= nil); if r then v.ret:Poner(r) end
  v.escena:Banda(x.banda)
  v.titulo:SetText((x.banda or "?") .. UI.Color("ffb4bdc9", "  ·  " .. FL.DiaSemana(x.cuando or 0) .. " " .. FL.Fecha(x.cuando)))
  v.estadoIns:Poner(et, ec)
  v.sub:SetText((L["%d plazas · creada por %s el %s"]):format(x.plazas or 0, FL.Color(x.creador or "?"), FL.Fecha(x.creado, true)))
  v.barra:SetShown(E.estado ~= "cancelada"); v.barraT:SetShown(E.estado ~= "cancelada")
  if jugada then
    v.barra:Poner(E.total > 0 and E.muertos / E.total or 0)
    v.barraT:SetText((L["%d de %d jefes"]):format(E.muertos, E.total))
  else
    v.barra:Poner((x.plazas or 0) > 0 and #x.si / x.plazas or 0)
    v.barraT:SetText((L["%d de %d apuntados"]):format(#x.si, x.plazas or 0))
  end
  v.nota:SetText((x.nota and x.nota ~= "") and ("“" .. x.nota .. "”") or "")
  -- detalle según el estado. `logico` es lo mismo en plano, para pruebas y diagnóstico.
  local d, logico = {}, { { tipo = "banner" } }
  local function Fila(f) d[#d + 1] = f; logico[#logico + 1] = f end
  local function Nombres(lista)
    local t = {}
    for _, i in ipairs(lista) do t[#t + 1] = FL.Color(type(i) == "table" and i.clave or i) end
    return #t > 0 and table.concat(t, ", ") or UI.Color("ffa0aab6", L["nadie"])
  end
  local function Texto(lineas) Fila({ tipo = "texto", texto = table.concat(lineas, "\n"), alto = #lineas * 20 + 10 }) end
  -- apuntados por papel (bandas por jugar, y también en curso)
  if futura or E.estado == "encurso" or E.estado == "cancelada" then
    local porPapel = { tank = {}, heal = {}, dps = {} }
    for _, i in ipairs(x.si) do local p = FL.PapelEnRaid(i.clave, x.plazas); porPapel[p] = porPapel[p] or {}; table.insert(porPapel[p], i) end
    Fila({ tipo = "cab", texto = (L["Apuntados (%d de %d)"]):format(#x.si, x.plazas or 0)
      .. ((futura and x.huecos > 0) and UI.Color("ffffc44d", "  ·  " .. (L["faltan %d"]):format(x.huecos)) or ""), alto = 26 })
    local g = {
      UI.Color("ffff8a3c", L["Tanques"] .. " (" .. #porPapel.tank .. "): ") .. Nombres(porPapel.tank),
      UI.Color("ffff8a3c", L["Sanadores"] .. " (" .. #porPapel.heal .. "): ") .. Nombres(porPapel.heal),
      UI.Color("ffff8a3c", L["Daño"] .. " (" .. #porPapel.dps .. "): ") .. Nombres(porPapel.dps),
    }
    if #x.reserva > 0 then g[#g + 1] = UI.Color("ffffc44d", L["Reserva"] .. " (" .. #x.reserva .. "): ") .. Nombres(x.reserva) end
    if #x.no > 0 then g[#g + 1] = UI.Color("ffff7f50", L["No van"] .. " (" .. #x.no .. "): ") .. Nombres(x.no) end
    Texto(g)
    if futura then Fila({ tipo = "texto", texto = UI.Color("ffb4bdc9", L["Para apuntarte o cambiar tu respuesta, ve a Calendario."]), alto = 22 }) end
  end
  if jugada then
    -- jefes en rejilla de tres
    Fila({ tipo = "cab", texto = (L["Jefes (%d/%d)"]):format(E.muertos, E.total) .. UI.Color("ffb4bdc9", "  ·  " .. (L["%s EP repartidos"]):format(FL.Num(E.ep))), alto = 26 })
    d[#d] = nil                                   -- la cabecera se vuelve a meter abajo, tras las filas lógicas de jefe
    local cab = logico[#logico]
    d[#d + 1] = cab
    for i = 1, #E.jefes, JEFES_FILA do
      local fila = { tipo = "jefes", jefes = {}, banda = x.banda, alto = 32 }
      for k = i, math.min(i + JEFES_FILA - 1, #E.jefes) do
        fila.jefes[#fila.jefes + 1] = E.jefes[k]
        logico[#logico + 1] = { tipo = "jefe", muerto = E.jefes[k].muerto, nombre = E.jefes[k].nombre }
      end
      d[#d + 1] = fila
    end
    -- lo mejor de la noche
    local men = Menciones(FL.MencionesNoche, x.banda, x.cuando)
    if #men > 0 then Fila({ tipo = "cab", texto = L["Lo mejor de la noche"], alto = 26 }) end
    for i = 1, #men, JEFES_FILA do
      local fila = { tipo = "menciones", menciones = {}, alto = 58 }
      for k = i, math.min(i + JEFES_FILA - 1, #men) do fila.menciones[#fila.menciones + 1] = men[k] end
      Fila(fila)
    end
    -- asistencia
    Fila({ tipo = "cab", texto = (L["Asistieron (%d)"]):format(E.nAsistentes), alto = 26 })
    local faltaron = {}
    for _, i in ipairs(x.si) do if not E.asistentes[i.clave] then faltaron[#faltaron + 1] = i.clave end end
    local g = { Nombres(E.listaAsistentes) }
    if #faltaron > 0 then g[#g + 1] = UI.Color("ffff7f50", L["Apuntados que no vinieron: "]) .. Nombres(faltaron) end
    Texto(g)
    -- botín
    Fila({ tipo = "cab", texto = (L["Objetos entregados (%d)"]):format(#E.objetos), alto = 26 })
    for _, e in ipairs(E.objetos) do
      local m = FL.MOTIVO[e.r or ""] or (e.o == "os" and FL.MOTIVO.segunda) or FL.MOTIVO.puntos
      Fila({ tipo = "objeto", id = e.i, clave = e.p and e.p[1], alto = 26,
        estado = FL.Color(e.p and e.p[1] or "?") .. UI.Color("ffc0c8d2", " · " .. (m and m.nombre or "") .. " · " .. FL.Num(e.v) .. " GP" .. (e.j and (" · " .. e.j) or "")) })
    end
    if #E.objetos == 0 then Fila({ tipo = "texto", texto = UI.Color("ffa0aab6", L["Ninguno todavía."]), alto = 22 }) end
  end
  v.detalle:Poner(d)
  FL.cuadro.filasBandas = logico
end }
function FL.BandasSeleccionar(id) bandaSelId = id; FL.Refrescar() end

-------------------------------------------------------------------------------
-- Vista: Calendario (bandas programadas: apuntarse si hay hueco y ver quién va)
-------------------------------------------------------------------------------
local eventoSel          -- id del evento elegido
local editando           -- id del evento que se está cambiando en el formulario (oficiales)
local verPasadas = false
local nuevaBanda = false -- oficiales: «Nueva banda» pulsado; a la derecha salen las bandas para programar otra, sin tocar las que hay
-- Abre Bandas > Calendario con esa banda ya elegida (botón «Ver apuntados» de Inicio).
function FL.VerEvento(id)
  if not id then return end
  eventoSel = id; editando = nil; nuevaBanda = false
  FL.Mostrar("calendario")
end
local cal = { banda = nil, dia = nil, hora = 21, min = 0, mes = 0, plazas = nil }   -- formulario de oficiales
local ESTADO_COLOR = { si = "ff66d19e", reserva = "ffffc44d", no = "ffff7f50" }
local ESTADO_TEXTO = { si = L["vas"], reserva = L["en reserva"], no = L["no vas"] }
local ordenRaids = {}   -- [id de la banda del calendario] = 1 para la próxima, 2 para la siguiente...
-- Tabla de apuntados: una fila por papel y, si hay, otra de reserva y otra de los que no van.
local TABLA_X, TABLA_COL, TABLA_ANCHO, TABLA_ALTO = 156, 2, 224, 22
local FILAS_PAPEL = { { "tank", L["Tanques"], { 0.30, 0.55, 0.85 } }, { "heal", L["Sanadores"], { 0.40, 0.82, 0.62 } }, { "dps", L["Daño"], { 1, 0.42, 0.12 } } }
local function AltoFilaPapel(n) return math.max(1, math.ceil(n / TABLA_COL)) * TABLA_ALTO + 14 end
local function PonerFilaPapel(f, d)
  f.rol:SetText(d.rotulo)
  f.cuantos:SetText(d.quiere and UI.Color(#d.gente >= d.quiere and "ff66d19e" or "ffffffff", #d.gente .. "/" .. d.quiere) or tostring(#d.gente))
  f.franja:SetVertexColor(d.color[1], d.color[2], d.color[3], 1)
  f.nadie:SetShown(#d.gente == 0)
  for i, ins in ipairs(d.gente) do
    local b = f.celdas[i]
    if not b then
      b = CreateFrame("Button", nil, f.tabla); b:SetSize(TABLA_ANCHO - 4, TABLA_ALTO)
      b:SetPoint("TOPLEFT", TABLA_X + ((i - 1) % TABLA_COL) * TABLA_ANCHO, -7 - math.floor((i - 1) / TABLA_COL) * TABLA_ALTO)
      UI.Resalte(b)
      b.icono = b:CreateTexture(nil, "ARTWORK"); b.icono:SetSize(17, 17); b.icono:SetPoint("LEFT", 2, 0)
      b.t = UI.Texto(b, "GameFontNormal", TABLA_ANCHO - 30); b.t:SetPoint("LEFT", 24, 0); b.t:SetWordWrap(false)
      b:SetScript("OnClick", function(self) if self.clave then FL.VerFicha(self.clave) end end)
      -- la nota y el aviso de «sin hueco», al pasar el ratón
      b:SetScript("OnEnter", function(self)
        if not self.ayuda then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(FL.Corto(self.clave), 1, 1, 1)
        GameTooltip:AddLine(self.ayuda, 0.88, 0.90, 0.93, true); GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      f.celdas[i] = b
    end
    b.clave = ins.clave
    UI.PonerIconoClase(b.icono, FL.ClaseDe(ins.clave))   -- icono y nombre con el color de su clase
    local extra = d.conPapel and (FL.NOMBRE_PAPEL[FL.PapelEnRaid(ins.clave, d.plazas)] or "") or ""
    local avisos = {}
    if extra ~= "" then avisos[1] = extra end   -- con un nombre largo el papel no cabe: sale entero al pasar el ratón
    if ins.sinHueco then avisos[#avisos + 1] = L["sin hueco: pasa a reserva"] end
    if ins.porOficial then avisos[#avisos + 1] = L["puso «Voy»; un oficial la deja en reserva"] end
    if ins.nota and ins.nota ~= "" then avisos[#avisos + 1] = "“" .. ins.nota .. "”" end
    b.ayuda = #avisos > 0 and table.concat(avisos, "\n") or false
    if ins.nota and ins.nota ~= "" then extra = extra .. (extra ~= "" and " · " or "") .. L["nota"] end
    b.t:SetText(FL.Color(ins.clave) .. (extra ~= "" and "  " .. UI.Color(ins.sinHueco and "ffffc44d" or "ffb4bdc9", extra) or ""))
    b:Show()
  end
  for i = #d.gente + 1, #f.celdas do f.celdas[i]:Hide() end
end
local CAL_FORM = 236      -- alto del formulario de oficiales
local CAL_LISTA = 250     -- ancho de las tarjetas de la izquierda
-- El mes a la vista: 42 celdas y su título, nada más. Pasar de mes, o elegir día u hora, solo toca el formulario:
-- repintar la sección entera en cada clic disparaba la CPU al pasar meses deprisa.
local DIAS_MES = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local function PintarMes(v)
  local hoy = date("*t", time())
  local m0 = hoy.month + cal.mes
  local anio = hoy.year + math.floor((m0 - 1) / 12)
  local mes = (m0 - 1) % 12 + 1
  local primero = time({ year = anio, month = mes, day = 1, hour = 12 })
  local dias = DIAS_MES[mes] + ((mes == 2 and (anio % 4 == 0 and anio % 100 ~= 0 or anio % 400 == 0)) and 1 or 0)
  local desplaza = (tonumber(date("%w", primero)) + 6) % 7   -- lunes = 0
  local sel = cal.dia and date("*t", cal.dia)
  local diaSel = sel and sel.year == anio and sel.month == mes and sel.day or nil
  v.mesTxt:SetText(FL.NombreMes and FL.NombreMes(mes) .. " " .. anio or date("%m/%Y", primero))
  v.mesAnt:SetEnabled(cal.mes > 0)
  for i, b in ipairs(v.celdas) do
    local d = i - desplaza
    if d < 1 or d > dias then d = nil end
    local pasado = d and (cal.mes < 0 or (cal.mes == 0 and d < hoy.day)) or false
    local color = d and (pasado and "ff7d8794" or (cal.mes == 0 and d == hoy.day and "ff66d19e")) or nil
    b.ts = d and not pasado and primero + (d - 1) * 86400 or nil
    -- solo se toca lo que cambia de un mes a otro
    local texto = d and (color and UI.Color(color, tostring(d)) or tostring(d)) or nil
    if texto and texto ~= b.puesto then b.puesto = texto; b.t:SetText(texto) end
    local elegido = d ~= nil and d == diaSel
    if elegido ~= b.elegido then b.elegido = elegido; for _, t in ipairs(b.sel) do t:SetShown(elegido) end end
    if d and pasado ~= b.pasado then b.pasado = pasado; b.bg:SetVertexColor(1, 1, 1, pasado and 0.02 or 0.08) end
    if (d ~= nil) ~= b.visible then b.visible = d ~= nil; b:SetShown(b.visible) end
  end
end

-- Hora elegida, resumen y lo que falta por elegir.
local function PintarEleccion(v)
  -- reloj
  v.horaTxt:SetText(("%02d:%02d"):format(cal.hora, cal.min))
  for _, b in ipairs(v.horas) do b:Destacar(b.hora == cal.hora) end
  for _, b in ipairs(v.minutos) do b:Destacar(b.min == cal.min) end
  -- resumen y, si falta algo, qué
  local gris = "ffb4bdc9"
  v.resumen:SetText(table.concat({
    cal.banda and UI.Color("ffff8a3c", cal.banda.nombre) or UI.Color(gris, L["Banda sin elegir"]),
    cal.dia and (FL.DiaSemana(cal.dia) .. " " .. date("%d/%m", cal.dia) .. " · " .. ("%02d:%02d"):format(cal.hora, cal.min)) or UI.Color(gris, L["Día sin elegir"]),
    cal.banda and UI.Color(gris, (L["%d plazas"]):format(cal.plazas or cal.banda.tam)) or nil }, "\n"))
  v.falta:SetText((not cal.banda and UI.Color("ffffc44d", L["Falta elegir la banda, arriba."])) or (not cal.dia and UI.Color("ffffc44d", L["Falta elegir el día en el calendario."])) or "")
  v.crear:SetEnabled(cal.banda ~= nil and cal.dia ~= nil)
end

vistas.calendario = { construir = function(v, c)
  FL.vistaCalendario = v
  v.lista = Lista(c, "OathboundCalLista", 104, function(f)
    TarjetaBanda(f, CAL_LISTA, 104)
    f.l3 = UI.Texto(f, "GameFontHighlightSmall", CAL_LISTA - 24); f.l3:SetPoint("TOPLEFT", 12, -54); f.l3:SetWordWrap(false)
    -- el orden de un vistazo: 1 = la próxima, 2 = la siguiente... (las pasadas y canceladas no llevan número)
    f.t:SetWidth(CAL_LISTA - 24 - 44); f.l1:SetWidth(CAL_LISTA - 24 - 44)   -- sitio para el número
    f.numF = CreateFrame("Frame", nil, f); f.numF:SetSize(36, 36); f.numF:SetPoint("TOPRIGHT", -8, -8)
    UI.Redondo(f.numF, 0.04, 0.04, 0.05, 0.88, 4)
    f.num = UI.Texto(f.numF, "GameFontNormalHuge", 36); f.num:SetPoint("CENTER", 0, 0); f.num:SetJustifyH("CENTER"); f.num:SetWordWrap(false); UI.LetraTitulo(f.num, 24)
    f:SetScript("OnClick", function(self) eventoSel = self.id; editando = nil; nuevaBanda = false; FL.Refrescar() end)
  end, function(f, x)
    f.id = x.id
    local n = ordenRaids[x.id]
    f.numF:SetShown(n ~= nil)
    f.num:SetText(n and UI.Color("ffff8a3c", tostring(n)) or "")
    local mia = FL.MiInscripcion(x)
    f:Tarjeta(x.banda, FL.DiaSemana(x.cuando) .. " " .. FL.Fecha(x.cuando),
      mia and UI.Color(ESTADO_COLOR[FL.MiEstado(x)], (ESTADO_TEXTO[FL.MiEstado(x)]:gsub("^%l", string.upper))) or UI.Color("ffffc44d", (L["sin apuntar"]:gsub("^%l", string.upper))),
      x.id == eventoSel and not nuevaBanda)
    f.l3:SetText((x.cancelado and UI.Color("ffff7a7a", L["Cancelada · "]) or "") .. ((L[" · %d/%d plazas"]):format(#x.si, x.plazas) .. (#x.reserva > 0 and (L[" · %d en reserva"]):format(#x.reserva) or "")):gsub("^ · ", ""))
  end)
  Ancla(v.lista.s, 8, -8, -(W - CAL_LISTA), 34, CAL_LISTA)
  v.nueva = UI.Boton(c, L["Nueva banda"], CAL_LISTA, 26, function() FL.CalendarioNueva() end, L["Programa otra banda sin tocar las que ya hay: elige cuál, el día y la hora. Puede haber varias a la vez, también de la misma banda."])
  v.nueva:SetPoint("TOPLEFT", 8, -8)
  v.pasadas = UI.Casilla(c, L["Ver pasadas y canceladas"], function(si) verPasadas = si; FL.Refrescar() end)
  v.pasadas:SetPoint("BOTTOMLEFT", 6, 4)
  -- detalle
  v.detalle = Lista(c, "OathboundCalDetalle", function(d) return d.alto or 24 end, function(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.cab = UI.Cabecera(f, ""); f.cab:SetPoint("TOPLEFT", 0, 0); f.cab:SetPoint("TOPRIGHT", 0, 0)
    f.t = UI.Texto(f, "GameFontHighlight", W - CAL_LISTA - 54); f.t:SetPoint("TOPLEFT", 8, -4); f.t:SetSpacing(3)
    -- banner (evento elegido) y fichas de banda (cuando no hay nada programado)
    f.escena = UI.Escena(f, 420, 112, "BORDER"); f.escena:SetPoint("TOPRIGHT")
    f.velo = UI.Fundido(f, "derecha", UI.C.fondo[1], UI.C.fondo[2], UI.C.fondo[3], 1, "ARTWORK"); f.velo:SetPoint("TOPRIGHT", -(420 - 260), 0); f.velo:SetSize(260, 112)
    f.veloAb = UI.Fundido(f, "arriba", UI.C.fondo[1], UI.C.fondo[2], UI.C.fondo[3], 1, "ARTWORK"); f.veloAb:SetPoint("BOTTOMLEFT"); f.veloAb:SetPoint("BOTTOMRIGHT"); f.veloAb:SetHeight(56)
    f.retGrande = UI.Retrato(f, 56); f.retGrande:SetPoint("TOPLEFT", 6, -6)
    f.titulo = UI.Texto(f, "GameFontNormalHuge", 460); f.titulo:SetPoint("TOPLEFT", 16, -12); f.titulo:SetWordWrap(false); UI.LetraTitulo(f.titulo, 26)
    f.sub = UI.Texto(f, "GameFontNormal", 460); f.sub:SetPoint("TOPLEFT", 16, -46); f.sub:SetWordWrap(false)
    f.programar = UI.Boton(f, L["Programar"], 110, 24, function()
      if not f.bandaDatos then return end
      editando = nil
      FL.CalendarioProgramar(f.bandaDatos.nombre)
    end, L["Elige esta banda: abajo escoges día y hora en el calendario."])
    f.programar:SetPoint("RIGHT", -12, 0)
    -- fila de la tabla de apuntados: a la izquierda el papel y cuántos hay; a la derecha, los nombres en columnas
    f.tabla = CreateFrame("Frame", nil, f); f.tabla:SetAllPoints()
    UI.Panel(f.tabla)
    f.franja = f.tabla:CreateTexture(nil, "ARTWORK"); f.franja:SetTexture("Interface\\Buttons\\WHITE8X8")
    f.franja:SetPoint("TOPLEFT", 2, -7); f.franja:SetPoint("BOTTOMLEFT", 2, 7); f.franja:SetWidth(3)
    f.rol = UI.Texto(f.tabla, "GameFontNormal", 88); f.rol:SetPoint("LEFT", 14, 0); f.rol:SetWordWrap(false)
    f.cuantos = UI.Texto(f.tabla, "GameFontNormal", 42); f.cuantos:SetPoint("LEFT", 102, 0); f.cuantos:SetJustifyH("RIGHT"); f.cuantos:SetWordWrap(false)
    f.raya = f.tabla:CreateTexture(nil, "ARTWORK"); f.raya:SetTexture("Interface\\Buttons\\WHITE8X8"); f.raya:SetVertexColor(0, 0, 0, 1)
    f.raya:SetPoint("TOPLEFT", TABLA_X - 8, -2); f.raya:SetPoint("BOTTOMLEFT", TABLA_X - 8, 2); f.raya:SetWidth(2)
    f.nadie = UI.Texto(f.tabla, "GameFontDisable", 300); f.nadie:SetPoint("LEFT", TABLA_X + 4, 0); f.nadie:SetText(L["Nadie todavía"])
    f.celdas = {}
    f.botones = {}
    local defs = { { "si", L["Me apunto"] }, { "reserva", L["Reserva"] }, { "no", L["No voy"] } }
    for i, d in ipairs(defs) do
      local b = UI.Boton(f, d[2], 110, 22, function()
        local ok, err = FL.Inscribirse(f.evento, d[1])
        if not ok then FL.Msg(err) end
      end)
      b:SetPoint("LEFT", 8 + (i - 1) * 116, 0)
      b.estado = d[1]
      f.botones[i] = b
    end
    f.editar = UI.Boton(f, L["Cambiar"], 90, 22, function() editando = f.evento; FL.Refrescar() end, L["Carga la banda en el formulario de abajo para cambiar fecha, plazas o nota."])
    f.editar:SetPoint("BOTTOMRIGHT", -182, 8)
    -- la misma banda la semana que viene, sin rellenar el formulario otra vez
    f.repetir = UI.Boton(f, L["Repetir en 7 días"], 136, 22, function()
      local x
      for _, e in ipairs(FL.Eventos()) do if e.id == f.evento then x = e end end
      if not x then return end
      local cuando = (x.cuando or 0) + 7 * 86400
      for _, e in ipairs(FL.Eventos()) do
        if not e.cancelado and e.banda == x.banda and math.abs((e.cuando or 0) - cuando) < 3600 then
          FL.Nota(L["Esa banda ya está programada para la semana siguiente."], true)
          return
        end
      end
      local ok, err = FL.CrearEvento(x.banda, cuando, x.plazas, x.nota)
      if ok then FL.Nota((L["Banda creada: %s, %s. Lo ve toda la hermandad."]):format(x.banda, FL.DiaSemana(cuando) .. " " .. FL.Fecha(cuando))); eventoSel = ok.id; nuevaBanda = false; FL.Refrescar()
      else FL.Nota(err, true) end
    end, L["Crea la misma banda (mismas plazas y nota) el mismo día y a la misma hora de la semana siguiente."])
    f.repetir:SetPoint("BOTTOMRIGHT", -278, 8)
    f.cancelar = UI.Boton(f, L["Cancelar banda"], 164, 22, function()
      if type(f.confirmar) == "number" and GetTime() - f.confirmar < 5 then
        local ok, err = FL.CancelarEvento(f.evento); if not ok then FL.Msg(err) end; f.confirmar = nil
        f.cancelar:SetText(L["Cancelar banda"])
      else
        -- la confirmación va en el propio botón, no en el chat
        local marca = GetTime(); f.confirmar = marca
        f.cancelar:SetText(L["¿Seguro?"])
        C_Timer.After(5, function() if f.confirmar == marca then f.confirmar = nil; f.cancelar:SetText(L["Cancelar banda"]) end end)
      end
    end, L["Pide confirmación: hay que pulsar dos veces en 5 segundos. La banda queda en el historial como cancelada."])
    f.cancelar:SetPoint("BOTTOMRIGHT", -12, 8)
    f.copiar = UI.Boton(f, L["Copiar para Discord"], 164, 24, function() FL.CopiarParaDiscord() end, L["Copia las raids por jugar y sus apuntados para pegarlas en el comando /raid del Discord."])
    f.copiar:SetPoint("BOTTOMRIGHT", -12, 36); f.copiar:Destacar(true)
  end, function(f, d)
    f.evento = d.evento; f.bandaDatos = d.bandaDatos
    f.cab:SetShown(d.tipo == "cab"); f.cab.t:SetText(d.texto or "")
    f.t:SetShown(d.tipo == "texto"); f.t:SetText(d.texto or "")
    local grande = d.tipo == "banner" or d.tipo == "banda"
    f.retGrande:SetShown(false)
    local hay = grande and f.escena:Banda(d.texto) or false
    f.escena:SetShown(hay); f.velo:SetShown(hay); f.veloAb:SetShown(hay)
    f.titulo:SetShown(grande); f.sub:SetShown(grande)
    if grande then f.titulo:SetText(d.texto or ""); f.sub:SetText(d.sub or "") end
    f.programar:SetShown(d.tipo == "banda" and d.boton == true)
    f.bg:SetVertexColor(1, 1, 1, d.tipo == "banda" and 0.04 or 0)
    f.tabla:SetShown(d.tipo == "papel")
    if d.tipo == "papel" then PonerFilaPapel(f, d) end
    for _, b in ipairs(f.botones) do
      b:SetShown(d.tipo == "botones")
      if d.tipo == "botones" then
        local activo = d.mio == b.estado
        b:Destacar(activo)
        if b.estado == "si" then b:SetText(activo and L["Voy"] or ((d.huecos or 0) > 0 and L["Me apunto"] or L["Sin hueco: reserva"])) end
        if b.estado == "reserva" then b:SetText(L["Reserva"]) end
        if b.estado == "no" then b:SetText(L["No voy"]) end
      end
    end
    f.editar:SetShown(d.tipo == "banner" and d.oficial == true and not d.cerrada); f.cancelar:SetShown(d.tipo == "banner" and d.oficial == true and not d.cerrada)
    f.repetir:SetShown(d.tipo == "banner" and d.oficial == true); f.copiar:SetShown(d.tipo == "banner" and d.oficial == true)
  end)
  Ancla(v.detalle.s, CAL_LISTA + 20, -8, -30, 8, W - CAL_LISTA - 38)
  -- formulario de oficiales (abajo a la derecha): banda elegida con «Programar», calendario de mes y reloj
  local p = CreateFrame("Frame", nil, c); p:SetPoint("BOTTOMLEFT", CAL_LISTA + 20, 6); p:SetPoint("BOTTOMRIGHT", -8, 6); p:SetHeight(CAL_FORM)
  UI.Panel(p)
  v.form = p
  v.formCab = UI.Cabecera(p, L["Nueva banda en el calendario"]); v.formCab:SetPoint("TOPLEFT", 6, 0); v.formCab:SetPoint("TOPRIGHT", -6, 0); v.formCab:SetHeight(40)
  -- qué banda se programa: se cambia aquí mismo, sin salir del formulario
  v.formBandas = {}
  for i, b in ipairs(FL.BANDAS or {}) do
    v.formBandas[i] = UI.Chip(p, b.nombre, function() editando = nil; FL.CalendarioProgramar(b.nombre) end, L["Programar esta banda."])
    v.formBandas[i].banda = b
  end
  -- calendario de mes
  local CEL, DIAS_SEM = 26, { L["L"], L["M"], L["X"], L["J"], L["V"], L["S"], L["D"] }
  v.mesAnt = UI.Boton(p, "<", 22, 20, function() cal.mes = math.max(0, cal.mes - 1); PintarMes(v) end); v.mesAnt:SetPoint("TOPLEFT", 12, -50)
  v.mesSig = UI.Boton(p, ">", 22, 20, function() cal.mes = cal.mes + 1; PintarMes(v) end); v.mesSig:SetPoint("TOPLEFT", 12 + 7 * CEL - 24, -50)
  v.mesTxt = UI.Texto(p, "GameFontNormal", 7 * CEL - 48); v.mesTxt:SetPoint("TOPLEFT", 36, -53); v.mesTxt:SetJustifyH("CENTER")
  for i, d in ipairs(DIAS_SEM) do
    local t = UI.Texto(p, "GameFontDisableSmall", CEL); t:SetPoint("TOPLEFT", 12 + (i - 1) * CEL, -77); t:SetJustifyH("CENTER"); t:SetText(d)
  end
  v.celdas = {}
  for i = 1, 42 do
    local b = CreateFrame("Button", nil, p)
    b:SetSize(CEL - 2, 20)
    b:SetPoint("TOPLEFT", 12 + ((i - 1) % 7) * CEL, -94 - math.floor((i - 1) / 7) * 22)
    b.bg = UI.Fondo(b, 1, 1, 1, 0.05)
    b.t = UI.Texto(b, "GameFontHighlightSmall", CEL - 2); b.t:SetPoint("CENTER"); b.t:SetJustifyH("CENTER")
    b.sel = UI.Borde(b, 1, 0.42, 0.12, 1, 2)
    UI.Resalte(b)
    b:SetScript("OnClick", function(self) if self.ts then FL.CalendarioElegirDia(self.ts) end end)
    b.puesto, b.elegido, b.pasado, b.visible = false, nil, nil, nil   -- lo último pintado (PintarMes)
    v.celdas[i] = b
  end
  -- reloj: horas y minutos
  local X2 = 12 + 7 * CEL + 22
  local th = UI.Texto(p, "GameFontDisableSmall", 120); th:SetPoint("TOPLEFT", X2, -52); th:SetText(L["Hora (servidor)"])
  v.horaTxt = UI.Texto(p, "GameFontNormalHuge", 120); v.horaTxt:SetPoint("TOPLEFT", X2, -67)
  v.horas = {}
  for i, h in ipairs({ 16, 17, 18, 19, 20, 21, 22, 23 }) do
    local b = UI.Boton(p, ("%d h"):format(h), 44, 22, function() FL.CalendarioElegirHora(h, nil) end)
    b:SetPoint("TOPLEFT", X2 + ((i - 1) % 2) * 47, -104 - math.floor((i - 1) / 2) * 26)
    b.hora = h; v.horas[i] = b
  end
  v.minutos = {}
  for i, m in ipairs({ 0, 15, 30, 45 }) do
    local b = UI.Boton(p, (":%02d"):format(m), 44, 22, function() FL.CalendarioElegirHora(nil, m) end)
    b:SetPoint("TOPLEFT", X2 + 102 + ((i - 1) % 2) * 47, -104 - math.floor((i - 1) / 2) * 26)
    b.min = m; v.minutos[i] = b
  end
  -- resumen, nota y botones
  local X3 = X2 + 218
  for _, x in ipairs({ X2 - 12, X3 - 13 }) do   -- tres apartados: día, hora y lo que se va a crear
    local l = p:CreateTexture(nil, "ARTWORK"); l:SetTexture("Interface\\Buttons\\WHITE8X8"); l:SetVertexColor(UI.C.linea[1], UI.C.linea[2], UI.C.linea[3], 1)
    l:SetPoint("TOPLEFT", x, -50); l:SetPoint("BOTTOMLEFT", x, 12); l:SetWidth(1)
  end
  v.formRet = UI.Retrato(p, 46); v.formRet:SetPoint("TOPLEFT", X3, -52)
  v.formX = X3
  v.resumen = UI.Texto(p, "GameFontHighlight", 204); v.resumen:SetSpacing(3)
  local tn = UI.Texto(p, "GameFontDisableSmall", 100); tn:SetPoint("TOPLEFT", X3, -116); tn:SetText(L["Nota"])
  v.nota = UI.Caja(p, 204, L["Opcional: punto de reunión, requisitos, etc."]); v.nota:SetPoint("TOPLEFT", X3, -132); v.nota:Pista(L["Opcional"])
  v.falta = UI.Texto(p, "GameFontHighlightSmall", 204); v.falta:SetPoint("BOTTOMLEFT", X3, 46); v.falta:SetWordWrap(false)
  v.crear = UI.Boton(p, L["Crear"], 120, 24, function()
    if not cal.banda then FL.Nota(L["Elige la banda arriba."], true) return end
    if not cal.dia then FL.Nota(L["Elige el día en el calendario."], true) return end
    local f = date("*t", cal.dia)
    local cuando = time({ year = f.year, month = f.month, day = f.day, hour = cal.hora, min = cal.min, sec = 0 })
    local ok, err = FL.CrearEvento(cal.banda.nombre, cuando, cal.plazas or cal.banda.tam, v.nota:GetText(), editando)
    if not ok then FL.Nota(err, true) return end
    if editando then FL.Nota(L["Banda cambiada: lo ve toda la hermandad."]) else FL.Nota(L["Banda creada: lo ve toda la hermandad."]); eventoSel = ok.id end
    editando = nil; nuevaBanda = false; cal.dia = nil; cal.plazas = nil; v.nota:SetText("")
    FL.Refrescar()
  end, L["Lo ve toda la hermandad y puede apuntarse."])
  v.crear:SetPoint("BOTTOMLEFT", X3, 12)
  v.crear:Destacar(true)
  v.dejar = UI.Boton(p, L["Dejar"], 78, 24, function() editando = nil; nuevaBanda = false; cal.dia = nil; cal.plazas = nil; v.nota:SetText(""); FL.Refrescar() end, L["Cerrar sin guardar."])
  v.dejar:SetPoint("LEFT", v.crear, "RIGHT", 6, 0)

  function FL.CalendarioProgramar(nombre)
    for _, b in ipairs(FL.BANDAS or {}) do if b.nombre == nombre then cal.banda = b end end
    cal.plazas = nil
    if not editando then cal.mes = 0; nuevaBanda = true end
    FL.Refrescar()
  end
  -- Empezar una banda nueva: deja el formulario limpio y enseña a la derecha las bandas que se pueden programar.
  function FL.CalendarioNueva()
    nuevaBanda, editando = true, nil
    cal.banda, cal.dia, cal.plazas, cal.mes = nil, nil, nil, 0
    v.nota:SetText("")
    FL.Refrescar()
  end
  function FL.CalendarioElegirDia(ts) cal.dia = ts; PintarMes(v); PintarEleccion(v) end
  function FL.CalendarioElegirHora(h, m)
    if h then cal.hora = h end
    if m then cal.min = m end
    PintarEleccion(v)
  end
  function FL.CalendarioFormulario() return cal end
end, actualizar = function(v)
  local of = FL.EsOficial()
  local eventos = FL.EventosProximos(verPasadas)
  -- el formulario solo sale al programar o cambiar una banda: el resto del tiempo ese sitio es para la tabla de apuntados
  local conForm = of and (nuevaBanda or editando ~= nil or #eventos == 0)
  v.form:SetShown(conForm)
  v.detalle.s:SetPoint("BOTTOMRIGHT", -30, conForm and CAL_FORM + 12 or 8)
  v.nueva:SetShown(of and #eventos > 0); v.nueva:Destacar(nuevaBanda)
  v.lista.s:SetPoint("TOPLEFT", 8, (of and #eventos > 0) and -40 or -8)
  local hay = false
  for _, x in ipairs(eventos) do if x.id == eventoSel then hay = true end end
  if not hay then eventoSel = eventos[1] and eventos[1].id or nil end
  wipe(ordenRaids)
  local n, limite = 0, time() - 6 * 3600
  for _, x in ipairs(eventos) do      -- ya vienen por fecha
    if not x.cancelado and (x.cuando or 0) > limite then n = n + 1; ordenRaids[x.id] = n end
  end
  v.lista:Poner(eventos)
  local d = {}
  local x
  for _, e in ipairs(eventos) do if e.id == eventoSel then x = e end end
  if nuevaBanda and of then x = nil end
  if not x then
    d[#d + 1] = { tipo = "cab", texto = L["Calendario"], alto = 26 }
    d[#d + 1] = { tipo = "texto", texto = UI.Color("ffccd3db", of and (#eventos > 0 and L["Para programar otra banda, elige abajo cuál, el día y la hora, y pulsa «Crear». Las que ya hay no se tocan."]
      or L["No hay bandas programadas. Elige abajo cuál, el día y la hora, y pulsa «Crear»: toda la hermandad la verá y podrá apuntarse."])
      or L["No hay bandas programadas. Las crean los oficiales; cuando haya una, te sale aquí y en la portada."]), alto = 44 }
  else
    local mia = FL.MiInscripcion(x)
    d[#d + 1] = { tipo = "banner", texto = x.banda, retrato = RetratoBanda(x.banda), alto = 112, evento = x.id, oficial = of and not x.cancelado, cerrada = FL.EventoCerrado(x),
      sub = FL.DiaSemana(x.cuando) .. " " .. FL.Fecha(x.cuando) .. UI.Color("ffb4bdc9", (L["  ·  %d plazas"]):format(x.plazas or 0)) }
    local l = {}
    if x.cancelado then l[#l + 1] = UI.Color("ffff5555", L["Cancelada."])
    elseif FL.EventoCerrado(x) then l[#l + 1] = UI.Color("ffb4bdc9", L["Raid pasada: ya no admite cambios ni inscripciones."]) end
    l[#l + 1] = (L["|cffffffff%d|r de |cffffffff%d|r plazas cubiertas%s"]):format(#x.si, x.plazas, x.huecos > 0 and (L[" · quedan %d"]):format(x.huecos) or UI.Color("ffffc44d", L[" · completa: los nuevos van a reserva"]))
    if x.nota and x.nota ~= "" then l[#l + 1] = UI.Color("ffdfe4ea", x.nota) end
    l[#l + 1] = UI.Color("ffb4bdc9", (L["Creada por %s el %s"]):format(FL.Corto(x.creador), FL.Fecha(x.creado, true)))
    d[#d + 1] = { tipo = "texto", texto = table.concat(l, "\n"), alto = #l * 20 + 8 }
    if not x.cancelado and (x.cuando or 0) > time() - 6 * 3600 then
      d[#d + 1] = { tipo = "botones", evento = x.id, mio = mia and mia.estado, huecos = x.huecos, alto = 30 }
    end
    local plantilla = FL.PLANTILLA and FL.PLANTILLA[tostring(x.plazas or 0)]
    d[#d + 1] = { tipo = "cab", texto = (L["Van (%d)"]):format(#x.si), alto = 26 }
    for _, p in ipairs(FILAS_PAPEL) do
      local gente = {}
      for _, ins in ipairs(x.si) do if (FL.PapelEnRaid(ins.clave, x.plazas) or "dps") == p[1] then gente[#gente + 1] = ins end end
      d[#d + 1] = { tipo = "papel", papel = p[1], rotulo = p[2], color = p[3], gente = gente, quiere = plantilla and FL.Plantilla(plantilla[p[1]]) or nil, alto = AltoFilaPapel(#gente) }
    end
    if #x.reserva > 0 then d[#d + 1] = { tipo = "papel", papel = "reserva", rotulo = L["Reserva"], color = { 0.75, 0.78, 0.82 }, gente = x.reserva, conPapel = true, plazas = x.plazas, alto = AltoFilaPapel(#x.reserva) } end
    if #x.no > 0 then d[#d + 1] = { tipo = "papel", papel = "no", rotulo = L["No van"], color = { 0.80, 0.25, 0.22 }, gente = x.no, conPapel = true, plazas = x.plazas, alto = AltoFilaPapel(#x.no) } end
  end
  v.detalle:Poner(d)
  if of then
    local ed = editando and FL.EventoPorId(editando)
    if ed and v.formCargado ~= editando then
      v.formCargado = editando
      for _, b in ipairs(FL.BANDAS or {}) do if b.nombre == ed.banda then cal.banda = b end end
      local f = date("*t", ed.cuando)
      cal.dia = time({ year = f.year, month = f.month, day = f.day, hour = 12 })
      cal.hora, cal.min, cal.plazas = f.hour, f.min - f.min % 15, ed.plazas
      local hoy = date("*t", time())
      cal.mes = (f.year - hoy.year) * 12 + (f.month - hoy.month)
      v.nota:SetText(ed.nota or "")
    elseif not ed then
      v.formCargado = nil
    end
    v.formCab.t:SetText(ed and (L["Cambiar: "] .. FL.TextoEvento(ed)) or L["Nueva banda"])
    -- chips de banda a la derecha del título (al cambiar una banda no salen: la banda no se cambia)
    local xc = 16 + math.max(100, math.ceil(v.formCab.t:GetStringWidth() or 0) + 14)
    for _, ch in ipairs(v.formBandas) do
      ch:SetShown(not ed)
      ch:Activar(cal.banda == ch.banda)
      ch:ClearAllPoints(); ch:SetPoint("TOPLEFT", xc, -8); xc = xc + ch:GetWidth() + 6
    end
    local r = cal.banda and RetratoBanda(cal.banda.nombre)
    v.formRet:SetShown(r ~= nil); if r then v.formRet:Poner(r) end
    v.resumen:ClearAllPoints(); v.resumen:SetPoint("TOPLEFT", v.formX + (r and 56 or 0), -52); v.resumen:SetWidth(r and 148 or 204)
    v.crear:SetText(ed and L["Guardar"] or L["Crear"])
    v.dejar:SetShown(ed ~= nil or #eventos > 0)
    PintarMes(v); PintarEleccion(v)
  end
end }

-------------------------------------------------------------------------------
-- Vista: Reglas explicadas
-------------------------------------------------------------------------------
-- Una sola pantalla que se lee de un vistazo; los casos raros y la tabla de costes, detrás de «Ver detalle».
vistas.reglas = { construir = function(v, c)
  local R = CreateFrame("Frame", nil, c); R:SetAllPoints(c); v.resumen = R
  local util = ANCHO - 22   -- de borde a borde, para que lo centrado quede en el centro de la sección
  local function Titulo(y, texto)
    local t = UI.Cabecera(R, texto); t:SetPoint("TOPLEFT", 4, y); t:SetWidth(util + 12)
    t.t:ClearAllPoints(); t.t:SetPoint("CENTER", 0, 0)
    return t
  end
  local function Tarjeta(x, y, ancho, alto, tam)
    local b = CreateFrame("Frame", nil, R); b:SetSize(ancho, alto); b:SetPoint("TOPLEFT", x, y); UI.Panel(b)
    b.t = UI.Texto(b, "GameFontNormalLarge", ancho - 28); b.t:SetPoint("TOPLEFT", 14, -12); b.t:SetJustifyH("CENTER"); b.t:SetWordWrap(false)
    UI.LetraTitulo(b.t, tam or 16)
    return b
  end
  -- cifra grande y qué es
  local function Dato(b)
    local f = {}
    f.n = UI.Texto(b, "GameFontNormalLarge"); f.n:SetWordWrap(false)
    f.t = UI.Texto(b, "GameFontHighlight"); f.t:SetWordWrap(false)
    function f:Poner(n, t) self.n:SetText(UI.Color("ffff8a3c", n)); self.t:SetText(t) end
    return f
  end
  -- las tres líneas de una tarjeta forman un bloque centrado: los números acaban en el mismo eje y los textos empiezan en él
  local function Centrar(b)
    local n, t = 0, 0
    for _, f in ipairs(b.d) do n = math.max(n, f.n:GetStringWidth() or 0); t = math.max(t, f.t:GetStringWidth() or 0) end
    local eje = math.floor((b:GetWidth() - n - 10 - t) / 2 + n + 0.5)
    for i, f in ipairs(b.d) do
      local y = -44 - (i - 1) * 27
      f.n:ClearAllPoints(); f.n:SetPoint("TOPRIGHT", b, "TOPLEFT", eje, y)
      f.t:ClearAllPoints(); f.t:SetPoint("TOPLEFT", b, "TOPLEFT", eje + 10, y - 3)
    end
  end
  v.Centrar = Centrar
  Titulo(-2, L["Los puntos"])
  local a3 = math.floor((util - 20) / 3)
  v.cajas = {}
  for i, t in ipairs({ L["Vienes: ganas EP"], L["Te llevas algo: sumas GP"], L["Tu prioridad"] }) do
    local b = Tarjeta(10 + (i - 1) * (a3 + 10), -34, a3, 134)
    b.t:SetText(t); b.d = {}
    for n = 1, 3 do b.d[n] = Dato(b) end
    v.cajas[i] = b
  end
  Titulo(-178, L["Quién se lo lleva"])
  local a4 = math.floor((util - 30) / 4)
  v.orden = {}
  for i, t in ipairs({ { L["1. Tanque"], L["Solo en piezas de tanque."] }, { L["2. Principal"], L["La prioridad más alta."] },
    { L["3. Segunda"], L["Si nadie lo pide de Principal."] }, { L["¿Empate?"], L["A dados entre\nlos empatados."] } }) do
    local b = Tarjeta(10 + (i - 1) * (a4 + 10), -210, a4, 84)
    b.t:SetText(t[1])
    b.x = UI.Texto(b, "GameFontHighlight", a4 - 24); b.x:SetPoint("TOPLEFT", 12, -38); b.x:SetJustifyH("CENTER"); b.x:SetSpacing(2); b.x:SetText(t[2])
    v.orden[i] = b
  end
  v.dadosT = Titulo(-304, L["Bandas a dados y sin puntos"])
  v.dados = Tarjeta(10, -336, util, 72)
  v.dados.t:Hide()
  local a = math.floor(util / 3)
  for i, t in ipairs({ { "/roll 100", L["Principal"] }, { "/roll 99", L["Segunda: detrás de toda la Principal"] }, { L["¿Ya ganaste?"], L["Vas detrás de quien no lleva nada"] } }) do
    local n = UI.Texto(v.dados, "GameFontNormalLarge", a - 24); n:SetPoint("TOPLEFT", 12 + (i - 1) * a, -14); n:SetJustifyH("CENTER"); n:SetText(UI.Color("ffff8a3c", t[1])); n:SetWordWrap(false)
    local x = UI.Texto(v.dados, "GameFontHighlight", a - 24); x:SetPoint("TOPLEFT", 12 + (i - 1) * a, -40); x:SetJustifyH("CENTER"); x:SetText(t[2]); x:SetWordWrap(false)
  end
  v.verDetalle = UI.Boton(R, L["Ver detalle"], 130, 26, function() v.enDetalle = true; FL.Refrescar() end, L["Lo que cuesta cada ranura y los casos raros, por si hay dudas en un reparto."])

  -- detalle
  local D = CreateFrame("Frame", nil, c); D:SetAllPoints(c); D:Hide(); v.detalle = D
  v.menos = UI.Boton(D, L["< Volver"], 100, 24, function() v.enDetalle = false; FL.Refrescar() end); v.menos:SetPoint("TOPLEFT", 10, -4)
  v.s = UI.Desplazable(D, "OathboundReglas"); Ancla(v.s, 10, -38, -30, 8, W - 30)
  v.texto = UI.Texto(v.s.contenido, "GameFontHighlight", W - 50); v.texto:SetPoint("TOPLEFT", 6, -2); v.texto:SetSpacing(5)
  v.tabla = CreateFrame("Frame", nil, v.s.contenido)
  v.tabla:SetPoint("TOPLEFT", v.texto, "BOTTOMLEFT", 0, -8); v.tabla:SetSize(W - 60, 10)
  v.filas = {}
end, actualizar = function(v)
  local r, c = FL.Reglas(), FL.Calcular()
  local N = FL.Num
  local dados = FL.AlgunaADados()
  -- nivel de los ejemplos: el de un pecho épico real de las bandas que van por puntos, si el juego ya lo tiene cargado
  local NIVEL = nil
  local intentos = 0   -- como mucho se piden 3 objetos al juego
  for _, b in ipairs(FL.BANDAS or {}) do
    for _, j in ipairs(FL.BandaSinPuntos(b.nombre) and {} or b.jefes) do
      for _, o in ipairs(j.objetos) do
        if not NIVEL and intentos < 3 and o[4] == 4 and (o[3] or ""):find("^Chest") then
          intentos = intentos + 1
          local info = FL.InfoObjeto(o[1])
          if info and (info.ilvl or 0) > 0 then NIVEL = info.ilvl end
        end
      end
    end
  end
  NIVEL = NIVEL or 66
  local function Coste(ranura, segunda) return N(FL.CosteGP(NIVEL, ranura, segunda)) end
  v.resumen:SetShown(not v.enDetalle); v.detalle:SetShown(v.enDetalle and true or false)
  local d = v.cajas[1].d
  d[1]:Poner("+" .. N(r.epJefe), L["por cada jefe muerto"])
  d[2]:Poner("+" .. N(r.epPuntual), L["por llegar a la hora"])
  local pctRes = tonumber(r.epReserva) or 0
  if pctRes > 0 then d[3]:Poner(N(pctRes) .. " %", L["en reserva y conectado"])
  else d[3]:Poner(N(FL.RESERVA_PCT or 10) .. " %", L["en reserva; lo da un administrador"]) end
  d = v.cajas[2].d
  d[1]:Poner("+" .. Coste("INVTYPE_CHEST"), L["un pecho"])
  d[2]:Poner("+" .. Coste("INVTYPE_FINGER"), L["un anillo"])
  d[3]:Poner(N(r.os) .. " %", L["si es para Segunda"])
  d = v.cajas[3].d
  d[1]:Poner("EP/GP", L["cuanto más alta, antes eliges"])
  d[2]:Poner("-" .. N(r.decay) .. " %", L["a todo, cada miércoles"])
  if (c.topeEP or 0) > 0 then d[3]:Poner(N(c.topeEP), L["EP como mucho"]) else d[3]:Poner(N(r.baseGP), L["GP al empezar"]) end
  for _, b in ipairs(v.cajas) do v.Centrar(b) end
  v.dados:SetShown(dados); v.dadosT:SetShown(dados)
  v.verDetalle:ClearAllPoints(); v.verDetalle:SetPoint("TOP", v.resumen, "TOP", 0, dados and -424 or -310)
  if not v.enDetalle then return end

  local G = function(t) return "|cffff8a3c" .. t .. "|r" end
  local l = {
    G(L["Puntos"]),
    (c.topeEP or 0) > 0 and (L["· Tope de %s EP: lo que gana en %s semanas quien viene a todo."]):format(N(c.topeEP), N(r.topeSemanas or 0)) or L["· Sin tope de EP."],
    (L["· Todos empiezan con %s GP. Con menos de %s EP vas detrás."]):format(N(r.baseGP), N(r.minEP)),
    (L["· Cada miércoles a las %s, los EP y los GP bajan un %s %%."]):format(date("%H:%M", FL.ProximoReinicio()), N(r.decay)),
    pctRes > 0 and (L["· Reserva (%s %% del EP): apuntado en «Reserva», o con «Voy» sin hueco, y conectado. Quien descansa entra el primero en la siguiente raid."]):format(N(pctRes))
      or (L["· Reserva: un %s %% del EP de esa noche, que da un administrador a mano. Quien descansa entra el primero en la siguiente raid."]):format(N(FL.RESERVA_PCT or 10)),
    L["· Asistencia: solo es falta poner «Voy» y no aparecer cuando había plazas libres."],
    "",
    G(L["Reparto"]),
    L["· Lo que marcas en tu lista ya cuenta como respuesta."],
    L["· Hay empate si la prioridad es igual con dos decimales."],
    L["· Un empate se decide a dados: no cuentan la plaza fija ni los objetos recibidos."],
    L["· En Segunda, los tanques no tienen preferencia."],
    L["· Lo que nadie pide se desencanta o va al banco, y no suma GP a nadie."],
    L["· Cada entrega queda en el Historial con su motivo."],
  }
  if dados then l[#l + 1] = L["· En las bandas a dados tira quien quiera, con o sin addon. Si empatan, repiten."] end
  l[#l + 1] = ""
  l[#l + 1] = G((L["GP por ranura, a nivel de objeto %d"]):format(NIVEL))
  v.texto:SetText(table.concat(l, "\n"))
  -- una fila por grupo de ranuras, con barra proporcional al coste
  local GRUPOS = {
    { L["Armas a dos manos"], "INVTYPE_2HWEAPON" }, { L["Armas a una mano"], "INVTYPE_WEAPON" }, { L["Abalorios"], "INVTYPE_TRINKET" },
    { L["Cabeza, pecho, piernas y a distancia"], "INVTYPE_HEAD" }, { L["Hombros, manos, cintura y pies"], "INVTYPE_SHOULDER" },
    { L["Cuello, capa, muñecas y anillos"], "INVTYPE_NECK" }, { L["Escudos, mano izquierda, reliquias y arrojadizas"], "INVTYPE_SHIELD" },
  }
  for i, g in ipairs(GRUPOS) do
    local f = v.filas[i]
    if not f then
      f = CreateFrame("Frame", nil, v.tabla); f:SetHeight(20); f:SetPoint("TOPLEFT", 0, -(i - 1) * 21); f:SetPoint("TOPRIGHT", 0, -(i - 1) * 21)
      f.bg = UI.Fondo(f, 1, 1, 1, i % 2 == 0 and 0.05 or 0.02)
      f.nombre = UI.Texto(f, "GameFontHighlightSmall", 300); f.nombre:SetPoint("LEFT", 8, 0); f.nombre:SetWordWrap(false)
      f.barraFondo = f:CreateTexture(nil, "ARTWORK"); f.barraFondo:SetTexture("Interface\\Buttons\\WHITE8X8"); f.barraFondo:SetVertexColor(0, 0, 0, 0.4)
      f.barraFondo:SetPoint("LEFT", 316, 0); f.barraFondo:SetSize(200, 12)
      f.barra = f:CreateTexture(nil, "OVERLAY"); f.barra:SetTexture("Interface\\Buttons\\WHITE8X8"); f.barra:SetVertexColor(1, 0.42, 0.12, 1)
      f.barra:SetPoint("LEFT", f.barraFondo, "LEFT", 0, 0); f.barra:SetHeight(12)
      f.coste = UI.Texto(f, "GameFontHighlight", 300); f.coste:SetPoint("LEFT", 532, 0); f.coste:SetWordWrap(false)
      v.filas[i] = f
    end
    f.nombre:SetText(g[1])
    f.barra:SetWidth(math.max(2, 100 * (FL.RANURA[g[2]] or 1)))
    f.coste:SetText(Coste(g[2]) .. " GP" .. UI.Color("ffb4bdc9", " · " .. (L["Segunda %s"]):format(Coste(g[2], true))))
  end
  v.tabla:SetHeight(#GRUPOS * 21)
  v.s.contenido:SetHeight((v.texto:GetStringHeight() or 300) + v.tabla:GetHeight() + 20)
end }

-------------------------------------------------------------------------------
-- Vista: Oficial
-------------------------------------------------------------------------------
local ofi = { tipo = "ep", motivo = "puntos", sel = {}, orden = {} }
local function Banda()
  local nombre, tipo = FL.Instancia()
  if tipo == "raid" or tipo == "party" then return nombre end
end
local function UltimoJefe()
  local u = FL.ultimoJefe
  if u and GetTime() - u.cuando < 1200 then return u.nombre end
end

local avisoDoble = {}
local function EPaBanda(v, cantidad, texto, jefe, banda)
  local p = FL.MiembrosBanda()
  if FL.BandaSinPuntos(banda or Banda()) then
    FL.Nota(L["Esta banda va a dados y sin puntos: aquí no se da EP. Si aun así quieres dárselo a alguien, hazlo a mano más abajo."], true)
    return
  end
  -- si ese jefe ya tiene su EP (lo dio el addon solo u otro oficial), avisa y pide un segundo clic
  local ya = jefe and FL.YaApuntadoJefe and FL.YaApuntadoJefe(jefe)
  if ya and not (avisoDoble[jefe] and GetTime() - avisoDoble[jefe] < 10) then
    avisoDoble[jefe] = GetTime()
    FL.Nota((L["Ojo: %s ya apuntó EP por %s hace %s. Pulsa otra vez si de verdad quieres darlo dos veces."]):format(FL.Corto(ya.a), jefe, FL.Hace(ya.t)), true)
    return
  end
  if jefe then avisoDoble[jefe] = nil end
  local e, err = FL.Apuntar({ k = "ep", p = p, v = cantidad, m = texto, b = banda or Banda(), j = jefe })
  if e then FL.Msg((L["%s EP a %d jugadores: %s"]):format(FL.Num(cantidad), #p, texto)) else FL.Msg(err) end
end

-- Selector de jefe con el ratón (bandas y jefes con retrato): fn(nombreJefe, nombreBanda).
local selJefe
function FL.AbrirSelectorJefe(fn)
  if not selJefe then
    selJefe = UI.Dialogo("OathboundSelectorJefe", 580, 100, L["¿Qué jefe?"])
    selJefe:SetFrameStrata("DIALOG")
    selJefe.cabs, selJefe.bts = {}, {}
    selJefe.cerrar = UI.Boton(selJefe, L["Cerrar"], 90, 22, function() selJefe:Hide() end)
    selJefe.cerrar:SetPoint("BOTTOMRIGHT", -12, 8)
  end
  selJefe.fn = fn
  local y, nc, nb = -30, 0, 0
  local COL, AN, AL = 3, 180, 26
  for _, b in ipairs(FL.BANDAS or {}) do
    nc = nc + 1
    local cab = selJefe.cabs[nc]
    if not cab then cab = UI.Texto(selJefe, "GameFontNormal", 540); selJefe.cabs[nc] = cab end
    cab:ClearAllPoints(); cab:SetPoint("TOPLEFT", 14, y); cab:SetText(b.nombre .. UI.Color("ffb4bdc9", " (" .. b.tam .. ")")); cab:Show()
    y = y - 20
    local col = 0
    for _, j in ipairs(b.jefes) do
      nb = nb + 1
      local bt = selJefe.bts[nb]
      if not bt then
        bt = UI.Boton(selJefe, "", AN, AL - 2, function(self) selJefe:Hide(); if selJefe.fn then selJefe.fn(self.jefe, self.banda) end end)
        bt.retrato = UI.Retrato(bt, 20); bt.retrato:SetPoint("LEFT", 3, 0)
        selJefe.bts[nb] = bt
      end
      bt.jefe, bt.banda = j.nombre, b.nombre
      bt:SetText(j.nombre); bt:ClearAllPoints(); bt:SetPoint("TOPLEFT", 14 + col * (AN + 4), y)
      bt.retrato:SetShown(j.retrato ~= nil); if j.retrato then bt.retrato:Poner(j.retrato) end
      bt:Show()
      col = col + 1
      if col >= COL then col = 0; y = y - AL end
    end
    if col > 0 then y = y - AL end
    y = y - 6
  end
  for i = nc + 1, #selJefe.cabs do selJefe.cabs[i]:Hide() end
  for i = nb + 1, #selJefe.bts do selJefe.bts[i]:Hide() end
  selJefe:SetHeight(-y + 40)
  selJefe:ClearAllPoints(); selJefe:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  selJefe:Show()
end

-- A quién se puede apuntar: la banda si estoy en una; si no, los de la hermandad conectados.
local function ListaOficial()
  local l, origen = {}, "banda"
  if IsInRaid() or (IsInGroup and IsInGroup()) then
    l = FL.MiembrosBanda()
  else
    origen = "hermandad"
    for clave, m in pairs(FL.roster or {}) do if m.conectado then l[#l + 1] = clave end end
    table.sort(l)
  end
  return l, origen
end
local function Seleccionados()
  local p = {}
  for _, clave in ipairs(ofi.orden) do if ofi.sel[clave] then p[#p + 1] = clave end end
  return p
end
function FL.OficialTipo(t) ofi.tipo = t; FL.Refrescar() end
function FL.OficialSeleccionar(clave, solo)
  if solo then wipe(ofi.sel) end
  if clave then ofi.sel[clave] = not ofi.sel[clave] or nil; if solo then ofi.sel[clave] = true end end
  FL.Refrescar()
end

vistas.oficial = { construir = function(v, c)
  FL.vistaOficial = v
  local r = function() return FL.Reglas() end
  -- acciones rápidas
  local q = CreateFrame("Frame", nil, c); q:SetPoint("TOPLEFT", 8, -8); q:SetPoint("TOPRIGHT", -8, -8); q:SetHeight(64)
  UI.Panel(q)
  local cq = UI.Cabecera(q, L["Rápido: toda la banda"]); cq:SetPoint("TOPLEFT", 4, -4); cq:SetPoint("TOPRIGHT", -4, -4)
  UI.Boton(q, L["Jefe muerto: EP a la banda"], 200, 24, function()
    local u = UltimoJefe()
    if u then EPaBanda(v, r().epJefe, L["Jefe muerto: "] .. u, u)
    else FL.AbrirSelectorJefe(function(jefe, banda) EPaBanda(v, r().epJefe, L["Jefe muerto: "] .. jefe, jefe, banda) end) end
  end, L["Da el EP por jefe a todos los que están en la banda. Si el addon no ha visto morir un jefe hace poco, lo eliges con el ratón."]):SetPoint("TOPLEFT", 10, -32)
  UI.Boton(q, L["Puntualidad: EP a la banda"], 200, 24, function() EPaBanda(v, r().epPuntual, L["Puntualidad al inicio"]) end,
    L["Da el EP de puntualidad a todos los que están en la banda."]):SetPoint("TOPLEFT", 214, -32)
  UI.Boton(q, L["Abrir reparto"], 140, 24, function() FL.AbrirReparto() end, L["Abre la ventana de reparto con el cadáver abierto o vacía para añadir objetos a mano."]):SetPoint("TOPLEFT", 418, -32)
  v.panRapido = q
  v.pruebaBtn = UI.Boton(q, L["Modo de prueba"], 140, 24, function() FL.PonerModoPrueba(not FL.modoPrueba); FL.Refrescar() end,
    L["Practica un reparto completo (EP, objetos, anulaciones) sobre una copia del libro, sin tocar el de la hermandad ni mandar nada a nadie."])
  v.pruebaBtn:SetPoint("TOPLEFT", 562, -32)
  v.pruebaBorrar = UI.Boton(q, L["Reiniciar prueba"], 120, 24, function() FL.BorrarPrueba(); FL.Nota(L["Libro de prueba reiniciado: vuelve a ser una copia del real."]) end,
    L["El libro de prueba vuelve a ser una copia del real."])
  v.pruebaBorrar:SetPoint("TOPLEFT", 706, -32)

  -- panel izquierdo: la gente (se eligen con el ratón)
  local pb = CreateFrame("Frame", nil, c); pb:SetPoint("TOPLEFT", 8, -80); pb:SetPoint("BOTTOMLEFT", 8, 8); pb:SetWidth(276)
  UI.Panel(pb)
  v.panGente = pb
  v.genteCab = UI.Cabecera(pb, L["Banda"]); v.genteCab:SetPoint("TOPLEFT", 4, -4); v.genteCab:SetPoint("TOPRIGHT", -4, -4)
  UI.Boton(pb, L["Todos"], 76, 20, function() for _, k in ipairs(ofi.orden) do ofi.sel[k] = true end FL.Refrescar() end):SetPoint("TOPLEFT", 10, -30)
  UI.Boton(pb, L["Ninguno"], 76, 20, function() wipe(ofi.sel); FL.Refrescar() end):SetPoint("TOPLEFT", 90, -30)
  UI.Boton(pb, L["Objetivo"], 76, 20, function()
    local k = FL.ClaveUnidad("target")
    if k then FL.OficialSeleccionar(k, true) else FL.Nota(L["Selecciona a un jugador."], true) end
  end, L["Elige solo al jugador que tienes seleccionado en el juego."]):SetPoint("TOPLEFT", 170, -30)
  v.gente = Lista(pb, "OathboundOfiGente", 24, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.marca = UI.Texto(f, "GameFontNormal", 18); f.marca:SetPoint("LEFT", 6, 0)
    f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(16, 16); f.clase:SetPoint("LEFT", 26, 0)
    f.nombre = UI.Texto(f, "GameFontHighlightSmall", 130); f.nombre:SetPoint("LEFT", 46, 0); f.nombre:SetWordWrap(false)
    f.pr = UI.Texto(f, "GameFontDisableSmall", 60); f.pr:SetPoint("RIGHT", -6, 0); f.pr:SetJustifyH("RIGHT")
    f:SetScript("OnClick", function(self, boton)
      if boton == "RightButton" then FL.VerFicha(self.clave) else FL.OficialSeleccionar(self.clave) end
    end)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  end, function(f, d)
    f.clave = d.clave
    local sel = ofi.sel[d.clave] == true
    f.marca:SetText(sel and UI.Tex("ok", 16) or UI.Tex("espera", 16))
    UI.PonerIconoClase(f.clase, FL.ClaseDe(d.clave))
    f.nombre:SetText(FL.Color(d.clave))
    f.pr:SetText(d.pr and ("PR " .. FL.Num(d.pr, 2)) or "")
    UI.PintarFila(f.bg, sel, 0.03)
  end)
  Ancla(v.gente.s, 6, -56, -28, 28, 236)
  v.genteNota = UI.Texto(pb, "GameFontDisableSmall", 250); v.genteNota:SetPoint("BOTTOMLEFT", 10, 8)
  v.genteNota:SetText(L["Clic: elegir o quitar · clic derecho: ficha"])

  -- panel central: qué apuntar a los elegidos
  local fo = CreateFrame("Frame", nil, c); fo:SetPoint("TOPLEFT", 292, -80); fo:SetPoint("BOTTOMLEFT", 292, 8); fo:SetWidth(W - 292 - 262)
  UI.Panel(fo)
  v.apCab = UI.Cabecera(fo, L["Apuntar"]); v.apCab:SetPoint("TOPLEFT", 4, -4); v.apCab:SetPoint("TOPRIGHT", -4, -4)
  v.para = UI.Texto(fo, "GameFontHighlightSmall", 320); v.para:SetPoint("TOPLEFT", 12, -30); v.para:SetWordWrap(false)
  local function Et(t, x, y) local e = UI.Texto(fo, "GameFontNormalSmall"); e:SetPoint("TOPLEFT", x, y); e:SetText(t); return e end
  v.tipos = {}
  for i, t in ipairs({ { "ep", L["Dar EP"] }, { "obj", L["Entregar objeto"] }, { "gp", L["Ajustar GP"] } }) do
    local b = UI.Boton(fo, t[2], 104, 22, function() ofi.tipo = t[1]; FL.Refrescar() end)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 108, -48)
    v.tipos[t[1]] = b
  end
  -- objeto
  v.etObj = Et(L["Objeto (mayús+clic en su enlace del chat o de las bolsas)"], 12, -80)
  v.obj = UI.Caja(fo, 320); v.obj:SetPoint("TOPLEFT", 12, -97)
  v.obj:SetScript("OnTextChanged", function() FL.Refrescar() end)
  v.etMotivo = Et(L["Motivo de la entrega"], 12, -124)
  v.motivos = {}
  local todos = {}
  for _, m in ipairs(FL.MOTIVOS) do todos[#todos + 1] = m end
  todos[#todos + 1] = FL.MOTIVO_OTRO
  for i, m in ipairs(todos) do
    local b = UI.Boton(fo, m.nombre, 160, 22, function() ofi.motivo = m.clave; FL.Refrescar() end, m.texto)
    b:SetPoint("TOPLEFT", 12 + ((i - 1) % 2) * 164, -142 - math.floor((i - 1) / 2) * 26)
    v.motivos[m.clave] = b
  end
  -- EP rápido
  v.etRapido = Et(L["Cuánto"], 12, -80)
  v.epJefe = UI.Boton(fo, "", 150, 22, function()
    FL.AbrirSelectorJefe(function(jefe, banda)
      ofi.jefe = { jefe = jefe, banda = banda }
      v.cant:SetText(tostring(r().epJefe)); v.mot:SetText(L["Jefe muerto: "] .. jefe)
      FL.Refrescar()
    end)
  end, L["Elige el jefe con el ratón: el apunte lleva el jefe y la banda."])
  v.epJefe:SetPoint("TOPLEFT", 12, -97)
  v.epPuntual = UI.Boton(fo, "", 150, 22, function() ofi.jefe = nil; v.cant:SetText(tostring(r().epPuntual)); v.mot:SetText(L["Puntualidad al inicio"]); FL.Refrescar() end)
  v.epPuntual:SetPoint("TOPLEFT", 166, -97)
  v.jefeTxt = UI.Texto(fo, "GameFontHighlightSmall", 320); v.jefeTxt:SetPoint("TOPLEFT", 12, -124); v.jefeTxt:SetWordWrap(false)
  -- cantidad y motivo escrito (para todo)
  v.filaC = CreateFrame("Frame", nil, fo); v.filaC:SetSize(330, 60)
  local etC = UI.Texto(v.filaC, "GameFontNormalSmall"); etC:SetPoint("TOPLEFT", 0, 0); etC:SetText(L["Cantidad"])
  v.cant = UI.Caja(v.filaC, 70, L["Se calcula sola para objetos; puedes cambiarla"]); v.cant:SetPoint("TOPLEFT", 0, -17)
  local etM = UI.Texto(v.filaC, "GameFontNormalSmall"); etM:SetPoint("TOPLEFT", 78, 0); etM:SetText(L["Motivo escrito (lo ve toda la hermandad)"])
  v.mot = UI.Caja(v.filaC, 236); v.mot:SetPoint("TOPLEFT", 78, -17)
  v.coste = UI.Texto(fo, "GameFontHighlightSmall", 330); v.coste:SetPoint("BOTTOMLEFT", 12, 46)
  v.apuntar = UI.Boton(fo, L["Apuntar"], 200, 28, function()
    local p = Seleccionados()
    if #p == 0 then FL.Nota(L["Elige a quién en la lista de la izquierda."], true) return end
    local campos = { p = p, b = ofi.jefe and ofi.jefe.banda or Banda(), j = ofi.jefe and ofi.jefe.jefe or UltimoJefe() }
    if ofi.tipo == "obj" then
      local info = FL.InfoObjeto(v.obj:GetText())
      if not info then FL.Nota(L["Falta el objeto."], true) return end
      if #p ~= 1 then FL.Nota(L["Un objeto va a un solo jugador: deja solo uno elegido."], true) return end
      local m = FL.MOTIVO[ofi.motivo]
      campos.k, campos.i, campos.l, campos.s, campos.r = "gp", info.id, info.ilvl, info.ranura, ofi.motivo
      campos.o = ofi.motivo == "segunda" and "os" or "ms"
      campos.v = FL.LeerNum(v.cant:GetText()) or FL.CostePorMotivo(info, ofi.motivo)
      local escrito = v.mot:GetText() or ""
      campos.m = escrito:gsub("%s", "") ~= "" and (ofi.motivo == "otro" and escrito or (m.nombre .. ": " .. escrito)) or m.nombre
      if ofi.motivo == "otro" and escrito:gsub("%s", "") == "" then FL.Nota(L["Con «Otro motivo» hay que escribirlo."], true) return end
    else
      campos.k = ofi.tipo
      campos.v = FL.LeerNum(v.cant:GetText())
      campos.m = v.mot:GetText()
      if not campos.m or campos.m:gsub("%s", "") == "" then FL.Nota(L["Escribe el motivo: queda en el historial."], true) return end
    end
    if not campos.v then FL.Nota(L["Falta la cantidad (o el juego aún no ha cargado el objeto)."], true) return end
    local e, err = FL.Apuntar(campos)
    if not e then FL.Msg(err) return end
    FL.Nota((L["Apuntado a %d: %s"]):format(#p, campos.m or ""))
    v.obj:SetText(""); v.cant:SetText(""); v.mot:SetText(""); ofi.jefe = nil
    if ofi.tipo == "obj" then wipe(ofi.sel) end
    FL.Refrescar()
  end, L["Lo guarda en el libro y lo manda a la hermandad."])
  v.apuntar:SetPoint("BOTTOMRIGHT", -12, 12); v.apuntar:Destacar(true)

  -- panel derecho: tanques con prioridad (se aplican a los elegidos)
  local t = CreateFrame("Frame", nil, c); t:SetPoint("TOPLEFT", W - 254, -80); t:SetPoint("BOTTOMRIGHT", -8, 8)
  UI.Panel(t)
  local ct = UI.Cabecera(t, L["Tanques con prioridad"]); ct:SetPoint("TOPLEFT", 4, -4); ct:SetPoint("TOPRIGHT", -4, -4)
  v.panTanques = t
  v.tanques = UI.Texto(t, "GameFontHighlightSmall", 226); v.tanques:SetPoint("TOPLEFT", 12, -32); v.tanques:SetSpacing(3)
  local function PonerTanque(z)
    local p = Seleccionados()
    if #p == 0 then FL.Nota(L["Elige a quién en la lista de la izquierda."], true) return end
    local e, err = FL.Apuntar({ k = "rol", p = p, z = z, m = L["Tanques"] })
    if not e then FL.Msg(err) else FL.Refrescar() end
  end
  v.tqNota = UI.Texto(t, "GameFontDisableSmall", 226); v.tqNota:SetPoint("TOPLEFT", 12, -110)
  v.tqNota:SetText(L["Los elegidos a la izquierda pasan a:"])
  UI.Boton(t, L["Tanque principal"], 226, 22, function() PonerTanque("mt") end):SetPoint("TOPLEFT", 12, -126)
  UI.Boton(t, L["Tanque secundario"], 226, 22, function() PonerTanque("ot") end):SetPoint("TOPLEFT", 12, -152)
  UI.Boton(t, L["Quitar de tanques"], 226, 22, function() PonerTanque("notanque") end):SetPoint("TOPLEFT", 12, -178)
  local ayuda = UI.Texto(t, "GameFontDisableSmall", 226); ayuda:SetPoint("TOPLEFT", 12, -212)
  ayuda:SetText(L["Los tanques van primero solo en piezas de tanque (escudos, objetos con defensa, esquiva, parada o bloqueo), y solo si las piden para su especialización principal."])
end, actualizar = function(v)
  if v.pruebaBtn then v.pruebaBtn:SetText(FL.modoPrueba and L["Salir de la prueba"] or L["Modo de prueba"]) end
  if v.pruebaBorrar then v.pruebaBorrar:SetShown(FL.modoPrueba and true or false) end   -- solo tiene sentido dentro de la prueba
  -- gente
  local lista, origen = ListaOficial()
  local c = FL.Calcular()
  ofi.orden = lista
  local presentes = {}
  local datos = {}
  for _, k in ipairs(lista) do presentes[k] = true; datos[#datos + 1] = { clave = k, pr = FL.Jugador(k).pr } end
  for k in pairs(ofi.sel) do if not presentes[k] then ofi.sel[k] = nil end end
  v.gente:Poner(datos)
  v.genteCab.t:SetText((origen == "banda" and L["Banda"] or L["Hermandad conectada"]) .. UI.Color("ffb4bdc9", " (" .. #lista .. ")"))
  local p = Seleccionados()
  local nombres = {}
  for i = 1, math.min(3, #p) do nombres[#nombres + 1] = FL.Color(p[i]) end
  v.para:SetText(#p == 0 and UI.Color("ffff7f50", L["Nadie elegido: pulsa en la lista de la izquierda."])
    or (L["Para: "] .. table.concat(nombres, ", ") .. (#p > 3 and UI.Color("ffb4bdc9", (L[" y %d más"]):format(#p - 3)) or "")))
  -- tipo
  local obj = ofi.tipo == "obj"
  for k, b in pairs(v.tipos) do b:Destacar(k == ofi.tipo) end
  v.etObj:SetShown(obj); v.obj:SetShown(obj); v.etMotivo:SetShown(obj)
  for k, b in pairs(v.motivos) do b:SetShown(obj); b:Destacar(k == ofi.motivo) end
  local ep = ofi.tipo == "ep"
  v.etRapido:SetShown(ep); v.epJefe:SetShown(ep); v.epPuntual:SetShown(ep)
  v.jefeTxt:SetShown(ep)
  local u = UltimoJefe()
  v.jefeTxt:SetText(ofi.jefe and (L["Jefe: "] .. UI.Color("ffdfe4ea", ofi.jefe.jefe) .. UI.Color("ffc0c8d2", " · " .. ofi.jefe.banda)) or (u and (L["Jefe: "] .. UI.Color("ffdfe4ea", u) .. UI.Color("ffc0c8d2", L[" (visto morir hace poco)"])) or UI.Color("ffb4bdc9", L["Sin jefe: pulsa «Jefe muerto» para elegirlo."])))
  local rg = FL.Reglas()
  v.epJefe:SetText((L["Jefe muerto (%s EP)"]):format(FL.Num(rg.epJefe))); v.epPuntual:SetText((L["Puntualidad (%s EP)"]):format(FL.Num(rg.epPuntual)))
  v.filaC:ClearAllPoints(); v.filaC:SetPoint("TOPLEFT", 12, obj and -222 or (ep and -140 or -80))
  local info = obj and FL.InfoObjeto(v.obj:GetText())
  if info then
    local cst = FL.CostePorMotivo(info, ofi.motivo)
    v.coste:SetText((L["%s · nivel %s · %s · coste %s GP"]):format(UI.NombreObjeto(info.id), info.ilvl or "?", FL.MOTIVO[ofi.motivo].nombre, cst and FL.Num(cst) or "?"))
  else
    v.coste:SetText(obj and L["Pon el objeto: el coste se calcula solo según el motivo."] or L["Cantidad positiva para sumar, negativa para restar."])
  end
  v.apuntar:SetText(obj and (#p == 1 and (L["Entregar a %s"]):format(FL.Corto(p[1])) or L["Entregar objeto"])
    or ep and (L["Dar EP a %d"]):format(#p) or (L["Ajustar GP a %d"]):format(#p))
  v.apuntar:SetEnabled(#p > 0 and (not obj or #p == 1))
  -- tanques
  local l = {}
  for clave, z in pairs(c.tanques) do l[#l + 1] = (z == "mt" and L["Principal: "] or L["Secundario: "]) .. FL.Color(clave) end
  table.sort(l)
  v.tanques:SetText(#l > 0 and table.concat(l, "\n") or UI.Color("ffb4bdc9", L["No hay tanques nombrados."]))
end }

-------------------------------------------------------------------------------
-- Vista: Administración (rendimiento, roles, reglas, addon)
-------------------------------------------------------------------------------
local adm = { sub = "reglas" }
vistas.admin = { construir = function(v, c)
  v.subs = {}
  for i, s in ipairs({ { "reglas", L["Reglas"] }, { "roles", L["Roles"] }, { "addon", L["Quién tiene el addon"] }, { "rota", L["Rotación (prueba)"] }, { "reserva", L["Reserva"] } }) do
    local b = UI.Chip(c, s[2], function() adm.sub = s[1]; FL.Refrescar() end)
    v.subs[s[1]] = b; v.ordenSubs = v.ordenSubs or {}; v.ordenSubs[i] = b
  end
  -- roles
  v.roles = CreateFrame("Frame", nil, c); v.roles:SetPoint("TOPLEFT", 0, -32); v.roles:SetPoint("BOTTOMRIGHT")
  v.listaRoles = Lista(v.roles, "OathboundAdmRoles", 26, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(20, 20); f.clase:SetPoint("LEFT", 4, 0)
    f.nombre = UI.Texto(f, "GameFontHighlight", 170); f.nombre:SetPoint("LEFT", 30, 0)
    f.rango = UI.Texto(f, "GameFontDisableSmall", 120); f.rango:SetPoint("LEFT", 204, 0)
    f.rol = UI.Insignia(f); f.rol:SetPoint("LEFT", 330, 0)
    f.b = {}
    for i, z in ipairs({ { "admin", L["Admin"] }, { "oficial", L["Oficial"] }, { "miembro", L["Miembro"] } }) do
      f.b[i] = UI.Boton(f, z[2], 80, 20, function()
        local e, err = FL.Apuntar({ k = "rol", p = { f.clave }, z = z[1], m = L["Rol"] })
        if not e then FL.Msg(err) end
      end)
      f.b[i]:SetPoint("LEFT", 450 + (i - 1) * 84, 0)
    end
  end, function(f, d)
    f.clave = d.clave
    UI.PonerIconoClase(f.clase, FL.ClaseDe(d.clave))
    f.nombre:SetText(FL.Color(d.clave) .. (d.conectado and (" " .. UI.Tex("conectado", 12)) or ""))
    f.rango:SetText(d.rangoNombre or "")
    local rol = FL.Rol(d.clave)
    f.rol:Poner(FL.NOMBRE_ROL[rol], rol == "admin" and "ffff8000" or (rol == "oficial" and "ff6fa8ff" or "ffc0c8d2"))
    local fijo = FL.ADMIN_INICIAL[FL.Corto(d.clave)] or FL.Rango(d.clave) == 0
    for _, b in ipairs(f.b) do b:SetEnabled(not fijo) end
  end)
  Ancla(v.listaRoles.s, 8, -4, -30, 30, W - 30)
  local nota = UI.Texto(v.roles, "GameFontDisableSmall", W - 20); nota:SetPoint("BOTTOMLEFT", 10, 8)
  nota:SetText((L["El maestro de la hermandad (rango 0) es administrador fijo y nombra a los demás. Sin rol asignado, los rangos 0 a %s cuentan como oficiales."]):format(FL.Num(FL.Reglas().rangoOficial)))
  -- reglas
  v.reglas = CreateFrame("Frame", nil, c); v.reglas:SetPoint("TOPLEFT", 0, -32); v.reglas:SetPoint("BOTTOMRIGHT")
  -- dos columnas: a la izquierda los números (con su explicación debajo, la de la regla que se toca);
  -- a la derecha lo que se elige con un clic. Abajo, el motivo y Guardar.
  v.cajas = {}
  local COL2 = 476
  local ANCHO2 = W - COL2 - 6
  local tn = UI.Texto(v.reglas, "GameFontNormal", 400); tn:SetPoint("TOPLEFT", 14, -10); tn:SetText(L["Puntos"])
  v.ayudaRegla = UI.Texto(v.reglas, "GameFontHighlightSmall", 420)
  v.ayudaT = UI.Texto(v.reglas, "GameFontNormalSmall", 420)
  local function Explicar(k)
    v.ayudaT:SetText(k and FL.REGLAS_NOMBRE[k] or L["Qué hace cada regla"])
    v.ayudaRegla:SetText(k and FL.REGLAS_AYUDA[k] or L["Pasa el ratón por una regla, o pulsa en su casilla, y aquí sale qué hace."])
  end
  for i, k in ipairs(FL.REGLAS_ORDEN) do
    local y = -34 - (i - 1) * 32
    local f = CreateFrame("Frame", nil, v.reglas); f:SetPoint("TOPLEFT", 8, y); f:SetSize(436, 30)
    f.bg = UI.Fondo(f, 1, 1, 1, i % 2 == 0 and 0.05 or 0.02)
    local t = UI.Texto(f, "GameFontHighlight", 330); t:SetPoint("LEFT", 8, 0); t:SetText(FL.REGLAS_NOMBRE[k]); t:SetWordWrap(false)
    local e = UI.Caja(f, 64); e:SetPoint("RIGHT", -8, 0)
    f:EnableMouse(true)
    f:SetScript("OnEnter", function() Explicar(k) end)
    e:HookScript("OnEnter", function() Explicar(k) end)
    e:HookScript("OnEditFocusGained", function() Explicar(k) end)
    v.cajas[k] = e
  end
  local yAy = -34 - #FL.REGLAS_ORDEN * 32 - 12
  local ca = CreateFrame("Frame", nil, v.reglas); ca:SetPoint("TOPLEFT", 8, yAy); ca:SetSize(436, 96)
  UI.Panel(ca)
  v.ayudaT:SetParent(ca); v.ayudaRegla:SetParent(ca)   -- si no, el panel los tapa
  v.ayudaT:SetPoint("TOPLEFT", ca, "TOPLEFT", 12, -10)
  v.ayudaRegla:SetPoint("TOPLEFT", ca, "TOPLEFT", 12, -28)
  Explicar(nil)
  -- EP automático en las bandas del calendario
  local yA = -10
  local ta = UI.Texto(v.reglas, "GameFontNormal", ANCHO2); ta:SetPoint("TOPLEFT", COL2, yA); ta:SetText(L["EP automático en las bandas del calendario"])
  v.epAuto = {}
  local x = COL2
  for n = 1, 0, -1 do
    local b = UI.Chip(v.reglas, n == 1 and L["Sí, automático"] or L["No, a mano"], function()
      local e, err = FL.Apuntar({ k = "reglas", c = { epAuto = n }, m = L["EP automático"] })
      if not e then FL.Msg(err) end
    end)
    b:SetPoint("TOPLEFT", x, yA - 22)
    x = x + b:GetWidth() + 4
    v.epAuto[n] = b
  end
  -- Cómo va cada banda: por puntos, a dados y sin puntos, o ensayo (a dados y apuntando puntos de prueba)
  local yD = yA - 146
  local td = UI.Texto(v.reglas, "GameFontNormal", ANCHO2); td:SetPoint("TOPLEFT", COL2, yD); td:SetText(L["Cómo se reparte cada banda"])
  v.modos = {}
  for i, banda in ipairs(FL.BANDAS or {}) do
    if i > 3 then break end
    local yF = yD - 22 - (i - 1) * 28
    local nb = UI.Texto(v.reglas, "GameFontHighlightSmall", 104); nb:SetPoint("TOPLEFT", COL2, yF - 6); nb:SetWordWrap(false); nb:SetText(banda.nombre)
    v.modos[i] = {}
    x = COL2 + 108
    for _, n in ipairs({ 0, 1 }) do   -- el modo 2 (ensayo) existe en la regla, pero no se ofrece: solo dos opciones a la vista
      local b = UI.Chip(v.reglas, n == 0 and L["Puntos"] or n == 1 and L["Dados"] or L["Ensayo"], function()
        if FL.ModoBandaN(i) == n then return end
        local e, err = FL.Apuntar({ k = "reglas", c = { dados10 = FL.ValorModos(i, n) },
          m = (n == 0 and L["%s: por puntos"] or n == 1 and L["%s: a dados, sin puntos"] or L["%s: ensayo de puntos"]):format(banda.nombre) })
        if not e then FL.Msg(err) end
      end)
      UI.Tip(b, n == 0 and L["Por puntos"] or n == 1 and L["A dados, sin puntos"] or L["Ensayo de puntos"],
        n == 0 and L["EP por jefe y puntualidad, GP por cada pieza, y el botín va por prioridad."]
        or n == 1 and L["No se gana EP ni se cobra GP. El botín se tira con /roll (100 principal, 99 segunda)."]
        or L["El botín se sigue tirando a dados, pero el addon apunta los EP de cada jefe y cobra el GP de cada pieza, para probar el recorrido completo. Al acabar, vuelve a «Dados» y pulsa «Borrar solo los puntos»."])
      b:SetPoint("TOPLEFT", x, yF)
      x = x + b:GetWidth() + 4
      v.modos[i][n] = b
    end
  end
  v.dados10 = v.modos[1] or {}
  local ad = UI.Texto(v.reglas, "GameFontDisableSmall", ANCHO2); ad:SetPoint("TOPLEFT", COL2, yD - 22 - 3 * 28 - 4)
  ad:SetText(L["Se guarda al pulsarlo y vale desde ese momento: lo ya apuntado no cambia. Quien no haya actualizado el addon lleva siempre Barrow Deeps a dados y las demás por puntos."])
  local aa = UI.Texto(v.reglas, "GameFontDisableSmall", ANCHO2); aa:SetPoint("TOPLEFT", COL2, yA - 54)
  aa:SetText(L["Lo apunta un solo addon (el del líder si es oficial; si no, el del maestro despojador o el primer oficial de la banda): EP de jefe a los presentes al morir cada jefe, y a la hora programada EP de puntualidad a los presentes (y de reserva, si esa regla no está a 0). Todo queda en el historial y se puede anular. Fuera del calendario sigue el aviso con botón."])
  local tm = UI.Texto(v.reglas, "GameFontDisableSmall", 128); tm:SetPoint("BOTTOMLEFT", 12, 20); tm:SetText(L["Motivo del cambio"]); tm:SetWordWrap(false)
  v.motReglas = UI.Caja(v.reglas, 300, L["Por qué se cambian (queda a la vista de todos)"]); v.motReglas:SetPoint("BOTTOMLEFT", 144, 14)
  local guardar = UI.Boton(v.reglas, L["Guardar reglas"], 140, 24, function()
    local r = FL.Reglas()
    local cambios, n = {}, 0
    for k, e in pairs(v.cajas) do
      local x = FL.LeerNum(e:GetText())
      if x and x ~= r[k] then cambios[k] = x; n = n + 1 end
    end
    if n == 0 then FL.Nota(L["No hay cambios."], true) return end
    local e, err = FL.Apuntar({ k = "reglas", c = cambios, m = v.motReglas:GetText() })
    if not e then FL.Msg(err) else FL.Msg(L["Reglas guardadas."]); v.motReglas:SetText("") end
  end, L["Guarda los números de la izquierda. Lo de la derecha se guarda al pulsarlo."])
  guardar:SetPoint("BOTTOMLEFT", 456, 13); guardar:Destacar(); v.guardar = guardar
  -- Dos borrados, solo para el maestro o quien registró la hermandad. No tienen vuelta atrás, así que piden dos
  -- confirmaciones y la última no se puede pulsar hasta que pasan 5 segundos.
  local function BotonBorrado(texto, ancho, accion, hecho, tip)
    local b
    local paso, vez = 0, 0
    local function Reposo() paso = 0; vez = vez + 1; b:SetText(texto) end
    b = UI.Boton(v.reglas, texto, ancho, 24, function(self)
      if paso == 0 then
        paso = 1; vez = vez + 1
        local mia = vez
        self:SetText(L["¿Seguro?"])
        C_Timer.After(8, function() if vez == mia then Reposo() end end)
      elseif paso == 1 then
        paso = 2; vez = vez + 1
        local mia = vez
        for i = 0, 4 do
          C_Timer.After(i, function() if vez == mia then self:SetText((L["Espera · %d"]):format(5 - i)) end end)
        end
        C_Timer.After(5, function() if vez == mia then paso = 3; self:SetText(L["Borrar ahora"]) end end)
        C_Timer.After(15, function() if vez == mia then Reposo() end end)
      elseif paso == 3 then
        Reposo()
        local e, err = accion()
        FL.Msg(e and hecho or err)
      end   -- paso 2: cuenta atrás en marcha, los clics no hacen nada
    end, tip)
    b.Reposo = Reposo
    b.Paso = function() return paso end
    return b
  end
  local cero = BotonBorrado(L["Borrar todo"], 108, function() return FL.EmpezarDeCero() end,
    L["Hecho: puntos, botín, bandas e inscripciones a cero para toda la hermandad. Reglas, roles y roster siguen igual."],
    L["Borra para toda la hermandad los puntos, el botín, las bandas del calendario y las inscripciones que haya hasta ahora (por ejemplo, los de las pruebas). No toca las reglas, los roles ni el roster. No se puede deshacer."])
  local puntos = BotonBorrado(L["Borrar solo los puntos"], 164, function() return FL.BorrarPuntos() end,
    L["Hecho: todos a 0 EP y 0 GP. Bandas, inscripciones, roster, reglas, listas y el historial de objetos siguen igual."],
    L["Deja a toda la hermandad en 0 EP y 0 GP. No borra nada más: las bandas del calendario, las inscripciones, el roster, los roles, las reglas, las listas y quién recibió cada objeto se quedan (los objetos, ya sin coste). No se puede deshacer."])
  v.reglas:HookScript("OnShow", function()
    cero.Reposo(); puntos.Reposo()
    local c = FL.Calcular()
    local puede = FL.Rango(FL.Yo()) == 0 or (c.inicio ~= nil and c.inicio.a == FL.Yo())
    cero:SetShown(puede); puntos:SetShown(puede)
  end)
  cero:SetPoint("BOTTOMRIGHT", -20, 13); v.cero = cero
  puntos:SetPoint("RIGHT", cero, "LEFT", -6, 0); v.borrarPuntos = puntos
  -- addon
  v.addon = CreateFrame("Frame", nil, c); v.addon:SetPoint("TOPLEFT", 0, -32); v.addon:SetPoint("BOTTOMRIGHT")
  v.addonS = UI.Desplazable(v.addon, "OathboundAdmAddon"); Ancla(v.addonS, 10, -6, -30, 8, W - 30)
  v.addonT = UI.Texto(v.addonS.contenido, "GameFontHighlightSmall", W - 40); v.addonT:SetPoint("TOPLEFT", 4, -4); v.addonT:SetSpacing(3)
  -- rotación (de prueba): tabla con el roster, la asistencia y a quién le tocaría descansar en la próxima banda. Solo se mira.
  -- (se construye la primera vez que se abre, para no cargar a quien no la mira)
  function v.ConstruirRota()
  v.rota = CreateFrame("Frame", nil, c); v.rota:SetPoint("TOPLEFT", 0, -32); v.rota:SetPoint("BOTTOMRIGHT")
  v.rotaBandas = {}
  for i, b in ipairs(FL.BANDAS) do
    v.rotaBandas[i] = UI.Chip(v.rota, b.nombre, function() adm.banda = i; FL.Refrescar() end)
  end
  v.rotaInfo = UI.Texto(v.rota, "GameFontHighlightSmall", W - 20); v.rotaInfo:SetPoint("TOPLEFT", 10, -34); v.rotaInfo:SetJustifyH("LEFT"); v.rotaInfo:SetSpacing(3)
  local COL = { { 30, L["Nombre"] }, { 186, L["Papel"] }, { 262, L["Roster"] }, { 352, L["Asistencia"] }, { 446, L["Jugadas"] }, { 510, L["Último descanso"] }, { 620, L["Próxima banda"] }, { 712, L["Por qué"] } }
  for i, col in ipairs(COL) do
    local t = UI.Texto(v.rota, "GameFontDisableSmall", (COL[i + 1] and COL[i + 1][1] or (W - 30)) - col[1] - 8); t:SetPoint("TOPLEFT", 8 + col[1], -76); t:SetJustifyH("LEFT"); t:SetWordWrap(false); t:SetText(col[2])
  end
  v.listaRota = Lista(v.rota, "OathboundAdmRota", 34, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(20, 20); f.clase:SetPoint("LEFT", 4, 0)
    f.nombre = UI.Texto(f, "GameFontHighlight", 150); f.nombre:SetPoint("LEFT", 30, 0); f.nombre:SetWordWrap(false)
    f.papel = UI.Texto(f, "GameFontHighlightSmall", 72); f.papel:SetPoint("LEFT", 186, 0)
    f.plaza = UI.Insignia(f); f.plaza:SetPoint("LEFT", 262, 0)
    f.asist = UI.Texto(f, "GameFontHighlightSmall", 90); f.asist:SetPoint("LEFT", 352, 0)
    f.n = UI.Texto(f, "GameFontHighlight", 50); f.n:SetPoint("LEFT", 446, 0)
    f.ult = UI.Texto(f, "GameFontHighlightSmall", 106); f.ult:SetPoint("LEFT", 510, 0)
    f.toca = UI.Insignia(f); f.toca:SetPoint("LEFT", 620, 0)
    f.motivo = UI.Texto(f, "GameFontDisableSmall", W - 30 - 716); f.motivo:SetPoint("LEFT", 712, 0); f.motivo:SetJustifyH("LEFT"); f.motivo:SetMaxLines(2)
    f:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
      GameTooltip:AddLine(self.tipTitulo or "", 1, 1, 1)
      GameTooltip:AddLine(self.tip, 0.85, 0.85, 0.85, true)
      GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(f, d)
    UI.PonerIconoClase(f.clase, FL.ClaseDe(d.clave))
    f.nombre:SetText(FL.Color(d.clave))
    f.papel:SetText(FL.NOMBRE_PAPEL[d.papel or ""] or UI.Color("ff8a94a0", "?"))
    local PC = { fijo = "ff66d19e", reserva = "ffffc44d", prueba = "ff6fa8ff", fuera = "ffa0a0a0" }
    f.plaza:Poner(d.plaza and FL.PLAZA_NOMBRE[d.plaza] or nil, PC[d.plaza or ""] or "ffa0a0a0")
    f.asist:SetText(d.asist and ("%d %% (%d/%d)"):format(d.asist * 100 + 0.5, d.nNoches, d.nNoches + d.faltas) or UI.Color("ff8a94a0", "-"))
    f.n:SetText(d.n and tostring(d.n) or UI.Color("ff8a94a0", "-"))
    f.ult:SetText(d.ult or "")
    local V = { descansa = { L["Descansa"], "ffff7f50" }, juega = { L["Juega"], "ff66d19e" }, reserva = { L["Se ofrece"], "ffffc44d" }, no = { L["No va"], "ffa0a0a0" },
      tarde = { L["Fuera de plazo"], "ffffc44d" }, sinpapel = { L["Sin papel"], "ffd08cff" } }
    local ver = V[d.estado or ""]
    f.toca:Poner(ver and ver[1] or nil, ver and ver[2] or "ffa0a0a0")
    f.motivo:SetText(d.motivo or (d.hayProx and UI.Color("ff8a94a0", L["Sin responder."]) or ""))
    f.tip, f.tipTitulo = d.motivo, FL.Corto(d.clave)
  end)
  Ancla(v.listaRota.s, 8, -92, -30, 26, W - 30)
  local pie = UI.Texto(v.rota, "GameFontDisableSmall", W - 20); pie:SetPoint("BOTTOMLEFT", 10, 8); pie:SetWordWrap(false)
  pie:SetText(L["Vista de prueba, solo para administradores: no cambia quién entra ni quién queda en reserva, y no avisa a nadie."])
  end
  -- reserva a mano: quién estuvo en reserva en cada raid y un botón para darle puntos (se construye al abrirla)
  function v.ConstruirReserva()
    v.res = CreateFrame("Frame", nil, c); v.res:SetPoint("TOPLEFT", 0, -32); v.res:SetPoint("BOTTOMRIGHT")
    local nota = UI.Texto(v.res, "GameFontHighlightSmall", W - 20); nota:SetPoint("TOPLEFT", 10, -6); nota:SetJustifyH("LEFT"); nota:SetSpacing(3)
    nota:SetText(L["Quién estuvo en reserva en las raids de los últimos 60 días. Tú decides a quién darle puntos: el addon no los da solo. Lo sugerido es el 10 % de lo que ganó esa noche quien estuvo dentro. «Conectado en 11 de 13» = en cuántos jefes muertos seguía conectado con ese personaje (con otro personaje cuenta como desconectado)."])
    v.resVacio = UI.Texto(v.res, "GameFontDisable", W - 20); v.resVacio:SetPoint("TOPLEFT", 10, -70); v.resVacio:SetText(L["Nadie estuvo en reserva en las raids de los últimos 60 días."])
    v.listaRes = Lista(v.res, "OathboundAdmReserva", function(d) return d.raid and 28 or 28 end, function(f)
      Resaltar(f)
      f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
      f.raid = UI.Texto(f, "GameFontNormal", W - 60); f.raid:SetPoint("LEFT", 6, 0); f.raid:SetJustifyH("LEFT"); f.raid:SetWordWrap(false)
      f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(20, 20); f.clase:SetPoint("LEFT", 20, 0)
      f.nombre = UI.Texto(f, "GameFontHighlight", 165); f.nombre:SetPoint("LEFT", 46, 0); f.nombre:SetWordWrap(false)
      f.como = UI.Texto(f, "GameFontHighlightSmall", 215); f.como:SetPoint("LEFT", 215, 0); f.como:SetWordWrap(false)
      f.con = UI.Texto(f, "GameFontHighlightSmall", 165); f.con:SetPoint("LEFT", 436, 0); f.con:SetWordWrap(false)
      f.sug = UI.Texto(f, "GameFontHighlight", 80); f.sug:SetPoint("LEFT", 606, 0); f.sug:SetWordWrap(false)
      f.dado = UI.Texto(f, "GameFontHighlightSmall", 120); f.dado:SetPoint("LEFT", 690, 0); f.dado:SetWordWrap(false)
      f.dar = UI.Boton(f, L["Dar"], 80, 20, function()
        local e, err = FL.DarReserva(f.idEvento, f.clave)
        if not e then FL.Msg(err) end
      end)
      f.dar:SetPoint("LEFT", 690, 0)
    end, function(f, d)
      local r = d.raid ~= nil
      f.raid:SetShown(r); f.bg:SetAlpha(r and 0 or 1)
      f.clase:SetShown(not r); f.nombre:SetShown(not r); f.como:SetShown(not r); f.sug:SetShown(not r); f.con:SetShown(not r)
      if r then
        f.dado:Hide(); f.dar:Hide()
        f.raid:SetText(UI.Color("ffff8a3c", d.raid.banda .. " · " .. FL.DiaSemana(d.raid.cuando) .. " " .. FL.Fecha(d.raid.cuando))
          .. UI.Color("ffc0c8d2", "  ·  " .. (d.raid.dados and L["a dados"] or (L["Sugerido"] .. ": +" .. FL.Num(d.raid.sugerido) .. " EP"))))
        return
      end
      f.idEvento, f.clave = d.R.id, d.g.clave
      UI.PonerIconoClase(f.clase, FL.ClaseDe(d.g.clave))
      f.nombre:SetText(FL.Color(d.g.clave))
      local g = d.g
      if g.tarde then
        f.como:SetText(UI.Color("ffffc44d", ((g.como == "reserva" and L["«Reserva» a mitad (+%d min)"] or L["«Voy» a mitad (+%d min)"])):format(math.floor(g.tarde / 60 + 0.5))))
      else
        f.como:SetText(g.como == "reserva" and L["En «Reserva» desde antes"] or (d.R.llena and L["Tenía «Voy» y descansó"] or L["Puso «Voy» y no entró"]))
      end
      if not g.vistos then f.con:SetText(UI.Color("ff8a94a0", L["Conexión: sin datos"]))
      else
        local todo, nada = g.vistos >= d.R.jefes, g.vistos == 0
        f.con:SetText(UI.Color(todo and "ff66d19e" or nada and "ffff7a7a" or "ffffc44d", (L["Conectado en %d de %d"]):format(g.vistos, d.R.jefes)))
      end
      f.sug:SetText(d.R.dados and UI.Color("ff8a94a0", L["a dados"]) or ("+" .. FL.Num(d.R.sugerido) .. " EP"))
      f.dado:SetShown(d.g.dado ~= nil); f.dar:SetShown(d.g.dado == nil and not d.R.dados)
      if d.g.dado then f.dado:SetText(UI.Color("ff66d19e", (L["Dado: +%s EP"]):format(FL.Num(d.g.dado)))) end
    end)
    Ancla(v.listaRes.s, 8, -62, -30, 8, W - 30)
  end
end, actualizar = function(v)
  for k, b in pairs(v.subs) do b:Activar(k == adm.sub) end
  if adm.sub == "reserva" and not v.res then v.ConstruirReserva() end
  if v.res then v.res:SetShown(adm.sub == "reserva") end
  if adm.sub == "reserva" then
    UI.FilaChips(v.ordenSubs, 8, -6)
    v.roles:Hide(); v.reglas:Hide(); v.addon:Hide(); if v.rota then v.rota:Hide() end
    local filas = {}
    for _, R in ipairs(FL.ReservaRaids()) do
      filas[#filas + 1] = { raid = R }
      for _, g in ipairs(R.gente) do filas[#filas + 1] = { R = R, g = g } end
    end
    v.resVacio:SetShown(#filas == 0)
    v.listaRes:Poner(filas)
    return
  end
  if adm.sub == "rota" and not v.rota then v.ConstruirRota() end
  if v.rota then v.rota:SetShown(adm.sub == "rota") end
  if adm.sub == "rota" then
    UI.FilaChips(v.ordenSubs, 8, -6)
    v.roles:Hide(); v.reglas:Hide(); v.addon:Hide()
    local R = FL.Rotacion()
    if not adm.banda then      -- de entrada, la banda con la raid más cercana
      local mejor
      for i, B in ipairs(R.bandas) do if B.prox and (not mejor or B.prox.x.cuando < R.bandas[mejor].prox.x.cuando) then mejor = i end end
      adm.banda = mejor or 1
    end
    for i, b in ipairs(v.rotaBandas) do b:Activar(i == adm.banda) end
    UI.FilaChips(v.rotaBandas, 8, -4)
    local B = R.bandas[adm.banda]
    local diez = (B.tam or 20) <= 10
    local regla = L["Descansa quien más raids lleva jugadas desde su último descanso, entre los de su papel. En un empate, dados."]
    local P = B.prox
    if P then
      local sobra = {}
      for _, p in ipairs(FL.PAPELES) do
        sobra[#sobra + 1] = ("%s %d/%d"):format(FL.PAPEL_PLURAL[p], (B.cupo[p] or 0) + (P.sobra[p] or 0), B.cupo[p] or 0)
      end
      v.rotaInfo:SetText(UI.Color("ffff8a3c", FL.TextoEvento(P.x)) .. "  ·  " .. (P.cerrada and L["lista cerrada"] or (L["la lista se cierra el %s %s"]):format(FL.DiaSemana(P.cierre), FL.Fecha(P.cierre)))
        .. "  ·  " .. L["«Voy» por papel: "] .. table.concat(sobra, ", ") .. "\n" .. UI.Color("ffc0c8d2", regla))
    else
      v.rotaInfo:SetText(UI.Color("ffff8a3c", L["No hay ninguna banda de estas en el calendario."]) .. "  " .. (L["Raids contadas: %d."]):format(B.raids) .. "\n" .. UI.Color("ffc0c8d2", regla))
    end
    local ORD = { descansa = 1, juega = 2, tarde = 3, sinpapel = 4, reserva = 5, no = 6 }
    local PES = { tank = 1, heal = 2, dps = 3 }
    local filas = {}
    for _, x in ipairs(R.gente) do
      local e = B.est[x.clave]
      local pc = P and P.porClave[x.clave]
      local papel = (diez and x.papelGrupo) or x.papel
      filas[#filas + 1] = { clave = x.clave, papel = papel, plaza = x.plaza, asist = x.asist, nNoches = x.nNoches, faltas = x.faltas,
        n = e and e.n or 0, nOrd = e and e.n or 0, hayProx = P ~= nil,
        ult = (e and e.falla and UI.Color("ffff7f50", L["falló sin avisar"])) or (e and e.ult > 0 and ((B.raids - e.ult) == 0 and L["la última raid"] or ((B.raids - e.ult) == 1 and L["hace 1 raid"]) or (L["hace %d raids"]):format(B.raids - e.ult))) or UI.Color("ff8a94a0", L["nunca"]),
        estado = pc and pc.estado, motivo = pc and pc.motivo }
    end
    table.sort(filas, function(a, b)
      local x, y = PES[a.papel or ""] or 4, PES[b.papel or ""] or 4
      if x ~= y then return x < y end
      x, y = ORD[a.estado or ""] or 7, ORD[b.estado or ""] or 7
      if x ~= y then return x < y end
      if a.nOrd ~= b.nOrd then return a.nOrd > b.nOrd end
      return a.clave < b.clave
    end)
    v.listaRota:Poner(filas)
    return
  end
  UI.FilaChips(v.ordenSubs, 8, -6)
  v.roles:SetShown(adm.sub == "roles"); v.reglas:SetShown(adm.sub == "reglas"); v.addon:SetShown(adm.sub == "addon")
  local g = FL.G()
  if adm.sub == "roles" then
    local l = {}
    for clave, m in pairs(FL.roster) do l[#l + 1] = { clave = clave, rango = m.rango, rangoNombre = m.rangoNombre, conectado = m.conectado } end
    table.sort(l, function(a, b)
      if (a.rango or 99) ~= (b.rango or 99) then return (a.rango or 99) < (b.rango or 99) end
      return a.clave < b.clave
    end)
    v.listaRoles:Poner(l)
  elseif adm.sub == "reglas" then
    local r = FL.Reglas()
    for k, e in pairs(v.cajas) do if not e:HasFocus() then e:SetText(FL.Num(r[k])) end end
    local auto = (tonumber(r.epAuto) or 1) >= 1 and 1 or 0
    for n, b in pairs(v.epAuto or {}) do b:Activar(n == auto) end
    for i, fila in pairs(v.modos or {}) do
      local m = FL.ModoBandaN(i)
      for n, b in pairs(fila) do b:Activar(n == m) end
    end
  else
    local l = { L["|cffff8a3cVersión del addon de cada miembro (por su saludo de hoy o por su última ficha)|r"], "" }
    local claves = {}
    for clave in pairs(FL.roster) do claves[#claves + 1] = clave end
    table.sort(claves)
    local con, sin, alDia = 0, 0, 0
    for _, clave in ipairs(claves) do
      local ver = FL.versiones[clave] or (g.fichas[clave] and g.fichas[clave].version)
      if ver then con = con + 1 else sin = sin + 1 end
      if ver and FL.CompararVersion(ver, FL.VersionRed()) >= 0 then alDia = alDia + 1 end
      local vieja = ver and FL.VersionMenor(ver, "0.3.12")
      -- misma versión a la vista, pero le falta alguna revisión
      local atrasada = ver and not vieja and FL.CompararVersion(ver, FL.VersionRed()) < 0
      l[#l + 1] = (L["%s  %s  %s"]):format(FL.Color(clave), ver and UI.Color(FL.CompararVersion(ver, FL.VersionRed()) >= 0 and "ff66d19e" or (vieja and "ffff5555" or "ffffc44d"), FL.VersionCompleta(ver) .. (atrasada and L[" (sin actualizar)"] or "")) or UI.Color("ffa0aab6", L["sin addon (o no visto)"]),
        (FL.Conectado(clave) and UI.Color("ff66d19e", L["conectado"] .. " ") or "") .. (vieja and UI.Color("ffff5555", L["no recibe los apuntes nuevos: que actualice"]) or ""))
    end
    table.insert(l, 2, (L["Tu versión: %s · %d al día · %d sin actualizar · %d sin addon o sin ver"]):format(FL.VersionCompleta(), alDia, con - alDia, sin))
    v.addonT:SetText(table.concat(l, "\n"))
    v.addonS.contenido:SetHeight((v.addonT:GetStringHeight() or 600) + 20)
  end
end }

-------------------------------------------------------------------------------
-- Vista: Ficha de un jugador
-------------------------------------------------------------------------------
vistas.ficha = { construir = function(v, c)
  local t = CreateFrame("Frame", nil, c); t:SetPoint("TOPLEFT", 8, -8); t:SetSize(300, 500)
  UI.Panel(t)
  v.panDatos = t
  -- clase y raza, una al lado de la otra: el mismo redondel con filete negro
  -- Encuadre medido sobre una captura del juego: el dibujo va algo más grande que el aro y recortado en redondo, para
  -- que llene el aro por igual en los dos y no se salga nada (el icono de clase trae un adorno que sobresale por
  -- arriba, y el de raza es cuadrado y con un marco claro). tam = lado del dibujo; dx, dy = lo que hay que moverlo.
  local function Redondel(x, tam, dx, dy)
    local m = CreateFrame("Frame", nil, t); m:SetSize(36, 36); m:SetPoint("TOPLEFT", x, -16)
    local tex = m:CreateTexture(nil, "ARTWORK"); tex:SetSize(tam, tam); tex:SetPoint("CENTER", dx or 0, dy or 0)
    local aro = m:CreateTexture(nil, "OVERLAY"); aro:SetTexture(UI.CARPETA .. "Texturas\\Aro"); aro:SetVertexColor(0, 0, 0)
    aro:SetSize(40, 40); aro:SetPoint("CENTER")
    if m.CreateMaskTexture then
      local ok, mk = pcall(m.CreateMaskTexture, m)
      if ok and mk then
        mk:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mk:SetSize(38, 38); mk:SetPoint("CENTER")
        pcall(tex.AddMaskTexture, tex, mk)
      end
    end
    return m, tex
  end
  v.claseM, v.clase = Redondel(12, 39, 1, 0)
  v.razaM, v.raza = Redondel(52, 44, 0, 0)
  v.nombre = UI.Texto(t, "GameFontNormalLarge", 192); v.nombre:SetWordWrap(false)
  v.sub = UI.Texto(t, "GameFontHighlightSmall", 192)
  v.medir = UI.Texto(t, "GameFontHighlightSmall"); v.medir:Hide()
  v.datos = UI.Texto(t, "GameFontHighlightSmall", 280); v.datos:SetPoint("TOPLEFT", 12, -70); v.datos:SetSpacing(3)
  -- el equipo va debajo de los datos, midan lo que midan, y la lista de deseos debajo del equipo
  v.eq = CreateFrame("Frame", nil, t); v.eq:SetPoint("TOPLEFT", v.datos, "BOTTOMLEFT", 0, -14); v.eq:SetSize(280, 1)
  v.equipo = {}
  for _, s in ipairs(FL.RANURAS) do v.equipo[s] = UI.IconoObjeto(v.eq, 30) end
  v.listaT = UI.Texto(t, "GameFontNormalSmall", 280); v.listaT:SetPoint("TOPLEFT", v.eq, "BOTTOMLEFT", 0, -10)
  -- cada deseo es una fila propia: al pasar el ratón sale el tooltip del objeto, y Ctrl + clic lo lleva al probador
  v.lista = {}
  for i = 1, 5 do
    local f = CreateFrame("Button", nil, t); f:SetSize(280, 15)
    if i == 1 then f:SetPoint("TOPLEFT", v.listaT, "BOTTOMLEFT", 0, -5) else f:SetPoint("TOPLEFT", v.lista[i - 1], "BOTTOMLEFT", 0, 0) end
    f.esObjeto = true
    f.t = UI.Texto(f, "GameFontHighlightSmall", 280); f.t:SetPoint("LEFT", 0, 0); f.t:SetWordWrap(false)
    f:SetScript("OnEnter", function(self)
      if not self.id then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.id)
      GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:SetScript("OnClick", function(self) if self.id then UI.ClicObjeto(self.id) end end)
    f:Hide()
    v.lista[i] = f
  end
  v.hist = Lista(c, "OathboundFichaHist", 40, function(f)
    Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.icono = UI.IconoObjeto(f, 32); f.icono:SetPoint("LEFT", 4, 0)
    f:SetScript("OnClick", UI.ClicFila)
    f.retrato = UI.Retrato(f, 32); f.retrato:SetPoint("LEFT", 4, 0)
    -- icono genérico para los apuntes de puntos sin jefe conocido
    f.gen = f:CreateTexture(nil, "ARTWORK"); f.gen:SetSize(30, 30); f.gen:SetPoint("LEFT", 5, 0); f.gen:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.t = UI.Texto(f, "GameFontHighlight", 300); f.t:SetPoint("TOPLEFT", 42, -4); f.t:SetWordWrap(false)
    f.s = UI.Texto(f, "GameFontDisableSmall", 300); f.s:SetPoint("TOPLEFT", 42, -22); f.s:SetWordWrap(false)
    f.m = UI.Insignia(f); f.m:SetPoint("RIGHT", -70, 0)
    f.v = UI.Texto(f, "GameFontNormal", 60); f.v:SetPoint("RIGHT", -6, 0); f.v:SetJustifyH("RIGHT")
  end, function(f, e)
    local anulado = FL.Calcular().anuladas[e.id]
    f:SetAlpha(anulado and 0.45 or 1)
    f.retrato:Hide(); f.gen:Hide()
    if e.k == "gp" and e.i then
      f.icono:Show(); f.icono:Poner(e.i)
      f.t:SetText(UI.NombreObjeto(e.i) .. (anulado and UI.Color("ffff5555", L[" (anulado)"]) or ""))
      local m = FL.MOTIVO[e.r or ""] or (e.o == "os" and FL.MOTIVO.segunda) or FL.MOTIVO.puntos
      f.m:Poner(m.corto, m.color)
      f.v:SetText(FL.Num(e.v) .. " GP")
    else
      f.icono:Hide(); f.m:Hide()
      -- cara del jefe si lo hay; si no, un icono genérico de puntos
      local jc = e.j and FL.JefeConocido(e.j)
      if jc and jc.jefe.retrato then f.retrato:Poner(jc.jefe.retrato); f.retrato:Show()
      else f.gen:SetTexture(e.k == "ep" and "Interface\\Icons\\INV_Misc_Note_01" or "Interface\\Icons\\INV_Misc_Coin_02"); f.gen:Show() end
      local titulo = e.m or ""
      if e.j and not titulo:find(e.j, 1, true) then titulo = titulo .. (titulo ~= "" and ": " or "") .. e.j end
      f.t:SetText((e.k == "ep" and L["|cff66d19eEP|r "] or L["|cffff9933GP|r "]) .. titulo .. (anulado and UI.Color("ffff5555", L[" (anulado)"]) or ""))
      f.v:SetText((e.v and e.v >= 0 and "+" or "") .. FL.Num(e.v or 0, 1))
    end
    -- la segunda línea no repite el jefe si ya va en el título
    local enTitulo = e.j and (f.t:GetText() or ""):find(e.j, 1, true)
    f.s:SetText(FL.Fecha(e.t) .. (e.b and (" · " .. e.b) or "") .. ((e.j and not enTitulo) and (" · " .. e.j) or "") .. L[" · por "] .. FL.Corto(e.a))
  end)
  Ancla(v.hist.s, 320, -34, -30, 8, 520)
  v.histT = UI.Texto(c, "GameFontNormal", 500); v.histT:SetPoint("TOPLEFT", 320, -12)
end, actualizar = function(v)
  local clave = fichaSel or FL.Yo()
  local g = FL.G()
  local f = g.fichas[clave]
  local j = FL.Jugador(clave)
  UI.PonerIconoClase(v.clase, (f and f.clase) or FL.ClaseDe(clave))
  local okR = false
  if f and f.razaArchivo then
    -- el juego llama «Scourge» a los no-muertos, pero su icono va con «undead»
    local raza = f.razaArchivo:lower(); if raza == "scourge" then raza = "undead" end
    local atlas = "raceicon-" .. raza .. "-female"
    local existe = not (C_Texture and C_Texture.GetAtlasInfo) or C_Texture.GetAtlasInfo(atlas)
    okR = existe and pcall(v.raza.SetAtlas, v.raza, atlas) and true or false
  end
  v.razaM:SetShown(okR)
  -- sin icono de raza, el texto ocupa su sitio
  local x = okR and 98 or 58
  v.nombre:ClearAllPoints(); v.nombre:SetPoint("TOPLEFT", x, -12); v.nombre:SetWidth(290 - x)
  v.sub:ClearAllPoints(); v.sub:SetPoint("TOPLEFT", x, -34); v.sub:SetWidth(290 - x)
  v.nombre:SetText(FL.Color(clave))
  local rol = FL.Rol(clave)
  local principal = f and FL.ArbolPrincipal(f)
  v.sub:SetText(f and ((L["%s · nivel %s\n%s"]):format(f.raza or "?", f.nivel or "?", principal and principal.nombre or L["sin talentos"])) or L["Sin ficha: no tiene el addon o no se ha conectado."])
  local lineas = {
    (L["Prioridad |cff66d19e%s|r%s · EP %s · GP %s"]):format(FL.Num(j.pr, 2), j.puesto and (" (" .. j.puesto .. ".º)") or "", FL.Num(j.ep, 1), FL.Num(j.gpTotal, 1)),
    (L["Asistencia %s · %d objetos · %s"]):format(j.asist and (FL.Num(j.asist * 100) .. " %") or "-", #j.objetos, FL.NOMBRE_ROL[rol]),
  }
  local tq = FL.Tanque(clave)
  if tq then lineas[#lineas + 1] = UI.Color("ff6fa8ff", tq == "mt" and L["Tanque principal"] or L["Tanque secundario"]) end
  if f then
    local arb = {}
    for _, a in ipairs(FL.ArbolesDe(f)) do arb[#arb + 1] = (a.icono and UI.TextoIcono(a.icono, 14) .. " " or "") .. a.nombre .. " " .. UI.Color("ffffffff", a.puntos) end
    -- el salto de línea se pone entre árbol y árbol: el juego separaría el icono de su nombre
    local fila
    for _, a in ipairs(arb) do
      v.medir:SetText(fila and (fila .. "   " .. a) or a)
      if fila and v.medir:GetStringWidth() > 270 then lineas[#lineas + 1] = fila; fila = a else fila = v.medir:GetText() end
    end
    if fila then lineas[#lineas + 1] = fila end
    lineas[#lineas + 1] = (L["Papel: %s · nivel de objeto %s"]):format(FL.NOMBRE_PAPEL[f.papel or ""] or "?", f.ilvl and FL.Num(f.ilvl, 1) or "?")
    if f.prof and f.prof ~= "" then lineas[#lineas + 1] = L["Profesiones: "] .. f.prof end
    lineas[#lineas + 1] = UI.Color("ffb4bdc9", L["Ficha del "] .. FL.Fecha(f.t) .. L[" · addon "] .. (f.version and FL.VersionVisible(f.version) or "?"))
  end
  v.datos:SetText(table.concat(lineas, "\n"))
  local n = 0
  for _, s in ipairs(FL.RANURAS) do
    local o = f and f.equipo[s]
    local b = v.equipo[s]
    if o then
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", (n % 6) * 46, -math.floor(n / 6) * 38); n = n + 1
      b:Show(); b:Poner(o.id)
    else b:Hide() end
  end
  v.eq:SetHeight(math.max(1, math.ceil(n / 6) * 38 - 8))
  local deseos = FL.DeseosOrdenados(FL.DeseosDe(clave))
  v.listaT:SetText(#deseos > 0 and L["Lista de deseos"] or "")
  for i, f in ipairs(v.lista) do
    local x = deseos[i]
    f.id = x and x.id or nil
    if x then f.t:SetText(x.n .. ". " .. UI.NombreObjeto(x.id) .. (x.r == "os" and " (2.ª)" or "")) end
    f:SetShown(x ~= nil)
  end
  local h = {}
  for i = #j.apuntes, 1, -1 do h[#h + 1] = j.apuntes[i] end
  v.histT:SetText(("Todo lo de %s (%d apuntes)"):format(FL.Corto(clave), #h))
  v.hist:Poner(h)
end }

-------------------------------------------------------------------------------
-- Marco: barra lateral con las secciones y, a la derecha, la cabecera (título y pestañas) y la vista
-------------------------------------------------------------------------------
local LATERAL = 172
-- Los botones de la barra: Inicio y uno por conjunto de secciones, con la primera a la que este jugador puede entrar.
local function Grupos()
  local l, visto = { { "menu", L["Inicio"], id = "menu", vistas = { menu = true } } }, {}
  for _, p in ipairs(PESTANAS) do
    local g = p.con or p[2]
    if not visto[g] then visto[g] = { nil, g, id = p[1], vistas = {} }; l[#l + 1] = visto[g] end
    visto[g].vistas[p[1]] = true
    if not visto[g][1] and Puede(p[3]) then visto[g][1] = p[1] end
  end
  return l
end

-- Cada sección se construye la primera vez que se abre (o que algo de fuera la pide), no todas al abrir la ventana:
-- así abrir no da un tirón y no se gasta memoria en las que no se miran.
local function Preparar(nombre)
  local v = vistas[nombre]
  if not v or v.hecha then return v end
  v.hecha = true
  local ok, err = pcall(v.construir, v, v.marco)
  if not ok then FL.Msg(L["Error al construir «"] .. nombre .. "»: " .. tostring(err)); FL.Diag("construir:" .. nombre, tostring(err)) end
  return v
end

local Construir
-- Lo que el Calendario ofrece a las demás pantallas: se define al construirlo, así que la primera llamada lo construye.
for _, n in ipairs({ "CalendarioProgramar", "CalendarioNueva", "CalendarioElegirDia", "CalendarioElegirHora", "CalendarioFormulario" }) do
  local espera
  espera = function(...)
    if not F then Construir() end
    Preparar("calendario")
    if FL[n] ~= espera then return FL[n](...) end
  end
  FL[n] = espera
end

Construir = function()
  local LAT = UI.C.lateral
  F = UI.Base("OathboundVentana", LATERAL + 932, ALTO, "HIGH")
  F:SetPoint("CENTER")
  F:SetToplevel(true)
  -- en pantallas estrechas se encoge para que quepa entera
  local anchoP = UIParent:GetWidth() or 0
  if anchoP > 400 and anchoP < LATERAL + 932 + 20 then F:SetScale(anchoP / (LATERAL + 932 + 20)) end
  -- barra lateral
  local B = CreateFrame("Frame", nil, F); B:SetPoint("TOPLEFT"); B:SetPoint("BOTTOMLEFT"); B:SetWidth(LATERAL)
  UI.Redondo(B, LAT[1], LAT[2], LAT[3], 1, 6)
  F.lateral = B
  B.logo = B:CreateTexture(nil, "ARTWORK"); B.logo:SetSize(38, 38); B.logo:SetPoint("TOPLEFT", 12, -14); B.logo:SetTexture(UI.Icono()); F.logo = B.logo
  B.nombre = UI.Texto(B, "GameFontNormalLarge", 116); B.nombre:SetPoint("TOPLEFT", 56, -18); B.nombre:SetWordWrap(false); UI.LetraTitulo(B.nombre, 15); B.nombre:SetText("Oathbound")
  B.gremio = UI.Texto(B, "GameFontDisableSmall", 112); B.gremio:SetPoint("TOPLEFT", 57, -37); B.gremio:SetWordWrap(false)
  F.nav = {}
  for i, g in ipairs(Grupos()) do
    local b = CreateFrame("Button", nil, B); b:SetSize(LATERAL - 16, 34)
    UI.Redondo(b, UI.C.boton[1], UI.C.boton[2], UI.C.boton[3], 1, 5); b.hi = UI.ResalteDentro(b)
    b.t = UI.Texto(b, "GameFontNormal", 130); b.t:SetPoint("LEFT", 14, 0); b.t:SetWordWrap(false)
    b.texto = g[2]
    b.orden = i
    b:SetScript("OnClick", function(self) if self.vista then FL.Mostrar(ultimaDeCon[self.texto] or self.vista) end end)
    F.nav[g.id] = b
  end
  -- abajo: quién eres, tu puesto y tu prioridad; los oficiales, además, el reparto a un clic
  local t = CreateFrame("Button", nil, B); t:SetPoint("BOTTOMLEFT", 8, 8); t:SetPoint("BOTTOMRIGHT", -8, 8); t:SetHeight(58)
  UI.PanelPulsable(t, true)
  t.nombre = UI.Texto(t, "GameFontNormal", 82); t.nombre:SetPoint("TOPLEFT", 10, -11); t.nombre:SetWordWrap(false)
  t.puesto = UI.Texto(t, "GameFontDisableSmall", 82); t.puesto:SetPoint("TOPLEFT", 10, -32); t.puesto:SetWordWrap(false)
  t.pr = UI.Texto(t, "GameFontNormalLarge", 52); t.pr:SetPoint("TOPRIGHT", -10, -8); t.pr:SetJustifyH("RIGHT"); t.pr:SetWordWrap(false)
  t.prT = UI.Texto(t, "GameFontDisableSmall", 60); t.prT:SetPoint("TOPRIGHT", -10, -32); t.prT:SetJustifyH("RIGHT"); t.prT:SetWordWrap(false); t.prT:SetText(L["prioridad"])
  t:SetScript("OnClick", function() FL.VerFicha(FL.Yo()) end)
  UI.Tip(t, L["Tu ficha"], L["Tus datos, tu equipo y todos tus apuntes."])
  F.tarjeta = t
  F.repartir = UI.Boton(B, L["Repartir botín"], LATERAL - 16, 28, function() FL.AbrirReparto() end,
    L["Vuelve al reparto que tienes a medias. También con un clic en el icono del minimapa."])
  F.repartir:Destacar(true)
  F.repartir:SetPoint("BOTTOMLEFT", 8, 74)
  -- aviso de versión nueva: se ve desde cualquier sección
  F.verNueva = UI.Texto(B, "GameFontNormalSmall", LATERAL - 24); F.verNueva:SetPoint("BOTTOMLEFT", 12, 112)
  -- zona de la derecha
  F.zona = CreateFrame("Frame", nil, F); F.zona:SetPoint("TOPLEFT", LATERAL, 0); F.zona:SetPoint("BOTTOMRIGHT", 0, 0)
  F.cuerpo = CreateFrame("Frame", nil, F.zona); F.cuerpo:SetPoint("TOPLEFT", 1, -56); F.cuerpo:SetPoint("BOTTOMRIGHT", -1, 10)
  for _, v in pairs(vistas) do   -- vacías: cada una se llena en Preparar
    local c = CreateFrame("Frame", nil, F.cuerpo)
    c:SetAllPoints(v.entera and F.zona or F.cuerpo)   -- Inicio y Botín ocupan también la cabecera
    c:Hide()
    v.marco = c
  end
  -- cabecera, por encima de la vista (en Inicio y Botín va sobre el jefe en grande)
  local cab = CreateFrame("Frame", nil, F.zona); cab:SetPoint("TOPLEFT"); cab:SetPoint("TOPRIGHT"); cab:SetHeight(56)
  cab:SetFrameLevel((F.zona:GetFrameLevel() or 1) + 40)
  F.cab = cab
  F.cabFondo = UI.Fondo(F.zona, LAT[1], LAT[2], LAT[3], 1); F.cabFondo:ClearAllPoints(); F.cabFondo:SetPoint("TOPLEFT"); F.cabFondo:SetPoint("TOPRIGHT"); F.cabFondo:SetHeight(50)   -- título y pestañas de la sección
  F.cabVelo = cab:CreateTexture(nil, "BACKGROUND"); F.cabVelo:SetTexture("Interface\\Buttons\\WHITE8X8"); F.cabVelo:SetVertexColor(LAT[1], LAT[2], LAT[3], 0.72)   -- lo mismo en Botín, sobre el jefe
  F.cabVelo:SetPoint("TOPLEFT"); F.cabVelo:SetPoint("TOPRIGHT"); F.cabVelo:SetHeight(50)
  F.volver = UI.Boton(cab, L["< Volver"], 80, 24, function()   -- solo en una ficha: a la sección de la que se venía
    FL.Mostrar((vistaPrevia and vistaPrevia ~= "ficha") and vistaPrevia or "menu")
  end); F.volver:SetPoint("TOPLEFT", 16, -13)
  F.seccion = UI.Texto(cab, "GameFontNormalLarge", 260); F.seccion:SetWordWrap(false)
  UI.LetraTitulo(F.seccion, 20)
  F.hermanas = {}   -- las secciones del mismo grupo, como pestañas de texto
  F.aviso = UI.Texto(cab, "GameFontNormal", 480); F.aviso:SetPoint("TOPRIGHT", -80, -8); F.aviso:SetJustifyH("RIGHT"); F.aviso:SetHeight(34); F.aviso:SetJustifyV("MIDDLE")   -- hasta dos líneas
  F.estado = UI.Texto(F.zona, "GameFontNormalLarge", 800); F.estado:SetPoint("TOPLEFT", 20, -80)   -- solo sin hermandad
  F.aspa = UI.Aspa(cab, -10, -10); F.aspa:SetScript("OnClick", function() F:Hide() end)
  -- icono de información: la guía visual de la pantalla abierta
  F.info = UI.BotonIcono(cab, UI.CARPETA .. "Texturas\\Info", 26, function() FL.VerGuia() end); F.info:SetPoint("TOPRIGHT", -42, -10)
  UI.Tip(F.info, L["Cómo funciona esta pantalla"], L["Te enseña paso a paso cada zona y cada botón. Se puede saltar en cualquier momento."])
  -- mientras la ventana está abierta, el aviso de sincronización se actualiza solo (y la vista, cuando acaba de llegar algo)
  C_Timer.NewTicker(3, function()
    if not F:IsShown() or FL.modoPrueba then return end
    local ahora = FL.Sincronizando and FL.Sincronizando(true) or false
    if ahora ~= F.sincronizando then FL.Mostrar() end   -- F.sincronizando lo apunta quien pinta el aviso
  end)
end

-- Barra lateral: qué secciones hay para este jugador, cuál está abierta, y su tarjeta.
local function PintarLateral(cual)
  F.lateral.gremio:SetText(FL.ClaveGremio() and (FL.ClaveGremio():gsub("%-.*$", "")) or L["Sin hermandad"])
  local y = -78
  for _, g in ipairs(Grupos()) do
    local b = F.nav[g.id]
    b.vista = g[1]
    b:SetShown(g[1] ~= nil)
    if g[1] then
      local si = g.vistas[cual] == true or (cual == "ficha" and vistaPrevia ~= nil and g.vistas[vistaPrevia] == true)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", 8, y); y = y - 40
      b.activo = si
      local col = si and UI.C.brasa or UI.C.panel
      b:Colores(col[1], col[2], col[3], 1)
      b.t:SetText(b.texto)
    end
  end
  local hay = FL.G() ~= nil
  F.tarjeta:SetShown(hay)
  FL.PintarRepartir(FL.BotinPendiente())
  if not hay then return end
  local yo = FL.Yo()
  local j, c = FL.Jugador(yo), FL.Calcular()
  F.tarjeta.nombre:SetText(Pila(yo))
  F.tarjeta.puesto:SetText(j.puesto and (L["%d.º de %d"]):format(j.puesto, #c.filas) or L["Sin puntos"])
  F.tarjeta.pr:SetText(FL.Num(j.pr, 2))
end

-- «Repartir botín» solo ocupa sitio cuando hay algo a medias (o si se ha quitado el icono del minimapa, que es el otro acceso).
function FL.PintarRepartir(n)
  if not F or not rawget(F, "repartir") then return end
  F.repartir:SetText(n > 0 and (L["Repartir botín (%d)"]):format(n) or L["Repartir botín"])
  F.repartir:Destacar(n > 0)
  F.repartir:SetShown(FL.G() ~= nil and FL.EsOficial() and (n > 0 or not FL.op.minimapa) and true or false)
end

-- Confirmaciones y avisos de lo que haces en la ventana: salen unos segundos en su cabecera, no en el chat.
-- Con la ventana cerrada (comandos) sí van al chat, para que no se pierdan.
local nota, notaHasta = nil, 0
function FL.Nota(texto, malo)
  if not (F and F:IsShown()) then FL.Msg(texto) return end
  nota, notaHasta = UI.Color(malo and "ffff7f50" or "ffff8a3c", texto), GetTime() + 6
  F.aviso:SetText(nota)
  C_Timer.After(6.2, function()
    if GetTime() < notaHasta then return end
    nota = nil
    if F:IsShown() then FL.Mostrar() end
  end)
end

-- Pestañas que la cabecera ofrece junto al título: las secciones del mismo conjunto («con») a las que este jugador
-- puede entrar, con la actual marcada. Una sección suelta no tiene pestañas.
local function Hermanas(cual)
  local yo
  for _, p in ipairs(PESTANAS) do if p[1] == cual then yo = p end end
  local l = {}
  if yo and yo.con then
    for _, p in ipairs(PESTANAS) do
      if p.con == yo.con and Puede(p[3]) then l[#l + 1] = { p[1], p[2], activa = p[1] == cual } end
    end
  end
  if #l < 2 then l = {} end   -- una sola pestaña no es una pestaña
  return l
end

local function NombreSeccion(cual)
  if cual == "ficha" then return fichaSel and FL.Color(fichaSel) or "" end
  for _, p in ipairs(PESTANAS) do if p[1] == cual then return p.con or p[2] end end
  return ""
end

function FL.Mostrar(cual)
  if not FL.db then return end
  if FL.PrecargarObjetos then FL.PrecargarObjetos() end
  wipe(FL.cuadro)
  if not F then Construir() end
  UI.RepasarLetra()
  do
    local nueva = FL.VersionNueva and FL.VersionNueva()
    F.verNueva:SetText(nueva and UI.Color("ffffc44d", FL.VersionVisible(nueva) == FL.VERSION and L["Actualización disponible: descárgala en botin (Discord)"]
      or (L["Versión nueva %s: descárgala en botin (Discord)"]):format(FL.VersionVisible(nueva))) or "")
  end
  cual = cual or vistaActual or "menu"
  if not vistas[cual] then cual = "menu" end
  if cual ~= "ficha" then
    for _, p in ipairs(PESTANAS) do if p[1] == cual and not Puede(p[3]) then cual = "menu" end end
  end
  if cual ~= vistaActual then UI.CerrarGuia() end
  if cual ~= vistaActual and cual == "ficha" then vistaPrevia = vistaActual end
  for _, p in ipairs(PESTANAS) do if p[1] == cual and p.con then ultimaDeCon[p.con] = cual end end
  vistaActual = cual
  PintarLateral(cual)
  -- cabecera: «< Volver» solo en una ficha; en Inicio el sitio del título es de la próxima banda. En las demás, título y
  -- pestañas van siempre en el mismo punto, para que no salten al cambiar de una a otra
  F.estado:Hide()
  F.volver:SetShown(cual == "ficha")
  F.seccion:SetText(NombreSeccion(cual))
  F.seccion:SetShown(cual ~= "menu")
  F.cabFondo:SetShown(not vistas[cual].entera); F.cabVelo:SetShown(cual == "botin")
  F.seccion:ClearAllPoints(); F.seccion:SetPoint("LEFT", F.cab, "TOPLEFT", cual == "ficha" and 108 or 18, -25)
  local anchoT = math.min(260, math.floor((F.seccion:GetStringWidth() or 0) + 6))
  if anchoT < 20 then anchoT = 260 end
  F.seccion:SetWidth(anchoT)
  local x = 18 + anchoT + 18
  local hermanas = (cual ~= "menu" and cual ~= "ficha") and Hermanas(cual) or {}
  for i, p in ipairs(hermanas) do
    local b = F.hermanas[i]
    if not b then
      b = UI.Chip(F.cab, "", function(self) FL.Mostrar(self.vista) end)
      F.hermanas[i] = b
    end
    b.vista, b.texto = p[1], p[2]
    b:Activar(p.activa)
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", F.cab, "TOPLEFT", x, -13); b:Show()
    x = x + b.ancho + 6
  end
  for i = #hermanas + 1, #F.hermanas do F.hermanas[i]:Hide() end
  F.aviso:SetWidth(math.max(140, math.min(480, 932 - 80 - x - 12)))
  -- se apunta lo que se ha pintado: si no, un repintado a mitad de un envío dejaba el aviso puesto para siempre
  F.sincronizando = FL.Sincronizando and FL.Sincronizando(true) or false
  F.aviso:SetText((nota and GetTime() < notaHasta and nota) or (FL.modoPrueba and L["|cffffaa00MODO DE PRUEBA|r"]) or (F.sincronizando and UI.Color("ffc0c8d2", L["Sincronizando con la hermandad..."]))
    or (FL.LibroAtrasado and FL.LibroAtrasado() and UI.Color("ffffc44d", L["Libro sin poner al día: falta un oficial conectado"])) or "")
  Preparar(cual)
  for nombre, v in pairs(vistas) do v.marco:SetShown(nombre == cual) end
  if not FL.G() then
    F:Show()
    F.estado:SetText(L["No estás en una hermandad: Oathbound guarda un libro por hermandad."]); F.estado:Show()
    for _, v in pairs(vistas) do v.marco:Hide() end
    return
  end
  local v = vistas[cual]
  local ok, err = pcall(v.actualizar, v)
  if not ok then FL.Msg(L["Error al dibujar: "] .. tostring(err)); FL.Diag("dibujo", tostring(err)) end
  F:Show()
  -- la primera vez que se abre la ventana, la guía de Inicio sale sola (una vez y se puede saltar)
  if cual == "menu" and not FL.db.guiaVista and not FL.modoPrueba and FL.VerGuia then
    FL.db.guiaVista = true
    C_Timer.After(0.4, function() if F:IsShown() and vistaActual == "menu" then FL.VerGuia() end end)
  end
end
function FL.VistaActual() return vistaActual, F end

function FL.VerFicha(clave)
  if type(clave) ~= "string" then return end
  fichaSel = clave
  FL.Mostrar("ficha")
end

function FL.Alternar()
  if F and F:IsShown() then F:Hide() else FL.Mostrar() end
end

local pendienteRefresco, ultimoDibujo = nil, 0
local function Dibujar()
  pendienteRefresco = false
  ultimoDibujo = GetTime()
  wipe(FL.cuadro)
  if F and F:IsShown() then FL.Mostrar(vistaActual) end
  if FL.RefrescarReparto then FL.RefrescarReparto() end
end
-- Un clic se pinta al instante; si llegan muchos cambios seguidos (sync, objetos que carga el juego), se agrupan.
function FL.Refrescar(espera)
  if pendienteRefresco then return end
  pendienteRefresco = true
  local desde = GetTime() - ultimoDibujo
  C_Timer.After(espera or (desde > 0.25 and 0 or 0.25), Dibujar)
end

local objetosPendientes = false
FL.Evento("GET_ITEM_INFO_RECEIVED", function(id)
  -- Un objeto de banda del que ya se enseñaba el nombre y el nivel recordados: no hay nada nuevo que pintar
  -- (con el reparto abierto se repinta siempre: ahí cuenta también si la pieza es de tanque, que llega con el objeto)
  local rep = _G.OathboundReparto
  if type(id) == "number" and FL.ObjetoBanda and FL.ObjetoBanda(id) and FL.db and not (rep and rep:IsShown()) then
    local conocido = FL.NivelRecordado(id) ~= nil
    local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local nombre, _, _, ilvl = Info(id)
    if nombre and not FL.RecordarObjeto(id, nombre, ilvl) and conocido then return end
  end
  local rv = _G.OathboundReparto
  if objetosPendientes or not ((F and F:IsShown()) or (rv and rv:IsShown())) then return end
  objetosPendientes = true
  C_Timer.After(0.6, function() objetosPendientes = false; FL.Refrescar() end)
end)

-- Mayús+clic en un objeto con una casilla de objeto activa: pegar el enlace ahí.
local function Pegar(enlace)
  local foco = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
  if foco and enlace and F and foco == vistas.oficial.obj then foco:SetText(enlace); return true end
  local rv = _G.OathboundReparto
  if foco and rv and enlace and foco.GetParent then
    local p = foco:GetParent()
    for _ = 1, 6 do
      if p == rv then foco:SetText(enlace); return true end
      if not p or not p.GetParent then break end
      p = p:GetParent()
    end
  end
end
if hooksecurefunc then
  if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", Pegar) end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", Pegar) end
end
