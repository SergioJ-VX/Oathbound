-- Oathbound: pestaña Roster (solo oficiales). A la izquierda la gente por papel; a la derecha, qué falta y las decisiones sobre el elegido.

local _, FL = ...
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local L = FL.L
local UI = FL.UI
local H = FL.vistaAyuda

local est = { ambito = "20", sel = nil, plantilla = false, evento = nil }
local XD, AD = 572, 320      -- panel derecho: x y ancho

function FL.RosterAmbito(a) est.ambito = a; FL.Refrescar() end
function FL.RosterElegir(clave) est.sel = clave; FL.Refrescar() end

local function Papel(x, papel)
  papel = papel or x.papel
  if not papel then return UI.Color("ffff7f50", L["sin confirmar"]) end
  return FL.NOMBRE_PAPEL[papel]
end

local function Hacer(ok, err) if not ok and err then FL.Nota(err, true) end end

FL.vistas.roster = { construir = function(v, c)
  FL.vistaRoster = v
  -- ámbitos
  v.ambitos = {}
  for i, a in ipairs(FL.AMBITOS) do
    local b = UI.Boton(c, a[2], 108, 22, function() FL.RosterAmbito(a[1]) end)
    b:SetPoint("TOPLEFT", 8 + (i - 1) * 111, -6)
    v.ambitos[a[1]] = b
  end
  v.resumen = UI.Texto(c, "GameFontHighlightSmall", 540); v.resumen:SetPoint("TOPLEFT", 12, -32); v.resumen:SetWordWrap(false)
  UI.Columnas(c, -52, { { L["Jugador"], 40, 150 }, { L["Nivel"], 196, 40, "CENTER" }, { L["Papel"], 240, 102, "CENTER" }, { L["Plaza"], 346, 72, "CENTER" }, { L["Grupo"], 420, 46, "CENTER" }, { L["Equipo"], 470, 62, "CENTER" } }, 8, 530)
  v.lista = H.Lista(c, "OathboundRoster", function(d) return d.cab and 24 or 22 end, function(f)
    H.Resaltar(f)
    f.bg = UI.Fondo(f, 1, 1, 1, 0.03)
    f.cabT = UI.Texto(f, "GameFontNormal", 520); f.cabT:SetPoint("LEFT", 10, 0); f.cabT:SetWordWrap(false)
    f.on = f:CreateTexture(nil, "ARTWORK"); f.on:SetSize(8, 8); f.on:SetPoint("LEFT", 1, 0); f.on:SetTexture("Interface\\Buttons\\WHITE8X8")
    f.clase = f:CreateTexture(nil, "ARTWORK"); f.clase:SetSize(16, 16); f.clase:SetPoint("LEFT", 12, 0)
    f.cols = {}
    for i, x in ipairs({ { 32, 150 }, { 188, 40 }, { 232, 102 }, { 338, 72 }, { 412, 46 }, { 462, 62 } }) do
      f.cols[i] = UI.Texto(f, "GameFontHighlightSmall", x[2]); f.cols[i]:SetPoint("LEFT", x[1], 0); f.cols[i]:SetWordWrap(false); if i > 1 then f.cols[i]:SetJustifyH("CENTER") end
    end
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnClick", function(self, boton)
      if not self.clave then return end
      if boton == "RightButton" then FL.VerFicha(self.clave) else FL.RosterElegir(self.clave) end
    end)
  end, function(f, d)
    f.clave = d.x and d.x.clave
    f.cabT:SetShown(d.cab ~= nil); f.on:SetShown(d.x ~= nil); f.clase:SetShown(d.x ~= nil)
    for _, t in ipairs(f.cols) do t:SetShown(d.x ~= nil) end
    UI.FilaTitulo(f, d.cab ~= nil)
    if d.cab then
      f.cabT:SetText(d.cab)
      return
    end
    local x = d.x
    UI.PintarFila(f.bg, est.sel == x.clave, 0.03)
    f.on:SetVertexColor(x.conectado and 0.3 or 0.3, x.conectado and 0.85 or 0.3, x.conectado and 0.4 or 0.3, 1)
    UI.PonerIconoClase(f.clase, x.clase)
    f.cols[1]:SetText(UI.Color(FL.ColorClase(x.clase), FL.Corto(x.clave)))
    f.cols[2]:SetText(x.nivelOk and tostring(x.nivel) or UI.Color("ffffc44d", x.nivel))
    -- en «Raid de 20», quien cambia de papel en la de 10 lo lleva escrito al lado
    local otro10 = est.ambito == "20" and x.papelGrupo and x.papelGrupo ~= x.papel and not x.propuesto
    f.cols[3]:SetText(Papel(x, x.papelAqui) .. (otro10 and UI.Color("ffffc44d", (L[" · 10: %s"]):format(FL.NOMBRE_PAPEL[x.papelGrupo]))
      or (x.segundo and UI.Color("ffb4bdc9", " / " .. FL.NOMBRE_PAPEL[x.segundo]) or "")))
    f.cols[4]:SetText(x.plaza and UI.Color(FL.PLAZA_COLOR[x.plaza], FL.PLAZA_NOMBRE[x.plaza]) or (x.invitado and UI.Color("ffb4bdc9", L["invitado"]) or UI.Color("ffb4bdc9", "-")))
    f.cols[5]:SetText(x.grupo and (x.propuesto and UI.Color("ffb4bdc9", x.grupo) or x.grupo) or UI.Color("ffb4bdc9", "-"))
    f.cols[6]:SetText(x.ilvl and UI.Color(x.equipoBajo and "ffff7f50" or "ffffffff", FL.Num(x.ilvl, 1)) or UI.Color("ffb4bdc9", "?"))
  end)
  H.Ancla(v.lista.s, 8, -72, -(900 - 540), 8, 530)
  v.vacio = UI.Texto(c, "GameFontHighlight", 500); v.vacio:SetPoint("TOPLEFT", 20, -74)
  v.accion = UI.Boton(c, L["Abrir el Calendario"], 170, 24, function() if est.accion then est.accion() end end); v.accion:SetPoint("TOPLEFT", 20, -122)
  -- pasar de una banda del calendario a otra
  local function Mover(n) return function()
    local l = FL.EventosProximos()
    local i = 1
    for k, x in ipairs(l) do if x.id == est.evento then i = k end end
    local x = l[math.max(1, math.min(#l, i + n))]
    est.evento = x and x.id; FL.Refrescar()
  end end
  v.antes = UI.Boton(c, "<", 24, 18, Mover(-1)); v.antes:SetPoint("TOPLEFT", 506, -31)
  v.luego = UI.Boton(c, ">", 24, 18, Mover(1)); v.luego:SetPoint("TOPLEFT", 532, -31)

  -- panel derecho, arriba: qué falta
  local p = CreateFrame("Frame", nil, c); p:SetPoint("TOPLEFT", XD, -6); p:SetSize(AD, 306)
  UI.Panel(p)
  v.panFalta = p
  v.cab = UI.Cabecera(p, L["Qué falta"]); v.cab:SetPoint("TOPLEFT", 4, -4); v.cab:SetPoint("TOPRIGHT", -4, -4)
  v.editar = UI.Boton(p, L["Cambiar plantilla"], 124, 20, function() est.plantilla = not est.plantilla; FL.Refrescar() end,
    L["Muestra los botones - y + para cambiar cuántos quieres de cada papel. Lo guarda como regla de la hermandad."])
  v.editar:SetPoint("TOPRIGHT", -8, -5)
  v.barras = {}
  for i, k in ipairs({ "tank", "heal", "dps", "reserva" }) do
    local y = -34 - (i - 1) * 23
    local b = { nombre = UI.Texto(p, "GameFontHighlightSmall", 66), barra = UI.Barra(p, 100, 10), n = UI.Texto(p, "GameFontHighlightSmall", 40), falta = UI.Texto(p, "GameFontHighlightSmall", 88) }
    b.nombre:SetPoint("TOPLEFT", 10, y); b.barra:SetPoint("TOPLEFT", 78, y - 1); b.n:SetPoint("TOPLEFT", 184, y); b.falta:SetPoint("TOPLEFT", 226, y); b.falta:SetWordWrap(false)
    b.nombre:SetText(k == "reserva" and L["Reserva"] or FL.PAPEL_PLURAL[k])
    local function Paso(n) return function()
      local tam = est.ambito == "20" and "20" or "10"
      local clave = FL.PLANTILLA[tam][k]
      if clave then Hacer(FL.PlantillaCambiar(clave, FL.Plantilla(clave) + n)) end
    end end
    b.menos = UI.Boton(p, "-", 24, 18, Paso(-1)); b.menos:SetPoint("TOPLEFT", 240, y + 3)
    b.mas = UI.Boton(p, "+", 24, 18, Paso(1)); b.mas:SetPoint("TOPLEFT", 268, y + 3)
    v.barras[k] = b
  end
  v.ilvlT = UI.Texto(p, "GameFontHighlightSmall", 220); v.ilvlT:SetPoint("TOPLEFT", 10, -128); v.ilvlT:SetWordWrap(false)
  v.ilvlMenos = UI.Boton(p, "-", 24, 18, function() Hacer(FL.PlantillaCambiar("rIlvl", FL.Plantilla("rIlvl") - 1)) end); v.ilvlMenos:SetPoint("TOPLEFT", 240, -125)
  v.ilvlMas = UI.Boton(p, "+", 24, 18, function() local n = FL.Plantilla("rIlvl"); Hacer(FL.PlantillaCambiar("rIlvl", n == 0 and 50 or n + 1)) end,
    L["Quien tenga ficha y esté por debajo sale como no listo. 0 = no se mira."]); v.ilvlMas:SetPoint("TOPLEFT", 268, -125)
  v.avisos = UI.Texto(p, "GameFontHighlightSmall", 300); v.avisos:SetPoint("TOPLEFT", 10, -146); v.avisos:SetSpacing(2)
  v.cobT = UI.Texto(p, "GameFontNormalSmall", 300); v.cobT:SetPoint("TOPLEFT", 10, -208); v.cobT:SetText(L["Clases que cubren cada cosa"])
  v.cob = {}
  for i, cb in ipairs(FL.COBERTURA) do
    local f = CreateFrame("Frame", nil, p); f:SetSize(156, 15)
    f:SetPoint("TOPLEFT", 10 + ((i - 1) % 2) * 158, -226 - math.floor((i - 1) / 2) * 15)
    f:EnableMouse(true)
    f.t = UI.Texto(f, "GameFontHighlightSmall", 156); f.t:SetPoint("LEFT", 0, 0); f.t:SetWordWrap(false)
    f:SetScript("OnEnter", function(self)
      if not self.d then return end
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine(self.d.texto, 1, 0.54, 0.24)
      local l = {}
      for _, cl in ipairs(self.d.clases) do l[#l + 1] = UI.Color(FL.ColorClase(cl), FL.NombreClase(cl)) end
      GameTooltip:AddLine(table.concat(l, ", ") .. ": " .. self.d.n, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    v.cob[i] = f
  end

  -- panel derecho, centro: el elegido
  local e = CreateFrame("Frame", nil, c); e:SetPoint("TOPLEFT", XD, -318); e:SetSize(AD, 132)
  UI.Panel(e)
  v.panElegido = e
  v.nombre = UI.Texto(e, "GameFontNormal", 300); v.nombre:SetPoint("TOPLEFT", 10, -8); v.nombre:SetWordWrap(false)
  v.ed = CreateFrame("Frame", nil, e); v.ed:SetPoint("TOPLEFT", 0, -26); v.ed:SetPoint("BOTTOMRIGHT", 0, 0)
  local function Fila(i, titulo, opciones, campo, ancho)
    local y = -1 - (i - 1) * 21
    local t = UI.Texto(v.ed, "GameFontNormalSmall", 50); t:SetPoint("TOPLEFT", 8, y - 4); t:SetText(titulo); t:SetWordWrap(false)
    local bs, x0 = {}, 59
    for n, o in ipairs(opciones) do
      local b = UI.Boton(v.ed, o[2], type(ancho) == "table" and ancho[n] or ancho, 20, function()
        if not est.sel then return end
        local a = FL.PlazaDe(est.sel)[campo]
        local cambios = { [campo] = a ~= o[1] and o[1] or false }
        if campo == "grupo" then
          -- los grupos eran una propuesta: primero se fija entera y luego se aplica el cambio
          local x = est.x
          if x and x.propuesto then FL.RosterRepartir(); cambios.grupo = x.grupo ~= o[1] and o[1] or false end
        end
        if campo == "plaza" and est.ambito == "evento" and (o[1] == "fijo" or o[1] == "reserva") then
          -- en «Próxima banda» Fijo y Reserva son el sitio en ESA raid; la plaza del roster se cambia en «Raid de 20»
          local ev = FL.AnalizarRoster("evento", est.evento).evento
          if ev then Hacer(FL.SitioEnRaid(ev.id, est.sel, o[1] == "reserva")) end
          FL.Refrescar()
          return
        end
        Hacer(FL.RosterCambiar(est.sel, cambios))
      end)
      b.nombreBoton = o[2]
      UI.Tip(b, o[2], campo == "papelGrupo" and L["Su papel en el grupo de 10, si es distinto del de la raid de 20 (por ejemplo, un guerrero que tanquea la de 10 y va de daño en la de 20). Sin elegir, vale el de la raid de 20."]
        or L["Pulsa para elegirlo. Si ya está elegido (en naranja), pulsar otra vez lo quita."])
      b:SetPoint("TOPLEFT", x0, y); x0 = x0 + (type(ancho) == "table" and ancho[n] or ancho) + 2
      bs[o[1]] = b
    end
    return bs
  end
  local pl, pa = {}, {}
  for _, z in ipairs(FL.PLAZAS_ORDEN) do pl[#pl + 1] = { z, FL.PLAZA_NOMBRE[z] } end
  for _, z in ipairs(FL.PAPELES) do pa[#pa + 1] = { z, FL.NOMBRE_PAPEL[z] } end
  v.bs = { plaza = Fila(1, L["Plaza"], pl, "plaza", { 44, 66, 68, 72 }), papel = Fila(2, L["Papel"], pa, "papel", 80), segundo = Fila(3, L["También"], pa, "segundo", 80),
    papelGrupo = Fila(4, L["En 10"], pa, "papelGrupo", 80), grupo = Fila(5, L["Grupo"], { { "A", "A" }, { "B", "B" } }, "grupo", 80) }

  -- abajo: acciones
  v.proponer = UI.Boton(c, L["Rellenar huecos"], 157, 24, function()
    local n, err = FL.RosterProponer()
    if not n then FL.Nota(err, true) else FL.Nota(n == 0 and L["Nadie nuevo que colocar: hace falta ser 60 y tener el papel confirmado."] or (L["Colocados: %d. Cámbialo con el ratón si no te convence."]):format(n)) end
  end, L["Da plaza de fijo o de reserva a quien ya es 60, tiene papel conocido y aún no has decidido, hasta completar la plantilla. No toca a quien ya tiene plaza."])
  v.proponer:SetPoint("TOPLEFT", XD, -456)
  v.repartir = UI.Boton(c, L["Repartir en dos de 10"], 157, 24, function()
    local a, b = FL.RosterRepartir()
    if not a then FL.Nota(b, true) else FL.Nota((L["Grupo A: %d · Grupo B: %d"]):format(a, b)); FL.RosterAmbito("A") end
  end, L["Fija el reparto de fijos y reserva en dos grupos de 10, completando primero el A si no hay para los dos. Rehace los grupos que hubiera."])
  v.repartir:SetPoint("TOPLEFT", XD + 163, -456)
  v.anuncio = UI.Caja(c, 306, L["Texto de reclutamiento con lo que falta: haz clic y cópialo con Ctrl+C."]); v.anuncio:SetPoint("TOPLEFT", XD + 8, -484)
  v.anuncio:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  v.anuncio:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0); self:SetCursorPosition(0) end)
  v.anuncio:HookScript("OnEnter", function(self) if v.textoAnuncio then GameTooltip:AddLine(v.textoAnuncio, 1, 1, 1, true); GameTooltip:Show() end end)   -- entero, que en la caja no cabe
end, actualizar = function(v)
  local R = FL.AnalizarRoster(est.ambito, est.evento)
  local deDiez = est.ambito == "A" or est.ambito == "B"
  local admin = FL.EsAdmin()
  for k, b in pairs(v.ambitos) do b:Destacar(k == est.ambito) end
  -- lista
  local datos, presentes = {}, {}
  local function Bloque(titulo, l)
    if #l == 0 then return end
    datos[#datos + 1] = { cab = titulo }
    for _, x in ipairs(l) do datos[#datos + 1] = { x = x }; presentes[x.clave] = x end
  end
  for _, p in ipairs(FL.PAPELES) do
    local P = R.por[p]
    local l = {}
    for _, t in ipairs({ P.fijos, P.reserva, P.prueba }) do for _, x in ipairs(t) do l[#l + 1] = x end end
    Bloque(FL.PAPEL_PLURAL[p] .. UI.Color("ffc0c8d2", P.objetivo and ("  %d/%d"):format(#P.fijos, P.objetivo) or ("  " .. #P.fijos)), l)
  end
  Bloque(L["Papel sin confirmar"] .. UI.Color("ffc0c8d2", "  " .. #R.sinPapel), R.sinPapel)
  Bloque(((est.ambito == "20") and L["Sin decidir"] or L["Con plaza y sin grupo"]) .. UI.Color("ffc0c8d2", "  " .. #R.candidatos), R.candidatos)
  Bloque(L["Subiendo de nivel"] .. UI.Color("ffc0c8d2", "  " .. #R.subiendo), R.subiendo)
  if R.enReserva then Bloque(L["En reserva"] .. UI.Color("ffc0c8d2", "  " .. #R.enReserva), R.enReserva) end
  if R.noVan then Bloque(L["No van"] .. UI.Color("ffc0c8d2", "  " .. #R.noVan), R.noVan) end
  if R.ausentes and not R.sinGrupo and (R.evento or est.ambito == "ahora") then Bloque((est.ambito == "ahora" and L["Fijos que no están"] or L["Fijos sin apuntar"]) .. UI.Color("ffc0c8d2", "  " .. #R.ausentes), R.ausentes) end
  Bloque(L["No cuentan"] .. UI.Color("ffc0c8d2", "  " .. #R.fuera), R.fuera)
  v.lista:Poner(datos)
  FL.cuadro.filasRoster = datos
  -- vista sin gente: se dice por qué y qué hacer
  local aviso, texto = nil, nil
  est.accion = nil
  if #datos == 0 then
    aviso = R.vacio or (est.ambito == "20" and L["Leyendo la hermandad..."]) or (est.ambito == "A" and L["Para ver los grupos de 10, da antes plaza de fijo o reserva en «Raid de 20»."])
      or L["El grupo B está vacío: con la gente que tiene plaza solo sale el A."]
    if est.ambito == "evento" then texto = L["Abrir el Calendario"]; est.accion = function() FL.Mostrar("calendario") end
    elseif est.ambito ~= "20" then texto = L["Ver la Raid de 20"]; est.accion = function() FL.RosterAmbito("20") end end
  end
  v.vacio:SetText(aviso or "")
  v.accion:SetShown(texto ~= nil); v.accion:SetText(texto or "")
  -- resumen
  local res = { R.objetivo and (L["%d de %d plazas"]):format(R.fijos, R.objetivo) or (L["%d jugadores"]):format(R.fijos) }
  if est.ambito == "20" then
    res[#res + 1] = (L["reserva %d de %d"]):format(R.reserva, R.objetivoReserva)
    res[#res + 1] = (L["%d sin decidir"]):format(#R.candidatos + #R.sinPapel)
    res[#res + 1] = (L["%d subiendo de nivel"]):format(#R.subiendo)
  elseif deDiez then
    if R.propuesta and R.fijos > 0 then res[#res + 1] = UI.Color("ffffc44d", L["propuesta: pulsa «Repartir en dos de 10» para fijarla"]) end
  elseif R.evento then
    local dias = math.floor((R.evento.cuando - time()) / 86400)
    res[1] = FL.TextoEvento(R.evento) .. (dias >= 1 and "  ·  " .. (dias == 1 and L["falta 1 día"] or (L["faltan %d días"]):format(dias)) or "") .. "  ·  " .. (L["van %d"]):format(R.fijos)
  end
  if R.vacio and (R.sinGrupo or not R.evento) then res = {} end
  local varias = R.eventos and #R.eventos > 1
  v.resumen:SetWidth(varias and 488 or 540)
  v.antes:SetShown(varias); v.luego:SetShown(varias)
  if varias then v.antes:SetEnabled(R.indice > 1); v.luego:SetEnabled(R.indice < #R.eventos) end
  v.resumen:SetText(table.concat(res, "  ·  "))
  -- barras
  local editable = admin and R.objetivo ~= nil and (est.ambito == "20" or deDiez)
  if not editable then est.plantilla = false end
  v.editar:SetShown(editable)
  v.editar:SetText(est.plantilla and L["Listo"] or L["Cambiar plantilla"])
  for k, b in pairs(v.barras) do
    local n, obj
    if k == "reserva" then n, obj = R.reserva, R.objetivoReserva else n, obj = #R.por[k].fijos, R.por[k].objetivo end
    local ver = k ~= "reserva" or obj ~= nil
    b.nombre:SetShown(ver); b.barra:SetShown(ver); b.n:SetShown(ver)
    b.barra:Poner(obj and obj > 0 and n / obj or 0)
    b.n:SetText(obj and (n .. "/" .. obj) or tostring(n))
    b.falta:SetShown(ver and not est.plantilla)
    b.falta:SetText(not obj and "" or (n < obj and UI.Color("ffff7f50", (L["faltan %d"]):format(obj - n)) or (n > obj and UI.Color("ffffc44d", (L["sobran %d"]):format(n - obj)) or UI.Color("ff66d19e", L["completo"]))))
    b.menos:SetShown(ver and est.plantilla); b.mas:SetShown(ver and est.plantilla)
  end
  local il = FL.Plantilla("rIlvl")
  v.ilvlT:SetText(L["Nivel de objeto mínimo"] .. ": " .. (il > 0 and il or UI.Color("ffb4bdc9", L["sin mínimo"])))
  v.ilvlMenos:SetShown(est.plantilla); v.ilvlMas:SetShown(est.plantilla)
  local av = {}
  for i, t in ipairs(R.avisos) do if i <= 5 then av[#av + 1] = UI.Color("ffffc44d", t) end end
  if R.sinGrupo or (R.eventos and not R.evento) then av[1] = UI.Color("ffb4bdc9", R.sinGrupo and L["Sin grupo todavía."] or L["Sin banda programada."]) end
  v.avisos:SetText(#av > 0 and table.concat(av, "\n") or UI.Color("ff66d19e", L["Sin avisos."]))
  for i, f in ipairs(v.cob) do
    local d = R.cobertura[i]
    f.d = d
    f.t:SetText(UI.Color(d.n > 0 and "ff66d19e" or "ffff7f50", d.n .. "  ") .. UI.Color(d.n > 0 and "ffffffff" or "ffc0c8d2", d.texto))
  end
  -- elegido
  local x = est.sel and presentes[est.sel]
  est.x = x
  if not x then est.sel = nil end
  v.ed:SetShown(x ~= nil and not x.invitado)
  if x then
    local d = FL.PlazaDe(x.clave)
    v.nombre:SetText(UI.Color(FL.ColorClase(x.clase), FL.Corto(x.clave)) .. UI.Color("ffc0c8d2", ("  %s %s"):format(FL.NombreClase(x.clase), x.nivel)))
    local puede = FL.PUEDE_PAPEL[x.clase or ""] or {}
    local insEv = est.ambito == "evento" and R.evento and R.evento.inscritos[x.clave]
    for campo, bs in pairs(v.bs) do
      for k, b in pairs(bs) do
        local marcado = d[campo] == k or (campo == "papel" and not d.papel and x.papel == k) or (campo == "papelGrupo" and not d.papelGrupo and x.papel == k) or (campo == "grupo" and x.propuesto and x.grupo == k)
        if campo == "plaza" and est.ambito == "evento" and (k == "fijo" or k == "reserva") then
          -- en «Próxima banda» estos dos botones dicen dónde está en ESA raid
          local enReserva = insEv and (insEv.porOficial or insEv.estado == "reserva")
          marcado = insEv and insEv.estado ~= "no" and ((k == "reserva") == (enReserva and true or false))
        end
        b:Destacar(marcado and true or false)   -- el elegido, en brasa; pulsarlo otra vez lo quita
        if campo == "papel" or campo == "papelGrupo" then b:SetEnabled(puede[k] == true)
        elseif campo == "segundo" then b:SetEnabled(puede[k] == true and x.papel ~= k)
        elseif campo == "grupo" then b:SetEnabled(d.plaza ~= "fuera") end
      end
    end
  else v.nombre:SetText(UI.Color("ffb4bdc9", L["Pulsa en alguien de la lista para darle plaza."])) end
  if not v.anuncio:HasFocus() then
    v.textoAnuncio = FL.RosterAnuncio(est.ambito == "20" and R or nil) or L["Plantilla de 20 completa."]
    v.anuncio:SetText(v.textoAnuncio); v.anuncio:SetCursorPosition(0)   -- que se lea desde el principio
  end
end }
