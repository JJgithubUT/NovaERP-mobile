# Plantilla — Sprint 9 (EP06 Inventario)

Esto es lo que debe contener el commit **"Plantilla (para rama develop) - Sprint 9"**: la **base compartida** de EP06 y **una ranura vacía por historia**. Compila sola, no hace nada todavía en las pantallas de las HU y deja `main` intacto.

## Cómo aplicarla

1. En la rama `develop`, **copia el contenido de esta carpeta** (sin este `LEEME.md`) sobre la raíz del proyecto, respetando las rutas (reemplaza los archivos que ya existan).
2. `flutter pub get` · `flutter analyze lib test` · `flutter test`.
3. Commit y PR/merge como siempre.

**Resultado esperado:** `flutter analyze` termina con código 1 por **3 avisos `info` que ya existían** (`app_theme.dart`, `custom_button.dart` y `sessions_screen.dart`): no los corrijan. `flutter test` pasa **132 pruebas**. En la app, la sección **Inventario** aparece con sus pestañas según permisos y cada pestaña o formulario de una HU muestra un marcador "HUxx: ... pendiente".

## 1. Archivos del proyecto que se modifican (14)

| Archivo | Qué cambia |
|---|---|
| `lib/core/auth/permisos.dart` | `kardexLeer` pasa de `puertaReportes` a `puertaInventario`: el kardex vive en Inventario, y quien solo tiene ese permiso ya no ve un Reportes vacío. |
| `lib/core/config/api_constants.dart` | Rutas de inventario (`productos`, `almacenes`, `movimientos`, `ajustes`, `transferencias`, `stockDisponible`, `kardex`, `valuacion`, `alertasStockMinimo`, `alertaNotificar(id)`). |
| `lib/core/config/app_colors.dart` | `textSecondary`: gris con contraste suficiente para texto (el `grey` de siempre queda para iconos y bordes). |
| `lib/core/config/app_theme.dart` | Tema: el texto sin color propio y las sugerencias de los campos usan `textSecondary` (antes #AFAFAF, contraste 2.2:1) y los `Divider` dejan de salir negros. |
| `lib/core/network/api_client.dart` | `adaptadorParaPruebas` (solo pruebas) y `ApiException.extra` con el cuerpo del error. |
| `lib/core/network/api_exception.dart` | `extra`: el cuerpo completo del error (por ejemplo `stock_actual` del 422 de stock insuficiente). |
| `lib/core/utils/formato.dart` | `cantidad` y `moneda` leen con `Decimal` (notación científica del backend, negativos con el signo antes del símbolo); nuevo `dia`. |
| `lib/core/widgets/accion_tile.dart` | La fila deshabilitada conserva su texto legible (gris de texto, no el gris de los iconos). |
| `lib/core/widgets/campo_formulario.dart` | Parámetros opcionales (`hint`, `ayuda`, `maxLength`, `maxLines`, `formateadores`, `accionTeclado`, `alEnviar`), el error ya no se corta en una línea y la etiqueta se une al campo para el lector de pantalla; los usos anteriores no cambian. |
| `lib/core/widgets/lista_paginada.dart` | El mensaje de error usa `textSecondary`; cualquier fallo inesperado de la consulta se muestra como error (antes el indicador giraba para siempre); `recargar()` vuelve al tope (cambiar un filtro estando abajo dejaba ver solo las últimas filas) y la lista pide sola la página siguiente si lo cargado no llena la pantalla. Parámetro opcional `causaDelError`: una línea de causa bajo el texto fijo del error ("No se pudo conectar con el servidor…"), sin la URL técnica; los mensajes de vacío y de error se pueden desplazar (con letra grande en un teléfono chico se desbordaban). |
| `lib/providers/auth_provider.dart` | `veCostos` (el costo de referencia solo para quien edita productos o ve la valuación) y `simularContexto` (solo pruebas). |
| `lib/screens/home/home_screen.dart` | Sección **Inventario** entre Inicio y Personal (si el usuario tiene algún permiso de la puerta de inventario). Con seis destinos la barra usa letra de 11 sp (si no, "Inventario" se corta) y gris de texto en los no seleccionados. |
| `lib/screens/reports/reportes_screen.dart` | Pestaña **Valuación** (HU68) con `inventario:valuacion:leer`. |
| `test/lista_paginada_test.dart` | Pruebas nuevas: `recargar()` vuelve al tope; la lista pide páginas hasta llenar la pantalla; los mensajes de vacío y de error no se desbordan con la letra al doble; y la línea de causa (`causaDelError`). |

## 2. Base nueva de EP06 (19 archivos)

| Archivo | Qué es |
|---|---|
| `lib/core/utils/decimal.dart` | `Decimal`: aritmética exacta (sumas, saldos, totales) sin `double`; lee la notación científica del backend ("0E-7"). |
| `lib/core/utils/validadores.dart` | `Validadores`: reglas del backend (número estricto, topes 9.3 y 10.4) y formateadores de teclado. |
| `lib/models/inventario.dart` | Modelos completos: `Producto`, `Almacen`, `StockDisponible`, `MovimientoKardex`, `Valuacion`, `AlertaStock`. |
| `lib/providers/inventario_cambios.dart` | `InventarioCambios`: aviso global de "el inventario cambió" (movimiento, ajuste, transferencia, edición o baja de un producto). Las pantallas abiertas (pestañas de Inventario y Valuación de Reportes) se recargan solas. |
| `lib/screens/inventory/detalle_producto.dart` | Ficha del producto: datos, existencias por almacén (marca *En el mínimo* o *Por debajo del mínimo* con la regla de las alertas) y las acciones de HU59 y HU60. |
| `lib/screens/inventory/inventario_screen.dart` | Pantalla del módulo: pestañas y acciones según permisos, botón "+" (su menú se desplaza: en un teléfono de 640 dp de alto las cinco acciones no cabían) y refresco de pestañas (escucha `InventarioCambios`). |
| `lib/screens/inventory/widgets/chip_filtro.dart` | `ChipFiltro`: pastilla de filtro con su "x". |
| `lib/screens/inventory/widgets/mensajes_error.dart` | `textoDeError`: el mensaje del criterio primero y la causa del servidor después. |
| `lib/screens/inventory/widgets/pantalla_formulario.dart` | `PantallaFormulario` (armazón desplazable de los formularios), `llevarAlPrimerError` (si falta un campo que quedó fuera de la vista, el botón sube al primero) y `AvisoError`. |
| `lib/screens/inventory/widgets/selectores.dart` | `elegirProducto`, `elegirAlmacen` y `CampoSeleccion`. |
| `lib/screens/inventory/widgets/tarjeta_existencia.dart` | `TarjetaExistencia`: existencia y saldo resultante para los formularios de stock. |
| `lib/services/inventario_service.dart` | Servicio con la BASE hecha (`productos`, `almacenes`, `almacenesActivos`, `stockDisponible`, `existencias`, `existenciaEn`) y **un bloque vacío por HU**. |
| `test/ayuda/api_falsa.dart` | `ApiFalsa`: backend simulado para las pruebas de pantallas. |
| `test/decimal_test.dart` | Pruebas de `Decimal` y `Formato`. |
| `test/inventario_base_test.dart` | Pruebas de la base: textos de error, puertas, selectores, chip y tarjeta de existencia, la ficha del producto frente al mínimo y `PantallaFormulario`. |
| `test/inventario_modelo_test.dart` | Forma real de los modelos (datos de la base de desarrollo). |
| `test/inventario_screen_test.dart` | Pestañas y acciones por permiso; el menú "+" en una pantalla de 640 dp y con la letra al doble. |
| `test/inventario_service_test.dart` | Consultas de la BASE del servicio. |
| `test/validadores_test.dart` | Pruebas de `Validadores`. |

## 3. Ranuras vacías por historia (13 archivos)

Cada una trae en su cabecera la **guía**, los **criterios del issue** y el **contrato** (nombres) que usa la pantalla base: **conserven los nombres y las firmas**. El cuerpo es un marcador `TODO(HUxx)`.

| HU | Issue | Archivo | Contrato |
|---|---|---|---|
| HU57 | #16 | `lib/screens/inventory/forms/producto_form.dart` | `abrirAltaProducto(context)` → bool |
| HU58 | #18 | `lib/screens/inventory/widgets/productos_tab.dart` | `ProductosTab` / `ProductosTabState.recargar()` |
| HU59 | #17 | `lib/screens/inventory/widgets/accion_editar_producto.dart` | `AccionEditarProducto(producto, onEditado)` (la HU crea `forms/editar_producto_form.dart`) |
| HU60 | #15 | `lib/screens/inventory/widgets/accion_baja_producto.dart` | `AccionBajaProducto(producto, activo, onBaja)` |
| HU61 | #14 | `lib/screens/inventory/forms/almacen_form.dart y widgets/almacenes_tab.dart` | `abrirAltaAlmacen(context)` → bool; `AlmacenesTab` / `AlmacenesTabState.recargar()` |
| HU62 | #11 | `lib/screens/inventory/forms/movimiento_form.dart` | `abrirMovimiento(context)` → bool |
| HU63 | #9 | `lib/screens/inventory/widgets/stock_tab.dart` | `StockTab` / `StockTabState.recargar()` |
| HU64 | #8 | `lib/screens/inventory/forms/ajuste_form.dart` | `abrirAjuste(context)` → bool |
| HU65 | #7 | `lib/screens/inventory/forms/transferencia_form.dart` | `abrirTransferencia(context)` → bool |
| HU66 | #6 | `lib/screens/inventory/widgets/kardex_tab.dart` | `KardexTab` / `KardexTabState.recargar()` (la HU crea `kardex_saldos.dart` y `kardex_csv.dart`) |
| HU67 | #5 | `lib/screens/inventory/widgets/alertas_stock_tab.dart` | `AlertasStockTab` / `AlertasStockTabState.recargar()` |
| HU68 | #4 | `lib/screens/reports/widgets/valuacion_tab.dart` | `ValuacionTab` / `ValuacionTabState.recargar()` (vive en Reportes) |

El servicio (`lib/services/inventario_service.dart`) trae un **bloque por HU** (banner `// HUxx - ...`), con el contrato en el comentario y un `throw UnimplementedError`. Cada HU implementa **solo su bloque**.

## 4. Decisiones de diseño que conviene conocer

- **Kardex en Inventario y Valuación en Reportes**, como en la app terminada. Por eso `kardexLeer` cambia de puerta.
- **Un botón "+"** reúne las cinco altas (producto, almacén, movimiento, ajuste, transferencia) y solo ofrece las que el usuario puede hacer **y** puede completar (por ejemplo, un movimiento exige poder leer productos y almacenes).
- **La ficha del producto** (`detalle_producto.dart`) aloja las acciones de edición (HU59) y baja (HU60) para que cada HU tenga su propio archivo.
- Los defectos de la app terminada que **no** se repiten: pestañas que no se refrescaban, filtros que desaparecían al cargar, selector que ignoraba el scroll, botón de almacén oculto, fechas del kardex que el backend rechaza, hint falso del costo, textos de error sin el mensaje del criterio.
