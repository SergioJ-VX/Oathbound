-- Oathbound: la guía visual de cada pantalla (icono de información, arriba a la derecha). Cada paso es
-- { zona, titulo, texto }; quien dibuja es UI.Guia (Estilo.lua) y lo que no está a la vista se salta solo.

local _, FL = ...
local L = FL.L
local UI = FL.UI

-- Primera fila a la vista de una lista que cumpla la condición.
local function Fila(lista, cond)
  for _, f in ipairs(lista and lista.filas or {}) do
    if f:IsShown() and (not cond or cond(f)) then return f end
  end
end
local function Valores(t) local l = {} for _, x in pairs(t or {}) do l[#l + 1] = x end return l end
local function ConId(f) return rawget(f, "id") ~= nil end
local function ConClave(f) return rawget(f, "clave") ~= nil end

local PASOS = {}
function PASOS.menu(v, F)
  local p = v.prox
  return {
    { F.lateral, L["Las secciones"], L["Todo está en esta columna. La que tienes abierta va en naranja."] },
    { { p.titulo, p.rotulo, p.papeles }, L["La próxima banda"], L["Qué banda toca, cuándo y cuánta gente falta de cada papel."] },
    { Valores(p.botones), L["Apúntate aquí"], L["Un clic y la hermandad ya lo sabe. Tu respuesta se queda en naranja y puedes cambiarla cuando quieras."] },
    { p.programar, L["Programar una banda"], L["No hay ninguna en el calendario. Desde aquí creas la siguiente."] },
    { Valores(v.cifras), L["Tus números"], L["EP es lo que ganas viniendo, GP lo que suma lo que te llevas. Pulsa una tarjeta para ver el detalle."] },
    { function() return { v.ultimos[1], v.ultimos[2], v.ultimos[3] } end, L["Últimos repartos"], L["Qué ha caído y quién se lo llevó. Pulsa una fila para abrir la ficha de ese jugador."] },
    { F.repartir, L["Repartir botín"], L["Solo oficiales: vuelve al reparto que tienes a medias. También con un clic en el icono del minimapa."] },
    { F.tarjeta, L["Tú"], L["Tu puesto y tu prioridad: cuanto más alta, antes eliges. Pulsa para abrir tu ficha."] },
    { F.info, L["Esta ayuda"], L["Cada pantalla tiene su propia guía en este icono."] },
  }
end
function PASOS.botin(v, F)
  return {
    { F.hermanas, L["Dos pestañas"], L["En «Botín de banda» marcas lo que quieres. En «Mi lista» lo ordenas."] },
    { v.bandas, L["1. Elige la banda"], L["La elegida va en naranja."] },
    { v.retratos, L["2. Elige el jefe"], L["Cada retrato es un jefe. «Todo» enseña el botín de la banda entera."] },
    { v.chips, L["3. Filtra si hace falta"], L["Elige una: todo, armadura, armas... El número es cuántos objetos verás."] },
    { v.tipos, L["Afina el tipo"], L["Aquí puedes marcar varios a la vez. El primer botón los enseña todos otra vez."] },
    { v.buscar, L["O búscalo"], L["Escribe parte del nombre del objeto o del jefe."] },
    { function() return Fila(v.objetos, ConId).quieren end, L["Quién más lo pide"], L["Los primeros en la cola para ese objeto."] },
    { function() local f = Fila(v.objetos, function(x) return ConId(x) and x.ms:IsShown() end); return { f.ms, f.os } end, L["4. Márcalo"], L["Principal: para tu especialización de siempre. Segunda: cuesta menos, pero va detrás de cualquier Principal. Pulsa otra vez y se quita."] },
  }
end
function PASOS.inicio(v)
  return {
    { function() return Fila(v.deseos) end, L["Lo que quieres, en orden"], L["El 1 es lo que más quieres. A la derecha ves en qué puesto vas para cada cosa."] },
    { function() local f = Fila(v.deseos); return { f.sube, f.baja, f.quita } end, L["Ordena o quita"], L["Las flechas suben y bajan el objeto. El aspa lo saca de tu lista."] },
    { v.ir, L["Añadir objetos"], L["Te lleva al botín para marcar más."] },
    { v.panMovs, L["Tus últimos movimientos"], L["En verde los EP que ganas; en naranja los GP de lo que recibes. Pulsa uno de un jefe para ver ese combate."] },
  }
end
function PASOS.clasif(v)
  return {
    { v.lista.s, L["El orden de reparto"], L["Quien está más arriba elige antes. Pulsa a alguien para ver abajo su detalle; con el botón derecho abres su ficha."] },
    { function() local f = Fila(v.lista); return { f.barra, f.pr } end, L["Prioridad"], L["Es EP dividido entre GP. Sube viniendo a las bandas y baja al llevarte botín."] },
    { function() return Fila(v.lista).sube end, L["Para subir"], L["Los EP que le faltan para alcanzar al de arriba."] },
    { v.banda, L["Solo mi banda"], L["Deja solo a quien está ahora en tu grupo."] },
    { v.buscar, L["Buscar"], L["Escribe parte de un nombre."] },
    { v.panDet, L["El jugador elegido"], L["Lo último que ha recibido y lo que tiene pedido."] },
  }
end
function PASOS.historial(v)
  return {
    { v.ordenFiltros, L["Qué quieres ver"], L["Todo junto, solo los objetos o solo los puntos."] },
    { v.buscar, L["Buscar"], L["Por jugador u objeto."] },
    { v.lista.s, L["Noche a noche"], L["Cada franja es una noche; debajo, lo que pasó. Pasa el ratón por una línea para ver quién la apuntó y por qué."] },
    { v.anular, L["Anular un apunte"], L["Solo oficiales: elige una línea, escribe el motivo y anúlala. No se borra, queda en gris."] },
  }
end
function PASOS.calendario(v)
  local function De(campo, tipo) return function() return Fila(v.detalle, function(f) return f[campo]:IsShown() end) end end
  return {
    { v.nueva, L["Nueva banda"], L["Solo oficiales: programa otra sin tocar las que ya hay."] },
    { function() return v.lista.filas end, L["Las bandas"], L["Una tarjeta por banda. Pulsa una para verla a la derecha."] },
    { function() return Fila(v.detalle, function(f) return f.botones[1]:IsShown() end).botones end, L["Apúntate"], L["Tu respuesta se queda en naranja. Si está completa, pasas a reserva. Quien descansa entra el primero en la siguiente raid."] },
    { function() local l = {} for _, f in ipairs(v.detalle.filas) do if f:IsShown() and f.tabla:IsShown() then l[#l + 1] = f end end return l end, L["Quién va"], L["Por papel y con el color de su clase. El número dice cuántos hay de los que hacen falta. Pulsa un nombre para ver su ficha."] },
    { function() local f = De("cancelar")(); return { f.repetir, f.editar, f.cancelar } end, L["Cambiarla"], L["Solo oficiales: repetirla la semana que viene, cambiar el día o cancelarla."] },
    { v.form, L["Programar"], L["Elige la banda, el día y la hora, y pulsa «Crear»."] },
    { v.pasadas, L["Las que ya pasaron"], L["Márcalo para ver también las pasadas y las canceladas."] },
  }
end
function PASOS.bandas(v)
  return {
    { v.vacio, L["Progreso"], L["Aquí salen las bandas ya jugadas: qué jefes cayeron, quién fue y qué se repartió."] },
    { function() local l = {} for _, f in ipairs(v.lista.filas) do if f:IsShown() and ConId(f) then l[#l + 1] = f end end return l end, L["Las noches jugadas"], L["Pulsa una tarjeta para ver cómo fue."] },
    { v.cabecera, L["Resumen de la noche"], L["Cuántos jefes cayeron."] },
    { v.detalle.s, L["Jefe a jefe"], L["Pulsa un jefe con hora para ver lo mejor de ese combate. Debajo, los destacados de la noche, quién vino y el botín."] },
  }
end
function PASOS.reglas(v)
  return {
    { v.cajas, L["Los puntos"], L["Ganas EP viniendo, sumas GP al llevarte algo y va antes quien más aporta."] },
    { v.orden, L["Quién se lo lleva"], L["Por orden: el primer grupo que lo pida se lo lleva."] },
    { v.verDetalle, L["Ver detalle"], L["Lo que cuesta cada ranura y los casos raros, por si hay dudas en un reparto."] },
  }
end
function PASOS.roster(v)
  return {
    { Valores(v.ambitos), L["Qué grupo miras"], L["La raid de 20, los dos grupos de 10, la próxima banda o la gente que tienes ahora."] },
    { v.lista.s, L["La gente"], L["Pulsa a alguien para elegirlo. Con el botón derecho abres su ficha."] },
    { v.panFalta, L["Qué falta"], L["Cuántos tienes de cada papel, los avisos y lo que cubren vuestras clases."] },
    { v.panElegido, L["El elegido"], L["Dale plaza, papel y grupo. Pulsar otra vez lo que está en naranja lo quita."] },
    { { v.proponer, v.repartir }, L["Que lo haga solo"], L["Rellena los huecos con quien ya cumple, o parte la raid en dos de 10."] },
    { v.anuncio, L["Texto de reclutamiento"], L["Haz clic y cópialo con Ctrl+C."] },
  }
end
function PASOS.oficial(v)
  return {
    { v.panRapido, L["Lo de siempre, en un clic"], L["EP a toda la banda por jefe o por puntualidad, y la ventana de reparto. El modo de prueba es para practicar sin tocar nada."] },
    { v.panGente, L["1. A quién"], L["Marca a uno o a varios."] },
    { v.tipos, L["2. Qué"], L["Dar EP, entregar un objeto o ajustar GP."] },
    { v.filaC, L["3. Cuánto y por qué"], L["El motivo lo lee toda la hermandad."] },
    { v.apuntar, L["4. Apuntar"], L["Se guarda en el libro y llega a todos."] },
    { v.panTanques, L["Tanques con prioridad"], L["Van primero en las piezas de tanque."] },
  }
end
function PASOS.admin(v)
  return {
    { v.ordenSubs, L["Tres apartados"], L["Las reglas del reparto, quién manda y quién tiene el addon."] },
    { Valores(v.reglas:IsShown() and v.cajas or nil), L["Los números"], L["Cambia la cifra que quieras. Al pasar el ratón, abajo se explica qué hace."] },
    { { v.epAuto[0], v.epAuto[1], v.dados10[0], v.dados10[1] }, L["Con un clic"], L["Lo de este lado se guarda al pulsarlo."] },
    { v.guardar, L["Guardar"], L["Guarda los números de la izquierda y los manda a la hermandad."] },
    { v.listaRoles.s, L["Roles"], L["Haz oficial o administrador a quien quieras."] },
    { v.addonS, L["Quién tiene el addon"], L["Y con qué versión, para saber a quién avisar."] },
  }
end
function PASOS.ficha(v, F)
  return {
    { v.panDatos, L["El jugador"], L["Sus puntos, su asistencia, su equipo y lo que tiene pedido."] },
    { v.hist.s, L["Todos sus apuntes"], L["Cada EP ganado y cada objeto recibido, de lo más reciente a lo más antiguo."] },
    { F.volver, L["Volver"], L["A la pantalla de la que venías."] },
  }
end
FL.PASOS_GUIA = PASOS

-- Abre la guía de la pantalla que se está viendo.
function FL.VerGuia()
  local cual, F = FL.VistaActual()
  local fn = PASOS[cual]
  if not (fn and F and F:IsShown() and FL.G()) then return 0 end
  local ok, pasos = pcall(fn, FL.vistas[cual], F)
  if not ok then FL.Diag("guia:" .. cual, tostring(pasos)); return 0 end
  return UI.Guia(F, pasos)
end
