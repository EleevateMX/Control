-- Eleevate Control — semillas
--
-- El catalogo de modulos NO esta inventado: sale de partir el sistema que ya
-- corre en Shakeaholic y en Hojaldras Lily. Cada modulo de abajo agrupa
-- tablas que hoy existen de verdad en esos dos proyectos.
--
-- El ejercicio que lo justifica: los dos proyectos comparten 57 tablas
-- identicas. Lily tiene ademas `produccion` (lo horneado del dia) y
-- Shakeaholic no. Eso no es "otro sistema": es el mismo nucleo con un modulo
-- distinto activo. Escrito asi, se vende dos veces.

-- ---------------------------------------------------------------------------
-- Modulos
-- ---------------------------------------------------------------------------

insert into public.modulos
  (id, nombre, descripcion, categoria, obligatorio, requiere, tablas, version_actual, estado) values

('nucleo', 'Nucleo',
 'Vender y cobrar: productos, ordenes, pagos, turnos de caja, cortes, empleados y roles. Sin esto no hay POS.',
 'nucleo', true, '{}',
 '{productos,categorias,ordenes,orden_items,ventas,pagos,cajas,caja_cortes,empleados,roles,clientes,sucursales,parametros,app_users,intentos_pin}',
 '1.0.0', 'estable'),

('inventario', 'Inventario',
 'Insumos, almacenes, lotes, entradas de compra, transferencias y mermas. El stock baja solo cuando se cobra.',
 'operacion', false, '{nucleo}',
 '{insumos,insumo_categorias,almacenes,inventario_stock,inventario_movimientos,lotes,transferencias,transferencia_items,mermas,entradas_compra,entrada_lineas}',
 '1.0.0', 'estable'),

('costeo', 'Costeo',
 'La herramienta donde se cuesta el menu con insumos, mermas y margenes. Es la fuente de la verdad del catalogo: de aqui salen los productos que se venden, y el precio nunca se teclea dos veces.',
 'operacion', false, '{inventario}',
 '{recetas,costos_stock_sync,app_data,app_data_respaldos,observaciones}',
 '1.0.0', 'estable'),

('cocina', 'Pantallas de cocina',
 'Comandas en pantalla por estacion, en tiempo real. Cada categoria decide a que pantalla va.',
 'operacion', false, '{nucleo}',
 '{cocinas,pedidos_cocina,cocina_items}',
 '1.0.0', 'estable'),

('impresion', 'Impresion de comandas',
 'Cola de impresion en la base y un agente en la PC del local que la reclama y late. Si la PC se apaga, los trabajos esperan y salen al volver.',
 'operacion', false, '{cocina}',
 '{impresoras,trabajos_impresion,impresion_auditoria}',
 '1.0.0', 'estable'),

('kiosko', 'Kiosko de autoservicio',
 'El cliente arma su pedido en la barra y paga, o lo manda a caja. Incluye historial del pedido y nombres frecuentes.',
 'operacion', false, '{nucleo}',
 '{configuracion_kiosko,venta_confirmaciones,ordenes_auditoria}',
 '1.0.0', 'estable'),

('pantallas', 'Pantalla de folios',
 'La TV del local con los folios listos, y la senal para recargarla en remoto sin interrumpir una venta a medias.',
 'operacion', false, '{nucleo}',
 '{senales_pantallas}',
 '1.0.0', 'estable'),

('produccion', 'Produccion del dia',
 'Para negocios que hornean o preparan por lote: lo que salio del horno, lo que se merma, y lo disponible = producido menos vendido.',
 'operacion', false, '{inventario}',
 '{produccion}',
 '0.9.0', 'beta'),

('combos', 'Combos y extras',
 'Paquetes con precio propio y extras por producto (proteinas, boosters, empaque), con sobreprecio calculado en el servidor.',
 'crecimiento', false, '{costeo}',
 '{combo_items,producto_extras}',
 '1.0.0', 'estable'),

('promociones', 'Promociones y cupones',
 'Reglas de descuento con vigencia, y el registro de a que orden se le aplico cada una.',
 'crecimiento', false, '{nucleo}',
 '{promociones,promocion_aplicaciones,cupones}',
 '1.0.0', 'estable'),

('lealtad', 'Lealtad',
 'Puntos por compra ligados al cliente, con movimiento registrado: cuanto, de donde, en que folio, quien y cuanto quedo.',
 'crecimiento', false, '{nucleo}',
 '{mancuernas_movimientos,misiones,misiones_cumplidas}',
 '1.0.0', 'estable'),

('monedero', 'Monedero prepagado',
 'Saldo comprado por el cliente. Se lleva aparte de los puntos de promocion a proposito: es dinero que ya entro a la caja y se debe en producto.',
 'crecimiento', false, '{lealtad}',
 '{saldo_movimientos,paquetes_saldo}',
 '1.0.0', 'estable'),

('sellos', 'Tarjeta de sellos',
 'La de toda la vida: junta N y el siguiente va por la casa. Configurable por negocio.',
 'crecimiento', false, '{lealtad}',
 '{config_sellos,premios_sellos,sellos_movimientos}',
 '1.0.0', 'estable'),

('tarjetas-regalo', 'Tarjetas de regalo',
 'Tarjetas fisicas con saldo, activables en caja.',
 'crecimiento', false, '{nucleo}',
 '{tarjetas_regalo}',
 '1.0.0', 'estable'),

('catalogo-publicado', 'Publicar catalogo',
 'Guardar y publicar dejan de ser lo mismo: publicar ensena el diff (altas, bajas, renombres, precios) contra la ultima publicacion y solo al confirmar lo ven las pantallas.',
 'operacion', false, '{costeo}',
 '{catalogo_publicaciones}',
 '1.0.0', 'estable'),

('wifi-portal', 'Portal de wifi',
 'El cliente se registra para conectarse y se lleva un cupon de bienvenida. Es la via mas barata de llenar el padron de clientes.',
 'crecimiento', false, '{lealtad}',
 '{portal_eventos}',
 '0.9.0', 'beta'),

('clip', 'Cobro con terminal Clip',
 'Cobro con terminal fisica por API, con maquina de estados, barrido de pendientes y reconciliacion. La verdad del cobro se pregunta, no se escucha: el webhook es un timbre, no una fuente.',
 'integracion', false, '{nucleo}',
 '{}',
 '1.0.0', 'estable'),

('rewards-pwa', 'App del cliente',
 'La PWA de lealtad en el celular: saldo, sellos, metas, historial y recibo digital.',
 'crecimiento', false, '{lealtad}',
 '{}',
 '1.0.0', 'estable');

-- Los precios van vacios a proposito: el catalogo es tuyo y el modelo de
-- cobro tambien. Se llenan con `update public.modulos set precio_mensual = ...`
-- o desde el tablero.

-- ---------------------------------------------------------------------------
-- Giros
--
-- Un giro es un preset. Vender a la siguiente panaderia deja de ser "clonar
-- Shakeaholic y quitarle los scoops".
-- ---------------------------------------------------------------------------

insert into public.giros (clave, nombre, descripcion, modulos, semillas) values

('jugueria', 'Jugueria / protein bar',
 'Barra de bebidas preparadas y alimentos, con dos estaciones y catalogo costeado por receta.',
 '{nucleo,inventario,costeo,cocina,impresion,kiosko,pantallas,combos,promociones,lealtad,monedero,sellos,tarjetas-regalo,catalogo-publicado,clip,rewards-pwa}',
 '{"estaciones": ["barra", "cocina"], "categorias": ["Shakes", "Bebidas", "Alimentos", "Snacks", "Suplementos"]}'),

('panaderia', 'Panaderia / reposteria',
 'Mostrador con produccion por lote. Lo horneado del dia manda sobre lo disponible.',
 '{nucleo,inventario,costeo,cocina,impresion,kiosko,pantallas,produccion,combos,promociones,catalogo-publicado,clip}',
 '{"estaciones": ["horno", "mostrador"], "categorias": ["Panaderia", "Reposteria", "Bebidas", "Empaque"]}'),

('cafeteria', 'Cafeteria de especialidad',
 'Barra de cafe con alimentos ligeros. Una sola estacion.',
 '{nucleo,inventario,costeo,cocina,impresion,kiosko,pantallas,combos,promociones,lealtad,sellos,catalogo-publicado,clip}',
 '{"estaciones": ["barra"], "categorias": ["Cafe", "Bebidas frias", "Panaderia", "Alimentos"]}'),

('mostrador', 'Mostrador simple',
 'Lo minimo para cobrar y cortar caja. El punto de partida cuando el cliente todavia no sabe que necesita.',
 '{nucleo,inventario,costeo,kiosko,clip}',
 '{"estaciones": [], "categorias": []}');

-- ---------------------------------------------------------------------------
-- Version del nucleo
-- ---------------------------------------------------------------------------

insert into public.versiones (componente, version, canal, notas) values
  ('nucleo', '1.0.0', 'estable',
   'Punto de corte: lo que hoy corre en Shakeaholic y Hojaldras Lily, declarado como nucleo + modulos.');

-- ---------------------------------------------------------------------------
-- Los dos clientes que ya existen
--
-- OJO con los horarios: son una suposicion razonable, no un dato. Corrigelos
-- antes de fiarte de las alertas, porque de ellos depende que el tablero no
-- pase la noche en rojo ni se calle cuando deberia gritar.
-- ---------------------------------------------------------------------------

-- fn_alta_cliente() exige un operador autenticado, y durante una migracion no
-- hay ninguno. La semilla inserta directo y arma los modulos desde el giro.
do $semilla$
declare
  v_id     uuid;
  v_modulo text;
begin
  -- Shakeaholic
  insert into public.clientes
    (clave, nombre, giro, ciudad, proyecto_ref, repositorio, dominio, estado, horario)
  values
    ('shakeaholic', 'Shakeaholic', 'jugueria', 'Merida',
     'zyjtnaystsporbuzcmqk', 'EleevateMX/ventashake', 'shakeaholic.mx', 'activo',
     '{"lun":["11:00","21:00"],"mar":["11:00","21:00"],"mie":["11:00","21:00"],"jue":["11:00","21:00"],"vie":["11:00","22:00"],"sab":["11:00","22:00"],"dom":["12:00","20:00"]}'::jsonb)
  returning id into v_id;

  -- En orden de dependencia: el trigger rechaza un modulo cuyo requisito
  -- todavia no esta activo.
  foreach v_modulo in array public.fn_modulos_en_orden(
    (select modulos from public.giros where clave = 'jugueria') || array['wifi-portal'])
  loop
    insert into public.cliente_modulos (cliente_id, modulo_id, version)
    select v_id, v_modulo, m.version_actual from public.modulos m where m.id = v_modulo;
  end loop;

  -- Hojaldras Lily
  insert into public.clientes
    (clave, nombre, giro, ciudad, proyecto_ref, repositorio, estado, horario)
  values
    ('hojaldraslily', 'Hojaldras Lily', 'panaderia', 'Merida',
     'fzkdgqqvfkogmxdgqsxj', 'EleevateMX/hojaldraslily', 'activo',
     '{"lun":["07:00","20:00"],"mar":["07:00","20:00"],"mie":["07:00","20:00"],"jue":["07:00","20:00"],"vie":["07:00","20:00"],"sab":["07:00","20:00"],"dom":null}'::jsonb)
  returning id into v_id;

  foreach v_modulo in array public.fn_modulos_en_orden(
    (select modulos from public.giros where clave = 'panaderia'))
  loop
    insert into public.cliente_modulos (cliente_id, modulo_id, version)
    select v_id, v_modulo, m.version_actual from public.modulos m where m.id = v_modulo;
  end loop;
end
$semilla$;
