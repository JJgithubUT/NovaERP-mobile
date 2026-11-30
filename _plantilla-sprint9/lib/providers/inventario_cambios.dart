import 'package:flutter/foundation.dart';

/// BASE de inventario: aviso de "los datos de inventario cambiaron".
///
/// Varias pantallas muestran lo mismo desde distintos sitios (el stock en
/// Inventario y la valuacion en Reportes, por ejemplo) y viven a la vez dentro
/// del `IndexedStack` de Home. Cuando algo cambia (un movimiento, un ajuste,
/// una transferencia, la edicion o la baja de un producto) quien lo provoco
/// llama a [notificar]; las pantallas abiertas se recargan solas con [version].
///
/// Quien escucha lo hace en `initState` y deja de hacerlo en `dispose`:
///
/// ```dart
/// InventarioCambios.version.addListener(_alCambiarInventario);
/// ```
class InventarioCambios {
  InventarioCambios._();

  /// Sube en uno con cada [notificar]. El valor no importa: solo el cambio.
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  /// Avisa que el stock, el catalogo o los costos ya no son los que se vieron.
  static void notificar() => version.value++;
}
