-- Oathbound: «Copiar para Discord». El oficial copia el comando /raid ya escrito, con las raids del calendario y sus
-- apuntados dentro, y en el Discord de la hermandad solo pega y envía. Un addon no puede conectarse a internet ni tocar el portapapeles: el Ctrl + C lo
-- tiene que pulsar la persona, así que la ventana solo enseña las teclas y se da cuenta de cuándo lo ha hecho.
local _, FL = ...
local L, UI = FL.L, FL.UI
local time = FL.Tiempo   -- la hora del servidor (Nucleo.lua)
local COMANDO = "/raid datos:"
local COMODO = 1990   -- lo que Discord deja pegar en el chat sin Nitro (2000)

local ABC = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local function Base64(s)
  local r = {}
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    for j = 1, (c and 4) or (b and 3) or 2 do
      local v = math.floor(n / 64 ^ (4 - j)) % 64
      r[#r + 1] = ABC:sub(v + 1, v + 1)
    end
  end
  return table.concat(r)
end
-- 14 bits por letra: ideogramas desde U+4E00 (siempre 3 bytes). Más de la mitad de corto, para cuando hay muchos apuntados.
local function Ideogramas(s)
  local r, resto, bits = {}, 0, 0
  local function Pon(v)
    v = v + 0x4E00
    r[#r + 1] = string.char(224 + math.floor(v / 4096), 128 + math.floor(v / 64) % 64, 128 + v % 64)
  end
  for i = 1, #s do
    resto = resto * 256 + s:byte(i); bits = bits + 8
    if bits >= 14 then
      local p = 2 ^ (bits - 14)
      Pon(math.floor(resto / p)); resto = resto % p; bits = bits - 14
    end
  end
  if bits > 0 then Pon(resto * 2 ^ (14 - bits)) end
  return table.concat(r), #r
end
local function Suma(s)
  local a, b = 1, 0
  for i = 1, #s do a = (a + s:byte(i)) % 65521; b = (b + a) % 65521 end
  return ("%x-%x"):format(b, a)
end
-- En base 36, lo que lee parseInt(x, 36)
local function B36(n)
  local r = ""
  repeat local v = n % 36; r = ("0123456789abcdefghijklmnopqrstuvwxyz"):sub(v + 1, v + 1) .. r; n = (n - v) / 36 until n == 0
  return r
end
-- El comando entero y cuántas letras ocupa.
local function Corriente(texto) local b = Base64(texto); local t = COMANDO .. "OB1." .. b .. "." .. Suma(b); return t, #t end
local function Denso(texto)
  local c, n = Ideogramas(texto); local suma = Suma(texto)
  return COMANDO .. "OB2." .. c .. "." .. suma, #COMANDO + 5 + n + #suma
end
local function Plano(s) return (tostring(s or ""):gsub("%c", " ")) end

-- Texto para /raid y un resumen { raids, apuntados }. Solo lo confirmado por oficiales (nada prestado, ver FL.Eventos).
-- nil si no hay ninguna raid por jugar. Lo tercero es la lista de textos que hay que pegar: uno, o varios si no cabe en
-- un mensaje. Cada uno vale por sí solo; en Discord se juntan.
function FL.TextoDiscord()
  local ahora = time()
  local c = FL.Calcular()
  local lista = {}
  for _, x in ipairs(FL.EventosProximos(true, true)) do
    if (x.cuando or 0) > ahora - 6 * 3600 then lista[#lista + 1] = x end
  end
  local anuladas = {}
  for _, e in ipairs(c.lista) do
    if e.k == "evento" and not e.x and c.anuladas[e.id] and (e.l or 0) > ahora - 6 * 3600 then anuladas[#anuladas + 1] = "A\t" .. e.id end
  end
  -- de la raid i a la j; de la i, solo los apuntados del d al h (todos si no se dice)
  -- papel de cada uno, como en el Roster: el que puso un oficial o, si no, el de su ficha; en la de 10, el de su grupo
  local LETRA_PAPEL, papelDe = { tank = "t", heal = "h", dps = "d" }, nil
  local function Papeles(clave)
    if not papelDe then
      papelDe = {}
      if FL.RosterGente then for _, p in ipairs((FL.RosterGente())) do papelDe[p.clave] = p end end
    end
    local p = papelDe[clave]
    if not p or not p.papel or p.fuente == "clase" then return nil end   -- cazador, mago, pícaro o brujo sin papel puesto: ya salen de daño
    local p20 = LETRA_PAPEL[p.papel]
    local dec = FL.PlazaDe and FL.PlazaDe(clave)
    return p20, (dec and LETRA_PAPEL[dec.papelGrupo or ""]) or p20   -- «En 10» vale tenga o no grupo asignado
  end
  local function Montar(i1, i2, notas, d, h)
    local cab, gente, num, out = { ("C\t%d\t%d"):format(c.corte or 0, ahora) }, {}, {}, {}
    local roles = {}
    local raids, apuntados = 0, 0
    for i = i1, i2 do
      local x = lista[i]
      local base = tonumber(x.id:match("#(%d+)#%d+$")) or 0
      out[#out + 1] = table.concat({ "E", x.id, x.editado or 0, x.cuando or 0, x.plazas or 0, x.cancelado and 1 or 0, Plano(x.banda), Plano(x.nota) }, "\t")
      if not x.cancelado then
        raids = raids + 1
        local claves = {}
        for clave in pairs(x.inscritos) do claves[#claves + 1] = clave end
        table.sort(claves)
        if d then
          local l = {}
          for k = d, math.min(h, #claves) do l[#l + 1] = claves[k] end
          claves = l
        end
        local breves = { s = {}, r = {}, n = {} }   -- sin nota van juntos, una línea por respuesta: ocupa la mitad
        for _, clave in ipairs(claves) do
          local s = x.inscritos[clave]
          if not num[clave] then
            local m = FL.roster and FL.roster[clave]
            gente[#gente + 1] = table.concat({ "N", Plano(clave), m and m.clase or "", not FL.EnHermandad(clave) and 0 or nil }, "\t")
            num[clave] = #gente
            local p20, p10 = Papeles(clave)
            if p20 then roles[#roles + 1] = table.concat({ "R", Plano(clave), p20, p10 }, "\t") end
          end
          if s.estado ~= "no" and FL.EnHermandad(clave) then apuntados = apuntados + 1 end
          local z, dif, nota = (s.porOficial and "r") or (s.estado or ""):sub(1, 1), (s.t or base) - base, notas and Plano(s.nota) or ""
          if nota == "" and breves[z] and dif >= 0 then breves[z][#breves[z] + 1] = B36(num[clave]) .. "." .. B36(dif)
          else out[#out + 1] = table.concat({ "I", num[clave], z, dif, nota }, "\t") end
        end
        for _, z in ipairs({ "s", "r", "n" }) do
          if #breves[z] > 0 then out[#out + 1] = "S\t" .. z .. "\t" .. table.concat(breves[z], "\t") end
        end
      end
    end
    for _, t in ipairs(gente) do cab[#cab + 1] = t end
    for _, t in ipairs(roles) do cab[#cab + 1] = t end
    for _, t in ipairs(out) do cab[#cab + 1] = t end
    if i1 == 1 and (d or 1) == 1 then for _, t in ipairs(anuladas) do cab[#cab + 1] = t end end
    return table.concat(cab, "\n"), { raids = raids, apuntados = apuntados }
  end
  if #lista == 0 and #anuladas == 0 then return nil end
  local con, r = Montar(1, #lista, true)
  local sin = Montar(1, #lista, false)
  -- el formato corriente y, si no cabe, el denso; las notas son lo primero que sobra
  for _, x in ipairs({ { Corriente, con }, { Corriente, sin }, { Denso, con }, { Denso, sin } }) do
    local t, n = x[1](x[2])
    if n <= COMODO then return t, r, { t } end
  end
  -- ni así cabe en un mensaje: varias partes. Cada una lleva todas las raids seguidas que caben; una raid que no cabe sola se
  -- reparte entre varias.
  local function Mayor(desde, hasta, Hacer)   -- el mayor n de [desde, hasta] cuyo texto cabe; nil si ninguno
    local mejor
    while desde <= hasta do
      local m = math.floor((desde + hasta) / 2)
      if select(2, Denso(Hacer(m))) <= COMODO then mejor = m; desde = m + 1 else hasta = m - 1 end
    end
    return mejor
  end
  local partes, i = {}, 1
  while i <= #lista do
    local fin = Mayor(i, #lista, function(m) return (Montar(i, m, false)) end)
    if fin then
      partes[#partes + 1] = (Denso((Montar(i, fin, false)))); i = fin + 1
    else
      local total, d = 0, 1
      for _ in pairs(lista[i].inscritos) do total = total + 1 end
      repeat
        local h = Mayor(d, total, function(m) return (Montar(i, i, false, d, m)) end) or d
        partes[#partes + 1] = (Denso((Montar(i, i, false, d, h)))); d = h + 1
      until d > total
      i = i + 1
    end
  end
  return partes[1], r, partes
end

-------------------------------------------------------------------------------
-- La ventana
-------------------------------------------------------------------------------
local V
-- Una tecla dibujada, que se hunde y se enciende al pulsarla de verdad.
local function Tecla(padre, texto, ancho)
  local base = CreateFrame("Frame", nil, padre); base:SetSize(ancho, 58)
  UI.Redondo(base, 0.10, 0.12, 0.15, 1, 7, true)
  local cara = CreateFrame("Frame", nil, base); cara:SetSize(ancho - 6, 48); cara:SetPoint("TOP", 0, -3)
  UI.Redondo(cara, UI.C.boton[1], UI.C.boton[2], UI.C.boton[3], 1, 5)
  local t = UI.Texto(cara, "GameFontNormalLarge"); t:SetPoint("CENTER"); t:SetJustifyH("CENTER"); UI.LetraTitulo(t, 22); t:SetText(texto)
  base.cara = cara
  function base:Pulsada(si, color)
    if self.estaba == si and self.color == color then return end
    self.estaba = si; self.color = color
    local k = color or (si and UI.C.brasa) or UI.C.boton
    cara:Colores(k[1], k[2], k[3], 1)
    cara:ClearAllPoints(); cara:SetPoint("TOP", 0, si and -7 or -3)
  end
  return base
end
-- Número de paso y título
local function Paso(padre, n, texto, y)
  local c = CreateFrame("Frame", nil, padre); c:SetSize(28, 28); c:SetPoint("TOPLEFT", 20, y)
  UI.Redondo(c, UI.C.brasa[1], UI.C.brasa[2], UI.C.brasa[3], 1, 5)
  c.n = UI.Texto(c, "GameFontNormal"); c.n:SetPoint("CENTER"); c.n:SetJustifyH("CENTER"); c.n:SetText(UI.Color("ffffffff", n))
  c.t = UI.Texto(padre, "GameFontNormal", 340); c.t:SetPoint("LEFT", c, "RIGHT", 12, 0); c.t:SetWordWrap(false); UI.LetraTitulo(c.t, 15); c.t:SetText(texto)
  return c
end

local function Pintar()
  local hecho = V.copiado
  local verde = UI.C.verde
  V.p1:Colores(unpack(hecho and { verde[1] * 0.6, verde[2] * 0.6, verde[3] * 0.6 } or UI.C.brasa))
  V.p2:Colores(unpack(hecho and UI.C.brasa or UI.C.boton))
  V.p1.t:SetText(hecho and UI.Color("ff66d19e", L["¡Copiado!"]) or L["Pulsa estas dos teclas a la vez"])
  V.abajo:SetAlpha(hecho and 1 or 0.35)
  V.otra:SetShown(hecho)
  local quedan = V.parte < #V.partes
  V.otra:SetText(quedan and (L["Siguiente parte (%d de %d)"]):format(V.parte + 1, #V.partes) or L["Copiar otra vez"]); V.otra:Destacar(quedan)
  V.rotulo:SetText(hecho and (quedan and (L["Parte %d copiada: pégala en Discord y vuelve a por la %d"]):format(V.parte, V.parte + 1) or L["Texto copiado: ya puedes ir a Discord"])
    or L["Ya está seleccionado: no hace falta tocar nada"])
  V.Vigilar()
end

-- Cada fotograma: enciende la tecla que se está pulsando y no deja que la selección se pierda.
local function Vigilar()
  local ctrl = (IsControlKeyDown and IsControlKeyDown()) and true or false
  local verde = { UI.C.verde[1] * 0.6, UI.C.verde[2] * 0.6, UI.C.verde[3] * 0.6 }
  V.ctrl:Pulsada(ctrl, (V.copiado and not ctrl) and verde or nil)
  V.c:Pulsada(false, V.copiado and verde or nil)
  if not V.copiado and not V.caja:HasFocus() and not ctrl then V.aviso:Show() else V.aviso:Hide() end
end

local function Crear()
  V = UI.Marco("OathboundCopiar", 460, 420, L["Copiar para Discord"])
  V:SetFrameStrata("DIALOG")
  local c = V.cuerpo
  V.resumen = UI.Texto(c, "GameFontHighlight", 410); V.resumen:SetPoint("TOPLEFT", 20, -8); V.resumen:SetWordWrap(false)
  V.p1 = Paso(c, 1, "", -38)
  V.ctrl = Tecla(c, "Ctrl", 104); V.ctrl:SetPoint("TOP", -52, -78)
  V.mas = UI.Texto(c, "GameFontNormalLarge"); V.mas:SetPoint("LEFT", V.ctrl, "RIGHT", 10, 0); UI.LetraTitulo(V.mas, 22); V.mas:SetText("+")
  V.c = Tecla(c, "C", 62); V.c:SetPoint("LEFT", V.ctrl, "RIGHT", 34, 0)
  -- La caja con el texto: está siempre seleccionada entera; lo que se lee encima es un rótulo.
  V.caja = UI.Caja(c, 410); V.caja:SetPoint("TOPLEFT", 20, -148)
  V.caja._sinAuditar = true
  V.caja:SetMaxLetters(0); V.caja:SetAutoFocus(false)
  V.caja:SetTextColor(0, 0, 0, 0)
  local tapa = CreateFrame("Frame", nil, V.caja); tapa:SetAllPoints(); tapa:EnableMouse(false)
  UI.Redondo(tapa, UI.C.azul[1], UI.C.azul[2], UI.C.azul[3], 1, 4)
  V.rotulo = UI.Texto(tapa, "GameFontHighlightSmall", 390); V.rotulo:SetPoint("CENTER"); V.rotulo:SetJustifyH("CENTER"); V.rotulo:SetWordWrap(false)
  V.aviso = CreateFrame("Button", nil, c); V.aviso:SetPoint("TOPLEFT", V.caja); V.aviso:SetPoint("BOTTOMRIGHT", V.caja); V.aviso:SetFrameLevel(tapa:GetFrameLevel() and tapa:GetFrameLevel() + 5 or 20)
  UI.Redondo(V.aviso, UI.C.brasa[1], UI.C.brasa[2], UI.C.brasa[3], 1, 4)
  V.aviso.t = UI.Texto(V.aviso, "GameFontHighlightSmall", 390); V.aviso.t:SetPoint("CENTER"); V.aviso.t:SetJustifyH("CENTER"); V.aviso.t:SetText(L["Haz clic aquí y pulsa Ctrl + C"])
  V.aviso:SetScript("OnClick", function() V.caja:SetFocus(); V.caja:HighlightText() end)
  V.aviso:Hide()
  V.caja:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
  V.caja:HookScript("OnMouseUp", function(self) self:HighlightText() end)
  -- si se escribe algo encima, vuelve el texto bueno
  V.caja:SetScript("OnTextChanged", function(self, usuario) if usuario and self:GetText() ~= V.texto then self:SetText(V.texto); self:HighlightText() end end)
  V.caja:SetScript("OnEscapePressed", function() V:Hide() end)
  V.caja:SetScript("OnEnterPressed", function(self) self:HighlightText() end)
  V.caja:SetScript("OnKeyDown", function(_, tecla)
    if tecla == "C" and IsControlKeyDown() and not V.copiado then
      -- el juego copia al terminar esta pulsación: el cambio de aspecto espera un instante para no quitarle la selección
      C_Timer.After(0.1, function() if V:IsShown() then V.copiado = true; Pintar() end end)
    end
  end)
  -- paso 2
  V.abajo = CreateFrame("Frame", nil, c); V.abajo:SetPoint("TOPLEFT", 0, -188); V.abajo:SetSize(450, 100)
  V.p2 = Paso(V.abajo, 2, L["En el chat de Discord, pega y envía"], 0)
  local tarjeta = CreateFrame("Frame", nil, V.abajo); tarjeta:SetPoint("TOPLEFT", 20, -38); tarjeta:SetSize(410, 44); UI.Panel(tarjeta)
  local function Ficha(texto, ancho, x, color)
    local f = CreateFrame("Frame", nil, tarjeta); f:SetSize(ancho, 26); f:SetPoint("LEFT", x, 0)
    UI.Redondo(f, color[1], color[2], color[3], 1, 4)
    local t = UI.Texto(f, "GameFontHighlight", ancho - 6); t:SetPoint("CENTER"); t:SetJustifyH("CENTER"); t:SetWordWrap(false); t:SetText(texto)
    return f
  end
  Ficha("Ctrl + V", 110, 12, UI.C.boton); Ficha("Enter", 90, 158, UI.C.boton)
  local s = UI.Texto(tarjeta, "GameFontHighlight"); s:SetPoint("LEFT", 136, 0); s:SetText("»")
  V.otra = UI.Boton(c, L["Copiar otra vez"], 200, 24, function() if V.parte < #V.partes then V.Parte(V.parte + 1) else FL.CopiarParaDiscord() end end); V.otra:SetPoint("BOTTOMLEFT", 20, 6)
  V.cerrar = UI.Boton(c, L["Cerrar"], 110, 24, function() V:Hide() end); V.cerrar:SetPoint("BOTTOMRIGHT", -20, 6)
  function V.Parte(n)
    V.parte = n; V.texto = V.partes[n]; V.copiado = false
    V.resumen:SetText((L["Raids: %d · Apuntados: %d"]):format(V.r.raids, V.r.apuntados)
      .. (#V.partes > 1 and " · " .. (L["Parte %d de %d: no cabe en un solo mensaje"]):format(n, #V.partes) or ""))
    V.caja:SetText(V.texto); V.caja:SetCursorPosition(0)
    Pintar()
    V:Show(); V:Raise()
    V.caja:SetFocus(); V.caja:HighlightText()
  end
  V.Vigilar = Vigilar; V:SetScript("OnUpdate", Vigilar)
  FL.vistaCopiar = V
end

function FL.CopiarParaDiscord()
  if not FL.EsOficial() then FL.Nota(L["El calendario lo llevan los oficiales."], true) return end
  local texto, r, partes = FL.TextoDiscord()
  if not texto then FL.Nota(L["No hay ninguna banda por jugar en el calendario."], true) return end
  if not V then Crear() end
  V.partes, V.r = partes, r
  V.Parte(1)
end
