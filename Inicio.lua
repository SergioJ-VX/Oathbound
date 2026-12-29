-- Oathbound: registro de la hermandad.
-- No hay servidor: "registrar" es que el maestro de hermandad (rango 0) configure el libro una vez desde el juego.
-- Al entrar, si el libro de su hermandad está vacío, al maestro le sale un asistente de 3 pasos: hermandad, reglas y
-- roles. Al terminar se apuntan las reglas, los roles y un apunte "inicio" (hermandad registrada) que ven todos.
-- /ob registro lo abre a mano (administradores).

local _, FL = ...
local L = FL.L
local UI = FL.UI

local V
local paso = 1
local PASOS = 3

local function Registro()
  local c = FL.G() and FL.Calcular()
  return c and c.inicio
end
FL.Registro = Registro

local function Nombres(texto)
  local l = {}
  for n in (texto or ""):gmatch("[^,]+") do
    n = n:gsub("^%s+", ""):gsub("%s+$", "")
    local k = n ~= "" and FL.Clave(n)
    if k then l[#l + 1] = k end
  end
  return l
end

local function Construir()
  V = UI.Dialogo("OathboundRegistro", 560, 440, L["Registrar la hermandad"])
  V:SetPoint("CENTER", 0, 60)
  V.cab = UI.Texto(V, "GameFontNormalLarge", 500); V.cab:SetPoint("TOPLEFT", 20, -34)
  V.pasoTxt = UI.Texto(V, "GameFontDisableSmall", 200); V.pasoTxt:SetPoint("TOPRIGHT", -20, -38); V.pasoTxt:SetJustifyH("RIGHT")
  V.paginas = {}
  for i = 1, PASOS do
    local p = CreateFrame("Frame", nil, V); p:SetPoint("TOPLEFT", 16, -60); p:SetPoint("BOTTOMRIGHT", -16, 48); p:Hide()
    V.paginas[i] = p
  end
  -- paso 1: la hermandad
  local p1 = V.paginas[1]
  p1.texto = UI.Texto(p1, "GameFontHighlight", 510); p1.texto:SetPoint("TOPLEFT", 4, -4); p1.texto:SetSpacing(4)
  p1.notaEt = UI.Texto(p1, "GameFontNormalSmall", 400); p1.notaEt:SetPoint("TOPLEFT", 4, -170); p1.notaEt:SetText(L["Nota para los miembros (opcional, sale en el historial)"])
  p1.nota = UI.Caja(p1, 480); p1.nota:SetPoint("TOPLEFT", 8, -186)
  -- paso 2: reglas
  local p2 = V.paginas[2]
  p2.intro = UI.Texto(p2, "GameFontHighlight", 510); p2.intro:SetPoint("TOPLEFT", 4, -4)
  p2.intro:SetText(L["Valores recomendados. Se pueden cambiar después en Administración > Reglas, y cada cambio queda en el historial."])
  p2.cajas = {}
  for i, k in ipairs(FL.REGLAS_ORDEN) do
    local y = -36 - (i - 1) * 36
    local t = UI.Texto(p2, "GameFontNormal", 230); t:SetPoint("TOPLEFT", 4, y); t:SetText(FL.REGLAS_NOMBRE[k])
    local e = UI.Caja(p2, 60, FL.REGLAS_AYUDA[k]); e:SetPoint("TOPLEFT", 240, y + 4)
    local a = UI.Texto(p2, "GameFontDisableSmall", 200); a:SetPoint("TOPLEFT", 312, y); a:SetText(FL.REGLAS_AYUDA[k]); a:SetHeight(36)
    p2.cajas[k] = e
  end
  -- paso 3: roles
  local p3 = V.paginas[3]
  p3.intro = UI.Texto(p3, "GameFontHighlight", 510); p3.intro:SetPoint("TOPLEFT", 4, -4); p3.intro:SetSpacing(3)
  p3.adminEt = UI.Texto(p3, "GameFontNormalSmall", 480); p3.adminEt:SetPoint("TOPLEFT", 4, -96); p3.adminEt:SetText(L["Administradores (tus otros personajes y quien quieras; separados por comas)"])
  p3.admins = UI.Caja(p3, 480); p3.admins:SetPoint("TOPLEFT", 8, -112)
  p3.ofiEt = UI.Texto(p3, "GameFontNormalSmall", 480); p3.ofiEt:SetPoint("TOPLEFT", 4, -150); p3.ofiEt:SetText(L["Oficiales por nombre (los rangos de oficial ya cuentan solos)"])
  p3.oficiales = UI.Caja(p3, 480); p3.oficiales:SetPoint("TOPLEFT", 8, -166)
  p3.resumen = UI.Texto(p3, "GameFontHighlightSmall", 510); p3.resumen:SetPoint("TOPLEFT", 4, -210); p3.resumen:SetSpacing(3)
  -- botones
  V.atras = UI.Boton(V, L["Atrás"], 100, 24, function() paso = math.max(1, paso - 1); FL.PintarRegistro() end)
  V.atras:SetPoint("BOTTOMLEFT", 16, 14)
  V.luego = UI.Boton(V, L["Más tarde"], 100, 24, function() V:Hide() end, L["Se vuelve a abrir con /ob registro."])
  V.luego:SetPoint("LEFT", V.atras, "RIGHT", 6, 0)
  V.sig = UI.Boton(V, L["Siguiente"], 140, 24, function()
    if paso < PASOS then paso = paso + 1; FL.PintarRegistro() else FL.TerminarRegistro() end
  end)
  V.sig:SetPoint("BOTTOMRIGHT", -16, 14); V.sig:Destacar()
end

function FL.PintarRegistro()
  if not V then Construir() end
  local g = FL.G()
  local k = FL.ClaveGremio() or L["Sin hermandad"]
  local yo = FL.Yo()
  local n, conAddon = 0, 0
  for clave in pairs(FL.roster) do n = n + 1; if g and g.fichas[clave] then conAddon = conAddon + 1 end end
  V.pasoTxt:SetText((L["Paso %d de %d"]):format(paso, PASOS))
  for i, p in ipairs(V.paginas) do p:SetShown(i == paso) end
  V.atras:SetEnabled(paso > 1)
  V.sig:SetText(paso < PASOS and L["Siguiente"] or L["Registrar y empezar"])
  local reg = Registro()
  if paso == 1 then
    V.cab:SetText(L["Tu hermandad"])
    local l = {
      (L["Hermandad: |cffff8a3c%s|r · %d miembros, %d con el addon"]):format(k, n, conAddon),
      (L["Lo registras tú: %s (%s)"]):format(FL.Color(yo), FL.NOMBRE_ROL[FL.Rol()]),
      "",
      L["Oathbound no tiene servidor: el libro de puntos vive en los addons de los miembros y se copia entre ellos. Registrar la hermandad es dejar escritas las reglas y quién manda, para que todos vean lo mismo desde el primer día."],
      reg and UI.Color("ffff7f50", (L["Ya estaba registrada por %s el %s. Si sigues, solo se apuntan reglas y roles."]):format(FL.Corto(reg.a), FL.Fecha(reg.t))) or "",
    }
    V.paginas[1].texto:SetText(table.concat(l, "\n"))
  elseif paso == 2 then
    V.cab:SetText(L["Reglas del reparto"])
    local r = FL.Reglas()
    for key, e in pairs(V.paginas[2].cajas) do if not e:HasFocus() and e:GetText() == "" then e:SetText(FL.Num(r[key])) end end
  else
    V.cab:SetText(L["Quién manda"])
    local p3 = V.paginas[3]
    p3.intro:SetText(L["El maestro de hermandad (rango 0) siempre es administrador. Los administradores cambian reglas y nombran roles; los oficiales apuntan puntos y llevan el reparto. Los rangos de hermandad hasta el número elegido en las reglas cuentan como oficiales sin nombrarlos."])
    local rangoOf = FL.LeerNum(V.paginas[2].cajas.rangoOficial:GetText()) or FL.Reglas().rangoOficial or 1
    local porRango = {}
    for clave, m in pairs(FL.roster) do if m.rango and m.rango <= rangoOf and m.rango > 0 then porRango[#porRango + 1] = FL.Color(clave) end end
    table.sort(porRango)
    p3.resumen:SetText((L["Oficiales por rango ahora mismo (%d): %s"]):format(#porRango, #porRango > 0 and table.concat(porRango, ", ") or "-"))
  end
  V:Show()
end

function FL.AbrirRegistro(aMano)
  if not FL.G() then FL.Msg(L["No estás en una hermandad."]) return end
  if not FL.EsAdmin() then FL.Msg(L["El registro lo hace el maestro de hermandad o un administrador."]) return end
  paso = 1
  FL.PintarRegistro()
end

function FL.TerminarRegistro()
  local p2, p3 = V.paginas[2], V.paginas[3]
  local r = FL.Reglas()
  local cambios, n = {}, 0
  for k, e in pairs(p2.cajas) do
    local x = FL.LeerNum(e:GetText())
    if x and x ~= r[k] then cambios[k] = x; n = n + 1 end
  end
  local hechos = {}
  if n > 0 then
    local e, err = FL.Apuntar({ k = "reglas", c = cambios, m = L["Registro de la hermandad"] })
    if not e then FL.Msg(err) return end
    hechos[#hechos + 1] = (L["%d reglas"]):format(n)
  end
  local yo = FL.Yo()
  local nAdm, nOfi = 0, 0
  for _, k in ipairs(Nombres(p3.admins:GetText())) do
    if k ~= yo then local e, err = FL.Apuntar({ k = "rol", p = { k }, z = "admin", m = L["Registro de la hermandad"] }); if e then nAdm = nAdm + 1 else FL.Msg(err) end end
  end
  for _, k in ipairs(Nombres(p3.oficiales:GetText())) do
    local e, err = FL.Apuntar({ k = "rol", p = { k }, z = "oficial", m = L["Registro de la hermandad"] }); if e then nOfi = nOfi + 1 else FL.Msg(err) end
  end
  if nAdm > 0 then hechos[#hechos + 1] = (L["%d administradores"]):format(nAdm) end
  if nOfi > 0 then hechos[#hechos + 1] = (L["%d oficiales"]):format(nOfi) end
  if not Registro() then
    local nota = V.paginas[1].nota:GetText() or ""
    local e, err = FL.Apuntar({ k = "inicio", m = FL.ClaveGremio() or "?", n = nota ~= "" and nota or nil })
    if not e then FL.Msg(err) return end
    hechos[#hechos + 1] = L["hermandad registrada"]
  end
  V:Hide()
  FL.Msg((L["Listo: %s. Todo queda en el historial y llega a los miembros con el addon."]):format(#hechos > 0 and table.concat(hechos, ", ") or L["sin cambios"]))
  FL.Mostrar("inicio")
end

-- Al entrar: el maestro ve el asistente si el libro está vacío; los demás, un aviso de que falta el registro.
local avisado
local function Comprobar()
  if avisado then return end
  local g = FL.G()
  if not g or not FL.rosterListo then return end
  avisado = true
  if Registro() then return end
  local vacio = next(g.libro) == nil
  if FL.Rango() == 0 then
    if vacio then FL.AbrirRegistro() else FL.Msg(L["Tu hermandad usa el addon pero no está registrada: /ob registro deja escritas las reglas y los roles para todos."]) end
  elseif vacio then
    FL.Msg(L["La hermandad aún no está registrada: el maestro de hermandad verá el asistente al entrar (o /ob registro)."])
  end
end

FL.Evento("PLAYER_ENTERING_WORLD", function()
  -- se espera a que la sincronización traiga el libro de los demás antes de dar por vacío el de la hermandad
  C_Timer.After(25, Comprobar)
end)
