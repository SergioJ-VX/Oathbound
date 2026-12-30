-- Oathbound: piezas de interfaz del aspecto «Forja»: acero oscuro, plano, con acento de brasa. Todo propio (sin
-- plantillas de Blizzard salvo el desplazamiento). Las texturas (Texturas\\*.blp) son blancas y se tiñen desde aquí.

local ADDON, FL = ...
local L = FL.L
local UI = {}
FL.UI = UI

local CARPETA = "Interface\\AddOns\\" .. (type(ADDON) == "string" and ADDON or "Oathbound") .. "\\"
UI.CARPETA = CARPETA
UI.RUTA_ICONO = "Interface\\AddOns\\Oathbound\\Logo"          -- icono de serie: el dibujo propio (orco y trol estrechándose la mano); UI.ICONO, más abajo, es la tabla de iconos de botón
UI.RUTA_ICONO_MINI = "Interface\\AddOns\\Oathbound\\LogoMini" -- el mismo logo a 64 px para el minimapa
function UI.Icono(mini)
  return mini and UI.RUTA_ICONO_MINI or UI.RUTA_ICONO
end
local WHITE = "Interface\\Buttons\\WHITE8X8"
UI.CALIDAD = { [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff3d9bff", [4] = "ffc07bff", [5] = "ffff8000", [6] = "ffe6cc80" }

-- Paleta. En texto (|c): brasa ff8a3c, verde 66d19e, ámbar ffc44d, rojo ff5555, grises dfe4ea / ccd3db / c0c8d2 / b4bdc9 / a0aab6.
-- Regla de la casa, para que se distinga a la vista lo que se pulsa: lo pulsable va siempre dentro de una forma rellena y clara
-- (C.boton; al pasar el ratón se aclara) y lo elegido, en brasa con letra blanca. Lo que no se pulsa es texto suelto, una
-- tarjeta oscura (C.panel) o una franja casi negra (C.hueco: encabezados).
UI.C = {
  fondo = { 0.035, 0.043, 0.055 }, lateral = { 0.016, 0.020, 0.027 }, pie = { 0.035, 0.043, 0.055 }, panel = { 0.135, 0.160, 0.195 },
  hueco = { 0.012, 0.016, 0.020 }, caja = { 0.070, 0.085, 0.108 }, boton = { 0.265, 0.310, 0.370 }, linea = { 0.30, 0.34, 0.40 },
  brasa = { 0.76, 0.28, 0.05 }, azul = { 0.15, 0.37, 0.66 }, verde = { 0.40, 0.82, 0.62 },
}
local C = UI.C

local function ConPlantilla(tipo, nombre, padre, plantilla)
  local ok, f = pcall(CreateFrame, tipo, nombre, padre, plantilla)
  if ok and f then return f, true end
  return CreateFrame(tipo, nombre, padre), false
end
UI.ConPlantilla = ConPlantilla

function UI.Color(hex, texto) return "|c" .. hex .. tostring(texto) .. "|r" end

function UI.Fondo(f, r, g, b, a)
  local t = f:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints(); t:SetTexture(WHITE); t:SetVertexColor(r, g, b, a or 1)
  return t
end

function UI.Borde(f, r, g, b, a, grosor)
  grosor = grosor or 1
  local l = {}
  for i, lado in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local t = f:CreateTexture(nil, "BORDER"); t:SetTexture(WHITE); t:SetVertexColor(r, g, b, a or 1)
    t:SetPoint(lado[1]); t:SetPoint(lado[2])
    if i <= 2 then t:SetHeight(grosor) else t:SetWidth(grosor) end
    l[i] = t
  end
  return l
end

-------------------------------------------------------------------------------
-- Letra: Barlow Semi Condensed (OFL). Cada letra de serie del juego que usa el addon tiene su equivalente propia.
-- Si el archivo no está cargado (hace falta reiniciar el juego tras instalarlo) o el idioma no usa el alfabeto
-- latino, se queda la del juego con los colores de la casa.
-------------------------------------------------------------------------------
local LATINO = not ({ ruRU = true, koKR = true, zhCN = true, zhTW = true })[GetLocale and GetLocale() or "enUS"]
local MEDIA, SEMI = CARPETA .. "Fuentes\\BarlowSemiCondensed-Medium.ttf", CARPETA .. "Fuentes\\BarlowSemiCondensed-SemiBold.ttf"
local LETRAS = {
  GameFontNormal = { SEMI, 14, 1, 1, 1 }, GameFontNormalSmall = { SEMI, 13, 0.86, 0.89, 0.93 },
  GameFontNormalLarge = { SEMI, 18, 1, 1, 1 }, GameFontNormalHuge = { SEMI, 24, 1, 1, 1 },
  GameFontHighlight = { SEMI, 14, 0.95, 0.96, 0.98 }, GameFontHighlightSmall = { SEMI, 13, 0.93, 0.95, 0.97 },
  GameFontDisable = { SEMI, 14, 0.75, 0.78, 0.82 }, GameFontDisableSmall = { SEMI, 13, 0.75, 0.78, 0.82 },
  Encendido = { SEMI, 13, 1, 1, 1, base = "GameFontNormalSmall" },        -- sobre brasa o azul (las dos dan más de 4,5:1 con el blanco)
  Columna = { SEMI, 13, 1, 0.86, 0.62, base = "GameFontNormalSmall" },    -- encabezados de tabla
}
local objetos = {}
-- En Forever, SetFont sobre un texto suelto (FontString) devuelve false con las letras de los addons, aunque el archivo esté
-- bien; un objeto de letra (CreateFont) sí las acepta. Por eso todas van en objetos y se ponen con SetFontObject.
-- Pone la letra en el objeto y dice si el juego la ha cogido (se mira qué archivo tiene después).
local function Vestir(o, ruta, tam)
  local bien, ok = pcall(o.SetFont, o, ruta, tam, "")
  local puesta = o.GetFont and o:GetFont()
  local si = bien and type(puesta) == "string" and puesta:lower():find("oathbound", 1, true) ~= nil
  FL.Diag("letra:" .. ruta:match("[^\\]+$"), (si and "bien" or "no") .. " / " .. tostring(ok) .. " / " .. tostring(puesta))
  return si
end
-- Letras que no estaban listas (recién instalado, sin reiniciar el juego): se vuelven a probar al abrir la ventana.
local pendientes = {}
function UI.RepasarLetra()
  for i = #pendientes, 1, -1 do
    local p = pendientes[i]
    if Vestir(p[1], p[2], p[3]) then table.remove(pendientes, i) end
  end
end
local function NuevaLetra(nombre, base, ruta, tam)
  local o = CreateFont(nombre)
  if base then o:CopyFontObject(base) end
  if LATINO and not Vestir(o, ruta, tam) then
    if base then o:CopyFontObject(base) end   -- mientras tanto, la del juego
    pendientes[#pendientes + 1] = { o, ruta, tam }
  end
  o:SetShadowColor(0, 0, 0, 0.9); o:SetShadowOffset(1, -1)
  return o
end
function UI.Letra(plantilla)
  local d = LETRAS[plantilla]
  if not d then return nil end
  if objetos[plantilla] == nil then
    objetos[plantilla] = false
    if CreateFont then
      local ok, err = pcall(function()
        local o = NuevaLetra("Oathbound" .. plantilla, _G[d.base or plantilla], d[1], d[2])
        o:SetTextColor(d[3], d[4], d[5])
        objetos[plantilla] = o
      end)
      if not ok then FL.Diag("letra", tostring(err)) end
    end
  end
  return objetos[plantilla] or nil
end

function UI.Texto(padre, plantilla, ancho)
  plantilla = plantilla or "GameFontHighlight"
  local t = padre:CreateFontString(nil, "OVERLAY", plantilla)
  local o = UI.Letra(plantilla)
  if o then pcall(t.SetFontObject, t, o) end
  t:SetJustifyH("LEFT")
  if ancho then t:SetWidth(ancho) end
  return t
end

-- Letra de título: Cinzel (Fuentes\\Cinzel-Bold.ttf, licencia OFL), blanca y con sombra. Si el cliente todavía no
-- ha cargado el archivo, el texto se queda con su letra de siempre.
-- Morpheus, la del juego, se descartó: sus vocales con tilde se leen mal.
local RUTA_TITULO = CARPETA .. "Fuentes\\Cinzel-Bold.ttf"
function UI.LetraTitulo(fs, tam)
  tam = tam or 16
  local clave = "Titulo" .. tam
  if objetos[clave] == nil then
    objetos[clave] = false
    if CreateFont then
      pcall(function()
        local o = NuevaLetra("Oathbound" .. clave, _G[tam >= 22 and "GameFontNormalHuge" or tam >= 17 and "GameFontNormalLarge" or "GameFontNormal"], RUTA_TITULO, tam)
        o:SetTextColor(1, 1, 1)
        objetos[clave] = o
      end)
    end
  end
  if objetos[clave] then pcall(fs.SetFontObject, fs, objetos[clave]) end
  fs:SetTextColor(1, 1, 1)
end

-------------------------------------------------------------------------------
-- Fondos
-------------------------------------------------------------------------------
-- Panel macizo de esquinas redondeadas pequeñas, sin borde: el relleno y las esquinas llevan el mismo color.
-- f:Colores(r, g, b, a) lo cambia después. Sin fondos de marco en el cliente, queda un rectángulo.
-- conBorde: filete negro alrededor (viene dibujado en la textura: al teñirla, el negro sigue negro).
function UI.Redondo(f, r, g, b, a, esquina, conBorde)
  local ok = false
  esquina = esquina or 5
  if BackdropTemplateMixin and Mixin then
    ok = pcall(function()
      if not f.SetBackdrop then
        Mixin(f, BackdropTemplateMixin)
        if f.OnBackdropSizeChanged then f:HookScript("OnSizeChanged", f.OnBackdropSizeChanged) end
      end
      f:SetBackdrop({ bgFile = WHITE, edgeFile = CARPETA .. (conBorde and "Texturas\\EsquinasNegro" or "Texturas\\Esquinas"), edgeSize = esquina,
        insets = { left = esquina, right = esquina, top = esquina, bottom = esquina } })
      f:SetBackdropColor(r, g, b, a or 1)
      f:SetBackdropBorderColor(r, g, b, a or 1)
    end)
  end
  if ok then
    f.esRedondo = true
    -- cada cambio de color toca las nueve piezas del marco: si ya está de ese color, no se hace nada
    local cr, cg, cb, ca = r, g, b, a or 1
    function f:Colores(r2, g2, b2, a2)
      a2 = a2 or 1
      if r2 == cr and g2 == cg and b2 == cb and a2 == ca then return end
      cr, cg, cb, ca = r2, g2, b2, a2
      self:SetBackdropColor(r2, g2, b2, a2); self:SetBackdropBorderColor(r2, g2, b2, a2)
    end
  else
    local fondo = UI.Fondo(f, r, g, b, a)
    if conBorde then UI.Borde(f, 0, 0, 0, 1, 2) end
    function f:Colores(r2, g2, b2, a2) fondo:SetVertexColor(r2, g2, b2, a2 or 1) end
  end
  return f
end
-- Tarjeta de la casa: con filete negro para que destaque del fondo.
function UI.Panel(f) return UI.Redondo(f, C.panel[1], C.panel[2], C.panel[3], 1, 7, true) end
-- Tarjeta que se pulsa: más clara, se ilumina al pasar el ratón y, si cabe, lleva una flecha a la derecha.
function UI.PanelPulsable(f, sinFlecha)
  UI.Redondo(f, C.boton[1] * 0.8, C.boton[2] * 0.8, C.boton[3] * 0.8, 1, 7, true)
  f.hi = UI.ResalteDentro(f)
  if not sinFlecha then
    f.flecha = f:CreateTexture(nil, "ARTWORK"); f.flecha:SetSize(16, 16); f.flecha:SetPoint("RIGHT", -8, 0)
    f.flecha:SetTexture(CARPETA .. "Texturas\\Ir"); f.flecha:SetVertexColor(0.86, 0.89, 0.93)
  end
  return f
end

-- Resalte al pasar el ratón que no se sale de las esquinas redondeadas.
function UI.ResalteDentro(f, alfa)
  local t = f:CreateTexture(nil, "HIGHLIGHT"); t:SetTexture(WHITE); t:SetVertexColor(1, 1, 1, alfa or 0.14)
  t:SetPoint("TOPLEFT", 2, -2); t:SetPoint("BOTTOMRIGHT", -2, 2)
  return t
end
-- Resalte de fila completa.
function UI.Resalte(f)
  local t = f:CreateTexture(nil, "HIGHLIGHT"); t:SetAllPoints(); t:SetTexture(WHITE); t:SetVertexColor(1, 1, 1, 0.12)
  return t
end
-- Fondo de una fila de lista: normal, o la elegida (tinte de brasa).
function UI.PintarFila(t, elegida, alfa)
  if elegida then t:SetVertexColor(1, 0.42, 0.12, 0.34) else t:SetVertexColor(0.80, 0.90, 1, (alfa or 0.03) + 0.05) end
end

-- Fundido de un color a transparente. hacia = "derecha", "izquierda", "abajo" o "arriba" (hacia dónde se desvanece).
function UI.Fundido(f, hacia, r, g, b, a, capa)
  local t = f:CreateTexture(nil, capa or "BORDER")
  local vertical = hacia == "arriba" or hacia == "abajo"
  t:SetTexture(CARPETA .. "Texturas\\" .. (vertical and "FundidoAbajo" or "Fundido"))
  if hacia == "izquierda" then t:SetTexCoord(1, 0, 0, 1) elseif hacia == "abajo" then t:SetTexCoord(0, 1, 1, 0) end
  t:SetVertexColor(r, g, b, a or 1)
  t._hacia = hacia
  return t
end

function UI.PonerColorBorde(l, hex)
  if l._hex == hex then return end
  l._hex = hex
  local r, g, b = tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, tonumber(hex:sub(7, 8), 16) / 255
  for _, t in ipairs(l) do t:SetVertexColor(r, g, b, 1) end
end

-------------------------------------------------------------------------------
-- Ventanas
-------------------------------------------------------------------------------
-- Aspa de cerrar: cierra siempre con Hide directo, sin pasar por el gestor de paneles del juego.
function UI.Aspa(f, x, y)
  local b = CreateFrame("Button", nil, f)
  b:SetSize(26, 26); b:SetPoint("TOPRIGHT", x or -8, y or -8)
  UI.Redondo(b, C.boton[1], C.boton[2], C.boton[3], 1, 4); b.hi = UI.ResalteDentro(b)
  b.tex = b:CreateTexture(nil, "ARTWORK"); b.tex:SetSize(18, 18); b.tex:SetPoint("CENTER"); b.tex:SetTexture(CARPETA .. "Texturas\\Aspa"); b.tex:SetVertexColor(1, 1, 1)
  b:SetScript("OnClick", function() f:Hide() end)
  return b
end

-- Marco pelado de la casa: fondo de acero, se arrastra y se cierra con Escape (salvo sinEscape).
function UI.Base(nombre, ancho, alto, capa, sinEscape)
  local f = CreateFrame("Frame", nombre, UIParent)
  f:SetSize(ancho, alto)
  f:SetMovable(true); f:EnableMouse(true); f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetFrameStrata(capa or "HIGH")
  UI.Redondo(f, C.fondo[1], C.fondo[2], C.fondo[3], 1, 6)
  if nombre and not sinEscape then tinsert(UISpecialFrames, nombre) end
  f:Hide()
  return f
end

-- Ventana con cabecera: logo, título y aspa. El contenido va en f.cuerpo.
function UI.Marco(nombre, ancho, alto, titulo, sinEscape)
  local f = UI.Base(nombre, ancho, alto, "HIGH", sinEscape)
  f:SetPoint("CENTER")
  f:SetToplevel(true)
  local cab = f:CreateTexture(nil, "BORDER"); cab:SetTexture(WHITE); cab:SetVertexColor(C.lateral[1], C.lateral[2], C.lateral[3], 1)
  cab:SetPoint("TOPLEFT", 6, -6); cab:SetPoint("TOPRIGHT", -6, -6); cab:SetHeight(48)
  f.logo = f:CreateTexture(nil, "OVERLAY"); f.logo:SetSize(38, 38); f.logo:SetPoint("TOPLEFT", 12, -11); f.logo:SetTexture(UI.Icono()); f.retratoAddon = true
  f.titulo = UI.Texto(f, "GameFontNormal"); f.titulo:SetPoint("TOPLEFT", 60, -12); UI.LetraTitulo(f.titulo, 15); f.titulo:SetText(titulo)
  UI.Aspa(f, -12, -16)
  local cuerpo = CreateFrame("Frame", nil, f); cuerpo:SetPoint("TOPLEFT", 4, -60); cuerpo:SetPoint("BOTTOMRIGHT", -6, 26)
  f.cuerpo = cuerpo
  return f
end

-- Ventana secundaria pequeña (avisos, petición de botín)
function UI.Dialogo(nombre, ancho, alto, titulo)
  local f = UI.Base(nombre, ancho, alto, "DIALOG", true)
  local raya = f:CreateTexture(nil, "BORDER"); raya:SetTexture(WHITE); raya:SetVertexColor(C.brasa[1], C.brasa[2], C.brasa[3], 1)
  raya:SetPoint("TOPLEFT", 6, 0); raya:SetPoint("TOPRIGHT", -6, 0); raya:SetHeight(2)
  f.titulo = UI.Texto(f, "GameFontNormalSmall"); f.titulo:SetPoint("TOPLEFT", 14, -8); f.titulo:SetPoint("TOPRIGHT", -34, -8); f.titulo:SetWordWrap(false)
  UI.Aspa(f, -4, -2)
  f.cuerpo = f
  f.titulo:SetText(titulo)
  return f
end

-------------------------------------------------------------------------------
-- Botones, casillas y texto
-------------------------------------------------------------------------------
-- Botón de la casa: plano y de acero. El de la acción principal, o el elegido, se marca con b:Destacar() y va en brasa.
-- Letra de lo encendido: blanca sobre brasa o azul; apagado, la de siempre.
function UI.Encender(t, si)
  local letra = UI.Letra(si and "Encendido" or "GameFontHighlightSmall")
  if t and letra then pcall(t.SetFontObject, t, letra) end
end
UI.SOBRE = "ffffffff"   -- color del texto sobre brasa o azul
local BOTON = { normal = C.boton, destacado = C.brasa, apagado = { 0.085, 0.100, 0.122 } }
function UI.Boton(padre, texto, ancho, alto, fn, tip)
  local b = CreateFrame("Button", nil, padre)
  b:SetSize(ancho or 100, alto or 22)
  UI.Redondo(b, C.boton[1], C.boton[2], C.boton[3], 1, 4)
  b.hi = UI.ResalteDentro(b)
  local t = UI.Texto(b, "GameFontHighlightSmall"); t:SetPoint("CENTER"); t:SetJustifyH("CENTER"); b:SetFontString(t)
  b.letra = t
  pcall(function()
    b:SetNormalFontObject(UI.Letra("GameFontHighlightSmall") or "GameFontHighlightSmall")
    b:SetHighlightFontObject(UI.Letra("GameFontHighlightSmall") or "GameFontHighlightSmall")
    b:SetDisabledFontObject(UI.Letra("GameFontDisableSmall") or "GameFontDisableSmall")
  end)
  b:SetText(texto)
  local function Pintar(self)
    local c = (self.IsEnabled and self:IsEnabled() == false) and BOTON.apagado or (rawget(self, "_destacado") and BOTON.destacado or BOTON.normal)
    self:Colores(c[1], c[2], c[3], 1)
  end
  local antes, letraAntes, activoAntes
  function b:Destacar(si)
    self._destacado = (si ~= false) or nil
    local letra = self._destacado and UI.Letra("Encendido") or UI.Letra("GameFontHighlightSmall")
    local activo = self:IsEnabled() ~= false
    if antes == (si ~= false) and letraAntes == letra and activoAntes == activo then return self end
    antes, letraAntes, activoAntes = si ~= false, letra, activo
    if letra then pcall(self.SetNormalFontObject, self, letra); pcall(self.SetHighlightFontObject, self, letra) end
    if self:IsEnabled() ~= false then UI.Encender(self.letra, self._destacado) end   -- desactivado conserva su gris
    Pintar(self)
    return self
  end
  b:HookScript("OnEnable", Pintar); b:HookScript("OnDisable", Pintar)
  b:SetScript("OnClick", function(self, boton)
    local ok, err = pcall(fn, self, boton)
    if not ok then FL.Msg(L["Error en «"] .. tostring(texto) .. "»: " .. tostring(err)); FL.Diag("boton", tostring(err)) end
  end)
  if tip then UI.Tip(b, texto, tip) end
  return b
end

-- Botón pequeño con un dibujo (las fuentes de WoW no tienen ▲ ▼ × ✓).
-- { ruta, izq, der, arriba, abajo } = recorte de la textura (0..1); con «color» (r, g, b) se tiñe.
local function Propia(n, r, g, b) return { CARPETA .. "Texturas\\" .. n, 0, 1, 0, 1, color = { r, g, b } } end
UI.ICONO = {
  subir = Propia("Subir", 1, 1, 1), bajar = Propia("Bajar", 1, 1, 1), quitar = Propia("Aspa", 1, 1, 1),
  ok = Propia("Marca", 1, 0.54, 0.24), espera = Propia("Punto", 0.30, 0.34, 0.39), marca = Propia("Marca", 1, 1, 1),
  no = Propia("Aspa", 1, 0.33, 0.33), conectado = Propia("Punto", 0.40, 0.82, 0.62),
}
function UI.BotonIcono(padre, icono, tam, fn, tip)
  local b = CreateFrame("Button", nil, padre)
  b:SetSize(tam or 20, tam or 20)
  local ic = UI.ICONO[icono] or { icono, 0, 1, 0, 1 }
  b.tex = b:CreateTexture(nil, "ARTWORK"); b.tex:SetAllPoints(); b.tex:SetTexture(ic[1]); b.tex:SetTexCoord(ic[2], ic[3], ic[4], ic[5])
  if ic.color then b.tex:SetVertexColor(ic.color[1], ic.color[2], ic.color[3]) end
  UI.Redondo(b, C.boton[1], C.boton[2], C.boton[3], 1, 4); b.hi = UI.ResalteDentro(b)
  b:SetScript("OnClick", function(self, boton)
    local ok, err = pcall(fn, self, boton)
    if not ok then FL.Msg(L["Error en un botón: "] .. tostring(err)); FL.Diag("boton", tostring(err)) end
  end)
  local Habilitar = b.SetEnabled
  function b:SetEnabled(si) Habilitar(self, si); self.tex:SetDesaturated(not si); self.tex:SetAlpha(si and 1 or 0.4) end
  if tip then UI.Tip(b, tip) end
  return b
end
-- Retrato redondo de un jefe (por id de apariencia), pedido al propio juego.
-- Un addon no puede guardar imágenes en disco, así que el ahorro es este: cada retrato se pinta UNA vez por sesión
-- (SetPortraitTextureFromCreatureDisplayID) en una textura propia que se guarda en un almacén y se reutiliza
-- en cualquier fila que lo necesite. El juego, por su parte, guarda el modelo en su caché de disco tras la primera vez.
local CALAVERA = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local almacen = CreateFrame("Frame", nil, UIParent)      -- aparca las texturas que no están en pantalla
almacen:SetSize(1, 1); almacen:SetPoint("TOPLEFT", UIParent, "TOPRIGHT", 5000, 0)
local retratos = {}     -- [id de apariencia] = lista de texturas ya pintadas (normalmente una)
UI.retratosPintados = 0

local function Pintar(tex, retrato)
  if not SetPortraitTextureFromCreatureDisplayID then return false end
  local ok, res = pcall(SetPortraitTextureFromCreatureDisplayID, tex, retrato)
  if ok then UI.retratosPintados = UI.retratosPintados + 1 end
  return ok
end

-- Da una textura ya pintada con ese retrato que nadie esté usando (o pinta una nueva y la guarda).
local function Tomar(retrato)
  local lista = retratos[retrato]
  if not lista then lista = {}; retratos[retrato] = lista end
  for _, t in ipairs(lista) do if not t.enUso then return t end end
  local t = almacen:CreateTexture(nil, "ARTWORK")
  t:SetAllPoints(almacen)
  if not Pintar(t, retrato) then t:SetTexture(CALAVERA) end
  lista[#lista + 1] = t
  return t
end

local function Soltar(t)
  if not t then return end
  t.enUso = nil
  if t.mascara then pcall(t.RemoveMaskTexture, t, t.mascara); t.mascara = nil end
  t:SetParent(almacen); t:ClearAllPoints(); t:SetAllPoints(almacen); t:Hide()
end

-- Pinta por adelantado los retratos de todas las bandas, de uno en uno y fuera de combate: la primera vez que se
-- abre la ventana ya están hechos.
function UI.PrecalentarRetratos(lista)
  local i = 0
  local function Paso()
    if InCombatLockdown and InCombatLockdown() then C_Timer.After(10, Paso) return end
    i = i + 1
    local r = lista[i]
    if not r then return end
    local nuevo = not retratos[r]
    if nuevo then Tomar(r) end
    C_Timer.After(nuevo and 2 or 0, Paso)   -- cada uno carga un modelo: espaciados no se notan
  end
  C_Timer.After(0.25, Paso)
end

function UI.Retrato(padre, tam)
  local f = CreateFrame("Frame", nil, padre)
  f:SetSize(tam, tam)
  f.esRetrato = true
  if f.CreateMaskTexture then
    local ok, m = pcall(f.CreateMaskTexture, f)
    if ok and m then
      m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
      m:SetAllPoints(f)
      f.mascara = m
    end
  end
  function f:Poner(retrato)
    if retrato == self.retrato and self.tex then return end
    Soltar(self.tex); self.tex = nil
    self.retrato = retrato
    if not retrato then return end
    local t = Tomar(retrato)
    t.enUso = true
    t:SetParent(self); t:ClearAllPoints(); t:SetAllPoints(self); t:SetDrawLayer("ARTWORK"); t:Show()
    if self.mascara then local ok = pcall(t.AddMaskTexture, t, self.mascara); if ok then t.mascara = self.mascara end end
    self.tex = t
  end
  f:HookScript("OnHide", function(self) Soltar(self.tex); self.tex = nil; self.retrato = nil end)
  return f
end

-- El jefe en grande: su modelo 3D, encuadrado a su medida. La cámara de serie del juego corta la cabeza a unos y deja
-- pequeños a otros, así que se usa una escena propia: se pregunta al cliente cuánto mide el modelo, se proyecta esa
-- caja en la ventana y se acerca o aleja la cámara hasta que ocupa todo el alto. Mientras carga, o si el cliente no
-- puede, queda su retrato redondo. :Poner(id de apariencia); nil lo quita.
local GIRO = -0.35          -- mira un poco hacia los textos
local FOV = 0.6
local ESPERA_MODELO = 3     -- segundos hasta darlo por perdido y probar con la cámara de serie

-- Qué hay que enseñar de un modelo que mide esto: centro y tamaño visibles, ya girado. Entero, de pies a cabeza y con
-- algo de aire, porque lo que está más cerca de la cámara se ve mayor.
function UI.EncuadreModelo(x0, y0, z0, x1, y1, z1)
  local dx, dy, dz = x1 - x0, y1 - y0, z1 - z0
  if not (dx > 0 and dy > 0 and dz > 0) then return nil end
  local s, c = math.sin(GIRO), math.cos(GIRO)
  local mx, my = (x0 + x1) / 2, (y0 + y1) / 2
  local ancho = math.abs(s) * dx + math.abs(c) * dy
  return { x = mx * c - my * s, y = mx * s + my * c, z = (z0 + z1) / 2, alto = dz * 1.2, ancho = ancho * 1.2 }
end

-- Medidas de los 23 jefes para Botín. La caja que da el juego no dice cuánto ocupan de verdad (alas y colas que se
-- mueven, efectos), así que se mide la silueta de cada modelo del cliente en sus animaciones de reposo, con el casco, las
-- hombreras y el peinado que lleva y contando lo que dura cada postura (comprobado con capturas del juego): todos tocan la caja de UI.HUECO_JEFE.caja centrados en ella, y los muy corpulentos se reducen para
-- pesar a la vista como los demás. Un gesto raro (abrir las alas) puede salir de la caja, nunca de la escena.
-- Por jefe: alto de la caja del juego (da la escala), punto al que mira la cámara (x, y, z), y alto y ancho visibles ahí.
-- SetYaw gira cada modelo sobre el centro de su caja, no sobre su origen: el cálculo lo tiene en cuenta.
-- Se rehacen con rediseno/motor/escenas/{est,fit24}.py si cambia el hueco, GIRO o FOV. En el juego: /ob jefes.
-- La escena mide lo que se ve de la cabecera de Botín: por encima la tapa la franja del título.
UI.HUECO_JEFE = { 305, 126, caja = { 196, 61, 174, 102 } }   -- escena; centro (desde arriba a la izquierda) y tamaño de la caja
local MEDIDAS = {
  [141938] = { 4.94, 0.757, -2.655, 2.082, 7.469, 18.081 },   -- Chillhowl
  [144154] = { 2.02, 0.017, -0.961, 0.737, 3.033, 7.341 },   -- Khalith the Dreadspinner
  [144670] = { 11.35, 0.536, -4.881, 5.402, 14.600, 35.341 },   -- Amethrax
  [105317] = { 4.12, 0.040, -1.892, 1.930, 5.762, 13.949 },   -- Ravus and Darlissa
  [145087] = { 2.12, 0.393, -1.028, 1.104, 3.190, 7.721 },   -- Elder Tangleclaw
  [144287] = { 3.79, 0.852, -1.934, 1.631, 5.144, 12.453 },   -- Well of Sorrow
  [142070] = { 2.58, -0.036, -1.072, 1.153, 3.187, 7.715 },   -- Del'lynar Songwood
  [142071] = { 2.24, -0.011, -0.967, 1.066, 2.935, 7.104 },   -- Sonya Darkhallow
  [144614] = { 5.83, -0.401, -3.222, 2.693, 7.659, 18.541 },   -- Umbrinoth
  [136071] = { 5.02, 0.811, -2.181, 2.135, 5.754, 13.929 },   -- Bandalar
  [136165] = { 2.58, -0.051, -1.175, 1.206, 3.332, 8.065 },   -- Time-Lost Battalion
  [140148] = { 5.88, 0.096, -3.193, 2.878, 8.907, 21.559 },   -- Old Gloomlurker
  [136184] = { 3.54, -0.111, -1.433, 1.474, 4.873, 11.795 },   -- Kathris the Haunted
  [138023] = { 2.58, -0.018, -1.215, 1.287, 3.541, 8.571 },   -- Elder Minderel
  [136168] = { 2.58, -0.061, -1.090, 1.153, 3.193, 7.729 },   -- Council of Thorns
  [139553] = { 12.04, -3.448, -5.770, 6.165, 17.460, 42.263 },   -- The Wild King
  [137771] = { 9.47, 0.999, -4.546, 4.364, 12.180, 29.482 },   -- Ancient of Decay
  [140306] = { 2.35, 0.043, -0.802, 1.073, 2.937, 7.109 },   -- Sylvestris Dusksong
  [138177] = { 3.92, 0.605, -1.450, 1.560, 5.164, 12.500 },   -- Gharalis the Abyssal
  [136065] = { 2.35, 0.061, -0.977, 1.059, 2.895, 7.007 },   -- Anara Chillwind
  [136167] = { 2.58, -0.022, -1.122, 1.183, 3.264, 7.901 },   -- Tracker Stillwind
  [137726] = { 9.74, 0.967, -0.705, 1.099, 7.999, 19.364 },   -- Nythus the Dreambound
  [8570] = { 15.41, -0.151, -9.243, 5.949, 22.006, 53.269 },   -- Onyxia
}
-- Amethrax suelta una nube de polvo muy por debajo de los pies, que aquí queda suelta: sin partículas.
local SIN_POLVO = { [144670] = true }
-- El resplandor de las astas de Bandalar es una lámina cuadrada cuyo borde se nota sobre un fondo liso: se difumina con
-- el color del fondo. { izquierda, cuerpo desde, cuerpo hasta, derecha, empieza abajo, fin abajo } en la escena.
local LAMINA = { [136071] = { 147, 174, 218, 249, 44, 66 } }
function UI.ALTO_JEFE(apariencia) return MEDIDAS[apariencia] and MEDIDAS[apariencia][1] end   -- para las pruebas
function UI.EncuadreJefe(apariencia, x0, y0, z0, x1, y1, z1)
  local m = MEDIDAS[apariencia]
  if not m or not (z1 - z0 > 0) then return UI.EncuadreModelo(x0, y0, z0, x1, y1, z1) end
  local k = (z1 - z0) / m[1]
  return { x = m[2] * k, y = m[3] * k, z = m[4] * k, alto = m[5] * k, ancho = m[6] * k }
end

local function CrearEscena(f)
  local s = CreateFrame("ModelScene", nil, f)
  if not (s and s.CreateActor and s.Project3DPointTo2D) then return nil end
  s:SetAllPoints(f)
  local ok, actor = pcall(s.CreateActor, s, nil, "ModelSceneActorTemplate")
  if not (ok and actor) then ok, actor = pcall(s.CreateActor, s) end
  if not (ok and actor and actor.SetModelByCreatureDisplayID and actor.GetActiveBoundingBox) then s:Hide(); return nil end
  s:SetCameraFieldOfView(FOV)
  s:SetCameraOrientationByYawPitchRoll(math.pi, 0, 0)   -- desde +X hacia el modelo, que mira a +X
  actor:SetPosition(0, 0, 0); actor:SetYaw(GIRO)
  pcall(function()
    s:SetLightType(Enum.ModelLightType.Directional); s:SetLightVisible(true)
    s:SetLightDirection(-0.8, 0.35, -0.5)
    s:SetLightAmbientColor(0.72, 0.72, 0.76); s:SetLightDiffuseColor(0.85, 0.82, 0.78)
  end)
  s.actor = actor
  return s
end

-- caja: dónde va el jefe dentro del marco { centro x, centro y, ancho, alto }; sin ella, en todo el marco.
function UI.Modelo(padre, ancho, alto, caja)
  local f = CreateFrame("Frame", nil, padre); f:SetSize(ancho, alto)
  f._sinAuditar = true
  caja = caja or { ancho / 2, alto / 2, ancho, alto }
  f.caja = CreateFrame("Frame", nil, f); f.caja:SetSize(caja[3], caja[4]); f.caja:SetPoint("CENTER", f, "TOPLEFT", caja[1], -caja[2])
  f.reserva = UI.Retrato(f, math.min(caja[3], caja[4]) - 24); f.reserva:SetPoint("CENTER", f.caja)
  -- velo para los modelos con una lámina de luz: f:Fondo dice el color que hay detrás
  local E = alto / UI.HUECO_JEFE[2]
  local velo, escena
  local function PonerVelo(m)
    if not escena then return end
    if velo then velo:SetShown(m ~= nil) end
    if not m then return end
    if not velo then
      velo = CreateFrame("Frame", nil, escena); velo:SetAllPoints();   -- se ve y se esconde con la escena
       velo:SetFrameLevel((f:GetFrameLevel() or 1) + 4)
      velo.t = {}
      for k, hacia in ipairs({ "derecha", "izquierda", "arriba", "arriba", "abajo" }) do velo.t[k] = UI.Fundido(velo, hacia, 0, 0, 0, 1, "OVERLAY") end
    end
    local c = f.fondo or { 0, 0, 0 }
    for k, q in ipairs({ { m[1], m[2], 0, m[6] }, { m[3], m[4], 0, m[6] }, { m[1], m[2], m[5], m[6] }, { m[3], m[4], m[5], m[6] }, { m[1], m[4], 0, 12 } }) do
      local t = velo.t[k]
      t:ClearAllPoints(); t:SetPoint("TOPLEFT", q[1] * E, -q[3] * E); t:SetSize((q[2] - q[1]) * E, (q[4] - q[3]) * E)
      t:SetVertexColor(c[1], c[2], c[3], 1)
    end
  end
  function f:Fondo(r, g, b) self.fondo = { r, g, b }; PonerVelo(LAMINA[self.apariencia or 0]) end
  local okE, laEscena = pcall(CrearEscena, f)
  if okE then escena = laEscena else FL.Diag("modelo:escena", tostring(laEscena)) end

  -- segunda opción: el visor de siempre con la cámara más lejos
  local visor
  local function PonerVisor(apariencia)
    if not visor then
      local ok, m = pcall(CreateFrame, "PlayerModel", nil, f)
      if not (ok and m and m.SetDisplayInfo) then return end
      m:SetAllPoints(f.caja)
      m:SetScript("OnModelLoaded", function(self)
        pcall(self.SetPortraitZoom, self, 0)
        pcall(self.SetCamDistanceScale, self, 1.35)
        pcall(self.SetFacing, self, GIRO)
        f.reserva:Hide()
      end)
      visor = m
      f.modelo = m
    end
    pcall(visor.ClearModel, visor)
    visor:Show(); pcall(visor.SetDisplayInfo, visor, apariencia)
  end

  local function Camara(e, d)
    escena:SetCameraNearClip(math.max(0.01, d * 0.02)); escena:SetCameraFarClip(d * 6)
    escena:SetCameraPosition(e.x + d, e.y, e.z)
    f.distancia = d
  end
  -- Cuánto ocupa el encuadre en la ventana con la cámara de ahora (1 = justo). nil si el cliente no lo dice.
  local function Ocupa(e)
    local _, y1 = escena:Project3DPointTo2D(e.x, e.y, e.z - e.alto / 2)
    local _, y2 = escena:Project3DPointTo2D(e.x, e.y, e.z + e.alto / 2)
    local x1 = escena:Project3DPointTo2D(e.x, e.y - e.ancho / 2, e.z)
    local x2 = escena:Project3DPointTo2D(e.x, e.y + e.ancho / 2, e.z)
    if not (type(y1) == "number" and type(y2) == "number" and type(x1) == "number" and type(x2) == "number") then return nil end
    local ef = f:GetEffectiveScale()
    return math.max(math.abs(y2 - y1) / ef / alto, math.abs(x2 - x1) / ef / ancho)
  end
  local function Ajustar(self, pasado)
    self.espera = self.espera + pasado
    local actor = escena.actor
    local x0, y0, z0, x1, y1, z1
    if actor:IsLoaded() then x0, y0, z0, x1, y1, z1 = actor:GetActiveBoundingBox() end
    local e = type(z1) == "number" and UI.EncuadreJefe(self.apariencia, x0, y0, z0, x1, y1, z1)
    if not e then
      if self.espera > ESPERA_MODELO then
        self:SetScript("OnUpdate", nil); escena:Hide()
        FL.Diag("modelo:" .. tostring(self.apariencia), "sin medida: visor de serie")
        PonerVisor(self.apariencia)
      end
      return
    end
    if self.vueltas == 0 then
      -- de salida, contando con que el ángulo sea el de la diagonal (la opción que deja la cámara más lejos)
      local vertical = 2 * math.atan(math.tan(FOV / 2) / math.sqrt(1 + (ancho / alto) ^ 2))
      self.vueltas = 1
      Camara(e, math.max(e.alto, e.ancho * alto / ancho) / (2 * math.tan(vertical / 2)))
      return
    end
    self.vueltas = self.vueltas + 1
    local o = Ocupa(e)
    local bien = o and o > 0.02 and o < 50
    if bien then Camara(e, self.distancia * o) end
    if not bien or math.abs(o - 1) < 0.01 or self.vueltas > 12 then
      if self.vueltas >= 4 then
        FL.Diag("modelo:" .. tostring(self.apariencia), ("caja %.2f..%.2f alto %.2f ancho %.2f distancia %.2f vueltas %d %s"):format(z0, z1, e.alto, e.ancho, self.distancia, self.vueltas, bien and "medido" or "a ojo"))
        self:SetScript("OnUpdate", nil)
        escena:SetAlpha(1); self.reserva:Hide()
      end
    end
  end

  function f:Poner(apariencia)
    if self.apariencia == apariencia then return end
    self.apariencia = apariencia
    PonerVelo(LAMINA[apariencia or 0])
    if apariencia then self.reserva:Show(); self.reserva:Poner(apariencia) else self.reserva:Hide() end
    self:SetScript("OnUpdate", nil)
    if visor then pcall(visor.ClearModel, visor); visor:Hide() end
    if escena then
      pcall(escena.actor.ClearModel, escena.actor)
      escena:Hide()
    end
    if not apariencia then return end
    if escena then
      local ok, puesto = pcall(escena.actor.SetModelByCreatureDisplayID, escena.actor, apariencia)
      if ok and puesto ~= false then
        if escena.actor.SetParticleOverrideScale then pcall(escena.actor.SetParticleOverrideScale, escena.actor, SIN_POLVO[apariencia] and 0.001 or nil) end
        escena:SetAlpha(0); escena:Show()   -- no se enseña hasta que está encuadrado
        self.espera, self.vueltas = 0, 0
        self:SetScript("OnUpdate", function(yo, pasado)
          local bien, err = pcall(Ajustar, yo, pasado)
          if bien then return end
          yo:SetScript("OnUpdate", nil); escena:Hide()
          FL.Diag("modelo:" .. tostring(yo.apariencia), tostring(err))
          PonerVisor(yo.apariencia)
        end)
        return
      end
    end
    PonerVisor(apariencia)
  end
  f:HookScript("OnHide", function(self) self.apariencia = nil end)
  return f
end

-- /ob jefes: los 23 jefes a la vez, cada uno con la caja en la que tiene que caber, para revisarlos en el juego.
function UI.HojaJefes()
  local h = _G.OathboundJefes
  if not h then
    local E, K = 0.75, UI.HUECO_JEFE.caja   -- a tres cuartos de su tamaño en Botín
    local A, H, caja = UI.HUECO_JEFE[1] * E, UI.HUECO_JEFE[2] * E, { K[1] * E, K[2] * E, K[3] * E, K[4] * E }
    h = UI.Marco("OathboundJefes", 5 * (A + 6) + 20, 5 * (H + 6) + 96, L["Jefes en 3D"])
    h.celdas = {}
    local n = 0
    for _, b in ipairs(FL.BANDAS) do for _, j in ipairs(b.jefes) do
      local c = CreateFrame("Frame", nil, h.cuerpo); c:SetSize(A, H)
      c:SetPoint("TOPLEFT", 8 + (n % 5) * (A + 6), -4 - math.floor(n / 5) * (H + 6))
      UI.Fondo(c, 0.10, 0.16, 0.27, 1)
      c.modelo = UI.Modelo(c, A, H, caja); c.modelo:SetPoint("TOPLEFT"); c.modelo:Fondo(0.10, 0.16, 0.27)
      UI.Borde(c.modelo.caja, 1, 0.54, 0.24, 0.5, 1)
      c.nombre = UI.Texto(c, "GameFontHighlightSmall", 78); c.nombre:SetPoint("TOPLEFT", 5, -5); c.nombre:SetText(j.nombre)
      c.apariencia = j.retrato
      n = n + 1; h.celdas[n] = c
    end end
    h:HookScript("OnShow", function(self) for _, c in ipairs(self.celdas) do c.modelo:Poner(c.apariencia) end end)
  end
  h:SetShown(not h:IsShown())
end

-- Escena ilustrada de cada banda (Texturas\\Escena1..3, 1024 x 512, en el orden de FL.BANDAS), recortada para llenar el hueco
-- sin deformarse. alto = qué altura de la imagen queda en el centro del recorte (0 arriba, 1 abajo).
local FOCO = { 0.58, 0.38, 0.50 }
function UI.Escena(padre, ancho, alto, capa)
  local t = padre:CreateTexture(nil, capa or "BORDER")
  t:SetSize(ancho, alto)
  function t:Banda(nombre)
    local n
    for i, b in ipairs(FL.BANDAS or {}) do if b.nombre == nombre and FOCO[i] then n = i end end
    self:SetShown(n ~= nil)
    if not n then return false end
    self:SetTexture(CARPETA .. "Texturas\\Escena" .. n)
    local r = ancho / alto
    if r >= 2 then
      local f = 2 / r
      local y = math.max(0, math.min(1 - f, FOCO[n] - f / 2))
      self:SetTexCoord(0, 1, y, y + f)
    else self:SetTexCoord((1 - r / 2) / 2, (1 + r / 2) / 2, 0, 1) end
    return true
  end
  return t
end

-- Textura en línea dentro de un texto: UI.Tex("ok", 14)
function UI.Tex(icono, tam)
  local ic = UI.ICONO[icono] or { icono, 0, 1, 0, 1 }
  tam = tam or 14
  local c = ic.color
  return ("|T%s:%d:%d:0:0:64:64:%d:%d:%d:%d%s|t"):format(ic[1], tam, tam, ic[2] * 64, ic[3] * 64, ic[4] * 64, ic[5] * 64,
    c and (":%d:%d:%d"):format(c[1] * 255, c[2] * 255, c[3] * 255) or "")
end
-- Cuadrado de color en línea (para leyendas): color "aarrggbb"
function UI.Cuadro(color, tam)
  local r, g, b = tonumber(color:sub(3, 4), 16) or 255, tonumber(color:sub(5, 6), 16) or 255, tonumber(color:sub(7, 8), 16) or 255
  tam = tam or 10
  return ("|TInterface\\Buttons\\WHITE8X8:%d:%d:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(tam, tam, r, g, b)
end

function UI.Tip(f, titulo, texto, ancla)
  f:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, ancla or "ANCHOR_RIGHT")
    GameTooltip:AddLine(titulo, 1, 1, 1)
    if texto then GameTooltip:AddLine(texto, 0.88, 0.90, 0.93, true) end
    GameTooltip:Show()
  end)
  f:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Caja de escribir: hueco oscuro, con un texto de ayuda dentro si se le pone (e:Pista).
function UI.Caja(padre, ancho, tip)
  local e = CreateFrame("EditBox", nil, padre)
  e:SetSize(ancho, 22); e:SetAutoFocus(false)
  UI.Redondo(e, C.caja[1], C.caja[2], C.caja[3], 1, 4)
  local canto = e:CreateTexture(nil, "ARTWORK"); canto:SetTexture(WHITE); canto:SetVertexColor(C.linea[1] * 1.5, C.linea[2] * 1.5, C.linea[3] * 1.5, 1)   -- raya abajo: aquí se escribe
  canto:SetPoint("BOTTOMLEFT", 4, 1); canto:SetPoint("BOTTOMRIGHT", -4, 1); canto:SetHeight(1)
  local letra = UI.Letra("GameFontHighlight")
  if not (letra and pcall(e.SetFontObject, e, letra)) then e:SetFontObject("ChatFontNormal") end
  e:SetTextInsets(8, 8, 0, 0)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:HookScript("OnEditFocusGained", function(self) self:Colores(C.caja[1] * 1.35, C.caja[2] * 1.35, C.caja[3] * 1.35, 1); if self.pista then self.pista:Hide() end end)
  e:HookScript("OnEditFocusLost", function(self) self:Colores(C.caja[1], C.caja[2], C.caja[3], 1); if self.pista then self.pista:SetShown((self:GetText() or "") == "") end end)
  function e:Pista(texto)
    self.pista = UI.Texto(self, "GameFontDisableSmall", ancho - 16); self.pista:SetPoint("LEFT", 8, 0); self.pista:SetWordWrap(false); self.pista:SetText(texto)
    self.pista._sinAuditar = true
    hooksecurefunc(self, "SetText", function(yo, t) if not (yo.HasFocus and yo:HasFocus()) then yo.pista:SetShown((t or "") == "") end end)
  end
  if tip then UI.Tip(e, tip) end
  return e
end

function UI.Casilla(padre, texto, fn, tip)
  local c = CreateFrame("CheckButton", nil, padre)
  c:SetSize(20, 20)
  UI.Redondo(c, C.boton[1], C.boton[2], C.boton[3], 1, 4)
  c.hi = UI.ResalteDentro(c, 0.10)
  local m = c:CreateTexture(nil, "OVERLAY"); m:SetTexture(CARPETA .. "Texturas\\Marca"); m:SetVertexColor(1, 0.54, 0.24); m:SetAllPoints()
  m._marcaCasilla = true
  c:SetCheckedTexture(m)
  local t = UI.Texto(c, "GameFontHighlightSmall"); t:SetPoint("LEFT", c, "RIGHT", 6, 0)
  t:SetText(texto)
  c.etiqueta = t
  c:SetScript("OnClick", function(self) pcall(fn, self:GetChecked() and true or false) end)
  if tip then UI.Tip(c, texto, tip) end
  return c
end

-------------------------------------------------------------------------------
-- Iconos: objeto con borde de calidad, clase y raza
-------------------------------------------------------------------------------
-- Clic con modificador sobre un objeto, como en el resto del juego: Ctrl + clic lo enseña en el probador
-- y Mayús + clic lo enlaza en el chat. Devuelve true si el clic era de esos (y ya está atendido).
function UI.ClicObjeto(id)
  if not id or not IsModifiedClick then return false end
  local i = FL.InfoObjeto(id)
  local link = i and i.link
  if IsModifiedClick("DRESSUP") then
    if DressUpItemLink then pcall(DressUpItemLink, link or ("item:" .. id)) end
    return true
  elseif IsModifiedClick("CHATLINK") then
    local enlazar = ChatFrameUtil and ChatFrameUtil.InsertLink or ChatEdit_InsertLink
    if link and enlazar then pcall(enlazar, link) end
    return true
  end
  return false
end
-- Lo mismo para una fila que enseña un objeto en su icono (f.icono).
function UI.ClicFila(f)
  local ic = f and f.icono
  return (ic and ic.id and ic:IsShown() and UI.ClicObjeto(ic.id)) or false
end

-- Lupa del probador: con Ctrl pulsado y el ratón sobre un objeto que se puede probar (su icono o su fila), el cursor
-- cambia como en el resto del juego. Solo se mira dónde está el ratón mientras dura la tecla; suelta, no hay nada en marcha.
local function ObjetoBajoRaton()
  local ok, focos
  if GetMouseFoci then ok, focos = pcall(GetMouseFoci) elseif GetMouseFocus then ok, focos = pcall(function() return { GetMouseFocus() } end) end
  local f = ok and type(focos) == "table" and focos[1]
  if type(f) ~= "table" then return nil end
  local ic = rawget(f, "esObjeto") and f or rawget(f, "icono")
  if type(ic) ~= "table" or not rawget(ic, "esObjeto") or not ic:IsShown() then return nil end
  return rawget(ic, "id")
end
local function SePuedeProbar(id)
  if not id then return false end
  if C_Item and C_Item.IsDressableItemByID then
    local ok, si = pcall(C_Item.IsDressableItemByID, id)
    if ok then return si and true or false end
  end
  return IsDressableItem == nil or IsDressableItem(id) and true or false
end
local lupa = CreateFrame("Frame"); lupa:Hide()
UI.lupa = lupa
function lupa:Mirar()
  local tecla = IsModifiedClick and IsModifiedClick("DRESSUP")
  local si = tecla and SePuedeProbar(ObjetoBajoRaton()) or false
  if si then
    self.puesta = true
    if ShowInspectCursor then ShowInspectCursor() elseif SetCursor then SetCursor("INSPECT_CURSOR") end
  elseif self.puesta then
    self.puesta = false
    if ResetCursor then ResetCursor() end
  end
  self:SetShown(tecla and true or false)
end
lupa:RegisterEvent("MODIFIER_STATE_CHANGED")
lupa:SetScript("OnEvent", function(self) self.pasado = 0; self:Mirar() end)
lupa:SetScript("OnUpdate", function(self, dt)
  self.pasado = (self.pasado or 0) + (dt or 0)
  if self.pasado >= 0.05 then self.pasado = 0; self:Mirar() end
end)

function UI.IconoObjeto(padre, tam)
  local b = CreateFrame("Button", nil, padre)
  b.esObjeto = true
  b:SetSize(tam, tam)
  b.tex = b:CreateTexture(nil, "ARTWORK"); b.tex:SetPoint("TOPLEFT", 1, -1); b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.borde = UI.Borde(b, 0.4, 0.4, 0.4, 1, 1)
  b.cuenta = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal"); b.cuenta:SetPoint("BOTTOMRIGHT", -1, 1)
  b:SetScript("OnEnter", function(self)
    if not self.id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.id)
    if self.extra then pcall(self.extra, GameTooltip) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    if UI.ClicObjeto(self.id) then return end
    if self.alClic then pcall(self.alClic, self) end
  end)
  function b:Poner(id, n)
    self.id = id
    local i = id and FL.InfoObjeto(id)
    local dibujo = i and i.icono or 134400
    if dibujo ~= self._dibujo then self._dibujo = dibujo; self.tex:SetTexture(dibujo) end
    UI.PonerColorBorde(self.borde, UI.CALIDAD[i and i.calidad or 1] or "ffffffff")
    self.cuenta:SetText(n and n > 1 and n or "")
  end
  return b
end

function UI.ColorCalidad(id)
  local i = id and FL.InfoObjeto(id)
  return UI.CALIDAD[i and i.calidad or 1] or "ffffffff"
end

function UI.NombreObjeto(id)
  if not id then return "" end
  local i = FL.InfoObjeto(id)
  return UI.Color(UI.ColorCalidad(id), i and i.nombre or ((L["objeto %d"]):format(id)))
end

function UI.PonerIconoClase(tex, clase)
  local c = CLASS_ICON_TCOORDS and clase and CLASS_ICON_TCOORDS[clase]
  if c then
    tex:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
    tex:SetTexCoord(unpack(c))
    tex:Show()
  else
    tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark"); tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  end
end

function UI.TextoClase(clase, tam)
  local c = CLASS_ICON_TCOORDS and clase and CLASS_ICON_TCOORDS[clase]
  if not c then return "" end
  tam = tam or 14
  return ("|TInterface\\TargetingFrame\\UI-Classes-Circles:%d:%d:0:0:256:256:%d:%d:%d:%d|t"):format(tam, tam,
    c[1] * 256, c[2] * 256, c[3] * 256, c[4] * 256)
end

function UI.TextoIcono(icono, tam)
  return ("|T%s:%d:%d:0:0:64:64:5:59:5:59|t"):format(tostring(icono or 134400), tam or 14, tam or 14)
end

function UI.Insignia(padre)
  local b = CreateFrame("Frame", nil, padre)
  b:SetHeight(18)
  UI.Redondo(b, C.boton[1], C.boton[2], C.boton[3], 1, 4)
  b.t = UI.Texto(b, "GameFontHighlightSmall"); b.t:SetPoint("CENTER")
  function b:Poner(texto, hex)
    if not texto then self:Hide() return end
    self.t:SetText(texto)
    self:SetWidth(math.max(40, (self.t:GetStringWidth() or 40) + 16))
    local r, g, bb = tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, tonumber(hex:sub(7, 8), 16) / 255
    self:Colores(0.05 + r * 0.17, 0.05 + g * 0.17, 0.06 + bb * 0.17, 1)
    self.t:SetTextColor(math.min(1, r + 0.3), math.min(1, g + 0.3), math.min(1, bb + 0.3))
    self:Show()
  end
  return b
end

-- Barra de progreso fina (prioridad, asistencia)
function UI.Barra(padre, ancho, alto, r, g, b)
  local f = CreateFrame("Frame", nil, padre)
  f:SetSize(ancho, alto)
  UI.Fondo(f, C.hueco[1], C.hueco[2], C.hueco[3], 1)
  f.relleno = f:CreateTexture(nil, "ARTWORK"); f.relleno:SetTexture(WHITE); f.relleno:SetVertexColor(r or C.brasa[1], g or C.brasa[2], b or C.brasa[3], 1)
  f.relleno:SetPoint("TOPLEFT"); f.relleno:SetPoint("BOTTOMLEFT")
  function f:Poner(frac)
    frac = math.max(0, math.min(1, frac or 0))
    self.relleno:SetWidth(math.max(1, ancho * frac))
    self.relleno:SetShown(frac > 0)
  end
  return f
end

-------------------------------------------------------------------------------
-- Zona desplazable con filas reutilizables
-------------------------------------------------------------------------------
function UI.Desplazable(padre, nombre)
  local s, conPlantilla = ConPlantilla("ScrollFrame", nombre, padre, "UIPanelScrollFrameTemplate")
  local c = CreateFrame("Frame", nil, s)
  c:SetSize(10, 10)
  s:SetScrollChild(c)
  s.contenido = c
  local barra = s.ScrollBar or (nombre and _G[nombre .. "ScrollBar"])
  if type(barra) ~= "table" then barra = nil end
  if barra then
    -- la plantilla la cuelga fuera del borde derecho y siempre a la vista: aquí va DENTRO de la lista (sus últimos 18 px,
    -- que el contenido deja libres) y solo cuando hay que desplazar. Fuera se montaba sobre lo que hubiera al lado.
    barra:ClearAllPoints()
    barra:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, -16)
    barra:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", 0, 16)
    -- la barra de la plantilla (dos flechas sueltas y un botón) no se enseña: sigue moviendo la lista con la
    -- rueda, y lo que se ve es una barra fina propia (abajo)
    s.scrollBarHideable = true
    barra:Hide()
    barra:HookScript("OnShow", function(self) self:Hide() end)
  end
  -- Barra fina: una guía de 4 px pegada al borde derecho y un tirador que se arrastra.
  local guia = CreateFrame("Frame", nil, s)
  guia:SetPoint("TOPRIGHT", s, "TOPRIGHT", -2, -2); guia:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -2, 2); guia:SetWidth(8)
  -- pegada al contenido (que mide ancho), dentro de su columna: con el borde del marco se iba encima del panel de al lado
  function s:BarraEn(ancho)
    guia:ClearAllPoints(); guia:SetPoint("TOPLEFT", s, "TOPLEFT", ancho + 3, 0); guia:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", ancho + 3, 0)
  end
  local carril = guia:CreateTexture(nil, "BACKGROUND"); carril:SetTexture(WHITE); carril:SetVertexColor(1, 1, 1, 0.10)
  carril:SetPoint("TOP", 0, 0); carril:SetPoint("BOTTOM", 0, 0); carril:SetWidth(4)
  local tirador = CreateFrame("Button", nil, guia); tirador:SetWidth(8); tirador:SetHeight(30)
  local tt = tirador:CreateTexture(nil, "ARTWORK"); tt:SetTexture(WHITE); tt:SetVertexColor(0.55, 0.60, 0.67, 1)
  tt:SetPoint("TOP", 0, 0); tt:SetPoint("BOTTOM", 0, 0); tt:SetWidth(4)
  guia._sinAuditar, tirador._sinAuditar = true, true   -- el banco de pruebas no los cuenta como contenido
  s.guia = guia; guia:Hide()
  local function Mover(valor)
    if barra and barra.SetValue then barra:SetValue(valor) else s:SetVerticalScroll(valor) end
  end
  local function Colocar()
    local rango = s:GetVerticalScrollRange() or 0
    local alto = guia:GetHeight() or 0
    if rango < 1 or alto < 40 then guia:Hide() return end
    guia:Show()
    local h = math.max(24, alto * alto / (alto + rango))
    tirador:SetHeight(h)
    local pos = math.max(0, math.min(1, (s:GetVerticalScroll() or 0) / rango))
    tirador:ClearAllPoints(); tirador:SetPoint("TOP", guia, "TOP", 0, -pos * (alto - h))
  end
  s.alMover = false   -- la lista que va dentro pone aquí quien pinta las filas que asoman: fn(posición o nil)
  local function ColocarSeguro(_, desde)
    if s.alMover then pcall(s.alMover, desde) end
    pcall(Colocar)
  end
  s:HookScript("OnScrollRangeChanged", function() ColocarSeguro() end)
  s:HookScript("OnVerticalScroll", ColocarSeguro)
  s:HookScript("OnSizeChanged", function() ColocarSeguro() end)
  s:HookScript("OnShow", function() ColocarSeguro() end)
  tirador:SetScript("OnMouseDown", function(self)
    local _, cy = GetCursorPosition()
    local escala = guia:GetEffectiveScale() or 1
    local agarre = (self:GetTop() or 0) - cy / escala
    self:SetScript("OnUpdate", function(yo)
      pcall(function()
        local _, y = GetCursorPosition()
        local alto, rango = guia:GetHeight() or 0, s:GetVerticalScrollRange() or 0
        local libre = alto - (yo:GetHeight() or 0)
        if libre <= 0 or rango <= 0 then return end
        local pos = math.max(0, math.min(1, ((guia:GetTop() or 0) - y / escala - agarre) / libre))
        Mover(pos * rango)
      end)
    end)
  end)
  tirador:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
  tirador:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
  if not conPlantilla then
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, d)
      local v = math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 40))
      self:SetVerticalScroll(v)
    end)
  end
  return s
end

-- Filtro, pestaña u opción: pastilla rellena como cualquier botón; la elegida, en brasa.
-- :Activar(si, n) pone el estado y, si se da, un número.
function UI.Chip(padre, texto, fn, tip)
  local b = CreateFrame("Button", nil, padre)
  b:SetHeight(24)
  UI.Redondo(b, C.boton[1], C.boton[2], C.boton[3], 1, 4); b.hi = UI.ResalteDentro(b)
  b.t = UI.Texto(b, "GameFontHighlightSmall"); b.t:SetPoint("CENTER")
  b.texto = texto
  local antes
  function b:Activar(si, n)
    self.activo, self.n = si, n
    local ahora = (si and "1|" or "0|") .. tostring(n or "") .. "|" .. tostring(self.texto) .. "|" .. tostring(UI.Letra(si and "Encendido" or "GameFontHighlightSmall"))
    if ahora == antes and (self.t:GetStringWidth() or 0) == self._w then return end
    antes = ahora
    UI.Encender(self.t, si)
    self.t:SetText(UI.Color(UI.SOBRE, self.texto) .. (n and UI.Color(si and UI.SOBRE or "ffccd3db", "  " .. n) or ""))
    local w = self.t:GetStringWidth()
    self._w = w or 0
    self.ancho = math.floor(((w and w > 0) and w or (#self.texto * 6)) + 20)
    self:SetWidth(self.ancho)
    local c = si and C.brasa or C.boton; self:Colores(c[1], c[2], c[3], 1)
  end
  b:SetScript("OnClick", function(self)
    local ok, err = pcall(fn, self)
    if not ok then FL.Diag("chip", tostring(err)) end
  end)
  b:Activar(false)
  if tip then UI.Tip(b, texto, tip) end
  return b
end
-- Filtro que se suma a otros: lleva casilla. Una pastilla en brasa es una sola opción; una casilla, las que quieras.
function UI.ChipMarca(padre, texto, fn, tip)
  local b = CreateFrame("Button", nil, padre)
  b:SetHeight(22)
  UI.Redondo(b, C.boton[1] * 0.72, C.boton[2] * 0.72, C.boton[3] * 0.72, 1, 4); b.hi = UI.ResalteDentro(b)
  b.caja = CreateFrame("Frame", nil, b); b.caja:SetSize(14, 14); b.caja:SetPoint("LEFT", 5, 0)
  UI.Redondo(b.caja, C.caja[1], C.caja[2], C.caja[3], 1, 3)
  b.marca = b.caja:CreateTexture(nil, "OVERLAY"); b.marca:SetTexture(CARPETA .. "Texturas\\Marca"); b.marca:SetAllPoints()
  b.t = UI.Texto(b, "GameFontHighlightSmall"); b.t:SetPoint("LEFT", 25, 0)
  b.texto = texto
  function b:Activar(si, n)
    self.activo, self.n = si, n
    self.marca:SetShown(si and true or false)
    local c = si and C.brasa or C.caja; self.caja:Colores(c[1], c[2], c[3], 1)
    self.t:SetText(UI.Color(UI.SOBRE, self.texto) .. (n and UI.Color("ffccd3db", "  " .. n) or ""))
    local w = self.t:GetStringWidth()
    self.ancho = math.floor(((w and w > 0) and w or (#self.texto * 6)) + 35)
    self:SetWidth(self.ancho)
  end
  b:SetScript("OnClick", function(self)
    local ok, err = pcall(fn, self)
    if not ok then FL.Diag("chip", tostring(err)) end
  end)
  b:Activar(false)
  if tip then UI.Tip(b, texto, tip) end
  return b
end
-- Coloca una fila de chips visibles, uno tras otro, desde (x, y) del padre.
function UI.FilaChips(lista, x, y)
  for _, b in ipairs(lista) do
    if b:IsShown() then b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, y); x = x + (b.ancho or b:GetWidth()) + 6 end   -- .ancho: el recién puesto por Activar
  end
  return x
end

-- Buscador con «Buscar» escrito dentro mientras está vacío.
function UI.Buscar(padre, ancho, tip, fn)
  local c = UI.Caja(padre, ancho, tip)
  c:Pista(L["Buscar"])
  c:SetScript("OnTextChanged", function(self) pcall(fn, (self:GetText() or ""):lower()) end)
  return c
end

-- Cabeceras de columnas: { { texto, x, ancho, justificado } }
-- Van sobre una franja oscura para que se distingan de las filas.
function UI.Franja(f) return UI.Fondo(f, C.hueco[1], C.hueco[2], C.hueco[3], 1) end
function UI.TextoColumna(padre, ancho)
  local t = UI.Texto(padre, "GameFontNormalSmall", ancho)
  local letra = UI.Letra("Columna"); if letra then pcall(t.SetFontObject, t, letra) end
  t:SetWordWrap(false)
  return t
end
-- x, ancho: los de las filas de debajo, para que la franja mida lo mismo que ellas.
function UI.Columnas(padre, y, cols, x, ancho)
  local l = {}
  local x0, x1 = 1e9, 0
  for _, c in ipairs(cols) do x0 = math.min(x0, c[2]); x1 = math.max(x1, c[2] + c[3]) end
  local franja = padre:CreateTexture(nil, "BACKGROUND"); franja:SetTexture(WHITE); franja:SetVertexColor(C.hueco[1], C.hueco[2], C.hueco[3], 1)
  franja:SetPoint("TOPLEFT", x or x0 - 8, y + 4); franja:SetSize(ancho or x1 - x0 + 16, 21)
  for i, c in ipairs(cols) do
    local t = UI.TextoColumna(padre, c[3])
    t:SetPoint("TOPLEFT", c[2], y)
    t:SetJustifyH(c[4] or "LEFT")
    t:SetText(c[1])
    l[i] = t
  end
  return l
end

-- Título de un bloque, con una línea fina debajo
function UI.Cabecera(padre, texto)
  local f = CreateFrame("Frame", nil, padre)
  f:SetHeight(24)
  f.t = UI.Texto(f, "GameFontNormal"); f.t:SetPoint("LEFT", 6, 0); f.t:SetText(texto)
  local l = f:CreateTexture(nil, "ARTWORK"); l:SetTexture(WHITE); l:SetVertexColor(C.linea[1], C.linea[2], C.linea[3], 1); l:SetHeight(1)
  l:SetPoint("BOTTOMLEFT", 6, 0); l:SetPoint("BOTTOMRIGHT", -6, 0)
  return f
end

-- Fila de lista que hace de título de grupo: hundida, con marca crema y sin resalte, para que no parezca un botón.
function UI.FilaTitulo(f, si)
  local m = rawget(f, "marcaT")
  if si and not m then
    m = f:CreateTexture(nil, "ARTWORK"); m:SetTexture(WHITE); m:SetVertexColor(1, 0.86, 0.62, 1)
    m:SetSize(3, 14); m:SetPoint("LEFT", 0, 0); f.marcaT = m
  end
  if m then m:SetShown(si) end
  if f.hi then f.hi:SetShown(not si) end
  if si and f.bg then f.bg:SetVertexColor(C.hueco[1], C.hueco[2], C.hueco[3], 1) end
end

-------------------------------------------------------------------------------
-- Guía visual de una pantalla: oscurece todo menos una zona, la enmarca en brasa y la explica en un globo, paso a paso.
-- pasos = { { zona, titulo, texto } }; zona es un marco, una lista de marcos o una función que los da. Lo que en ese momento
-- no se ve se salta. Se puede dejar en cualquier paso con «Saltar guía».
-------------------------------------------------------------------------------
local G
local function Zona(marco, z)
  if type(z) == "function" then local ok, r = pcall(z); z = ok and r or nil end
  if type(z) ~= "table" then return nil end
  local l = z.GetObjectType and { z } or z
  local x0, y0, x1, y1
  for _, f in pairs(l) do
    if type(f) == "table" and f.IsVisible and f:IsVisible() then
      local a, b, c, d = f:GetLeft(), f:GetBottom(), f:GetRight(), f:GetTop()
      if a and b and c and d then
        x0, y0, x1, y1 = math.min(x0 or a, a), math.min(y0 or b, b), math.max(x1 or c, c), math.max(y1 or d, d)
      end
    end
  end
  local mi, mb, md, ma = marco:GetLeft(), marco:GetBottom(), marco:GetRight(), marco:GetTop()
  if not (x0 and mi and mb and md and ma) then return nil end
  -- un poco de aire alrededor, sin salirse de la ventana; medido desde la esquina de arriba a la izquierda
  x0, y0, x1, y1 = math.max(mi, x0 - 5), math.max(mb, y0 - 5), math.min(md, x1 + 5), math.min(ma, y1 + 5)
  if x1 - x0 < 8 or y1 - y0 < 8 then return nil end
  return { x = x0 - mi, y = ma - y1, w = x1 - x0, h = y1 - y0, W = md - mi, H = ma - mb }
end

local GLOBO = 320
local function Montar(marco)
  G = CreateFrame("Frame", "OathboundGuia", marco); G:SetAllPoints(); G:EnableMouse(true)   -- los clics no pasan a lo de debajo
  G:Hide()
  G._sinAuditar = true
  G:SetScript("OnHide", function(self) self:Hide() end)   -- al cerrar la ventana (aspa o Escape) no se queda pendiente
  G.sombra = {}
  for i = 1, 4 do local t = G:CreateTexture(nil, "BACKGROUND"); t:SetTexture(WHITE); t:SetVertexColor(0, 0, 0, 0.80); G.sombra[i] = t end
  G.foco = CreateFrame("Frame", nil, G); UI.Borde(G.foco, 1, 0.50, 0.18, 1, 3)
  local b = CreateFrame("Frame", nil, G); b:SetWidth(GLOBO); G.globo = b
  UI.Redondo(b, C.panel[1], C.panel[2], C.panel[3], 1, 7, true)
  local raya = b:CreateTexture(nil, "ARTWORK"); raya:SetTexture(WHITE); raya:SetVertexColor(1, 0.50, 0.18, 1); raya:SetPoint("TOPLEFT", 8, -2); raya:SetPoint("TOPRIGHT", -8, -2); raya:SetHeight(3)
  b.paso = UI.Texto(b, "GameFontDisableSmall", 90); b.paso:SetPoint("TOPRIGHT", -14, -15); b.paso:SetJustifyH("RIGHT")
  b.t = UI.Texto(b, "GameFontNormalLarge", GLOBO - 110); b.t:SetPoint("TOPLEFT", 14, -14)
  b.x = UI.Texto(b, "GameFontHighlight", GLOBO - 28); b.x:SetPoint("TOPLEFT", b.t, "BOTTOMLEFT", 0, -8); b.x:SetSpacing(3)
  b.saltar = UI.Boton(b, L["Saltar guía"], 100, 26, function() G:Hide() end); b.saltar:SetPoint("BOTTOMLEFT", 12, 12)
  b.sig = UI.Boton(b, L["Siguiente"], 96, 26, function() G:Ir(1) end); b.sig:SetPoint("BOTTOMRIGHT", -12, 12); b.sig:Destacar(true)
  b.ant = UI.Boton(b, L["Atrás"], 68, 26, function() G:Ir(-1) end); b.ant:SetPoint("RIGHT", b.sig, "LEFT", -6, 0)
  function G:Pintar()
    local p, z = self.pasos[self.n], self.zonas[self.n]
    local s = self.sombra
    for i = 1, 4 do s[i]:ClearAllPoints() end
    s[1]:SetPoint("TOPLEFT"); s[1]:SetPoint("TOPRIGHT"); s[1]:SetHeight(math.max(0.01, z.y))
    s[2]:SetPoint("TOPLEFT", 0, -(z.y + z.h)); s[2]:SetPoint("BOTTOMRIGHT")
    s[3]:SetPoint("TOPLEFT", 0, -z.y); s[3]:SetSize(math.max(0.01, z.x), z.h)
    s[4]:SetPoint("TOPLEFT", z.x + z.w, -z.y); s[4]:SetSize(math.max(0.01, z.W - z.x - z.w), z.h)
    self.foco:ClearAllPoints(); self.foco:SetPoint("TOPLEFT", z.x, -z.y); self.foco:SetSize(z.w, z.h)
    local g = self.globo
    g.t:SetText(p[2]); g.x:SetText(p[3]); g.paso:SetText((L["%d de %d"]):format(self.n, #self.pasos))
    g.ant:SetShown(self.n > 1); g.sig:SetText(self.n < #self.pasos and L["Siguiente"] or L["Entendido"])
    g.saltar:SetShown(self.n < #self.pasos)
    local alto = 14 + (g.t:GetStringHeight() or 18) + 8 + (g.x:GetStringHeight() or 40) + 16 + 26 + 12
    g:SetHeight(alto)
    -- el globo, donde quepa: debajo, encima, a la derecha o a la izquierda; si no, dentro de la zona, abajo a la derecha
    local x, y = math.max(8, math.min(z.W - GLOBO - 8, z.x + z.w / 2 - GLOBO / 2)), nil
    if z.y + z.h + 10 + alto < z.H - 6 then y = z.y + z.h + 10
    elseif z.y - 10 - alto > 6 then y = z.y - 10 - alto
    else
      y = math.max(8, math.min(z.H - alto - 8, z.y + z.h / 2 - alto / 2))
      if z.x + z.w + 10 + GLOBO < z.W - 6 then x = z.x + z.w + 10
      elseif z.x - 10 - GLOBO > 6 then x = z.x - 10 - GLOBO
      else x, y = z.W - GLOBO - 20, z.H - alto - 20 end
    end
    g:ClearAllPoints(); g:SetPoint("TOPLEFT", x, -y)
  end
  function G:Ir(n)
    if self.n + n > #self.pasos then self:Hide() return end
    self.n = math.max(1, self.n + n); self:Pintar()
  end
end
-- Empieza la guía. Devuelve cuántos pasos tiene (0 = no hay nada que enseñar ahora mismo).
function UI.Guia(marco, pasos)
  if not G then Montar(marco) end
  local l, z = {}, {}
  for _, p in ipairs(pasos or {}) do
    local zona = Zona(marco, p[1])
    if zona then l[#l + 1] = p; z[#z + 1] = zona end
  end
  if #l == 0 then G:Hide() return 0 end
  G.pasos, G.zonas, G.n = l, z, 1
  G:SetFrameStrata("DIALOG")   -- un piso por encima de la ventana: tapa también listas y modelos
  G:Show(); G:Pintar()
  return #l
end
function UI.CerrarGuia() if G then G:Hide() end end
