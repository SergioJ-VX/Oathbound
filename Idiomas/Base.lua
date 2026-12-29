-- Oathbound: sistema de idiomas.
-- El código está escrito en español: cada texto se busca en FL.L["texto en español"]. Si el idioma del cliente
-- tiene traducción (Idiomas/xxXX.lua), se usa; si no, sale el español. Los marcadores %s %d deben conservarse.

local _, FL = ...

FL.L = setmetatable({}, { __index = function(_, k) return k end })
FL.IDIOMA = GetLocale and GetLocale() or "esES"

-- Registra una traducción: FL.Traducir("enUS", { ["Hola"] = "Hello" }). Varios códigos pueden compartir tabla.
function FL.Traducir(codigos, tabla)
  local mio = FL.IDIOMA
  for codigo in tostring(codigos):gmatch("[^,%s]+") do
    if codigo == mio then
      for k, v in pairs(tabla) do rawset(FL.L, k, v) end
      return true
    end
  end
  return false
end
