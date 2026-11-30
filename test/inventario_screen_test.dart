import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/screens/inventory/inventario_screen.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// Pantalla BASE de inventario: que pestanas y que acciones aparecen segun los
/// permisos efectivos (nunca segun el nombre del rol). Las pestanas se cargan
/// contra un backend simulado que responde listas vacias.
void main() {
  setUp(() => ApiFalsa.instalar().respondeTodoVacio());
  tearDown(ApiFalsa.restaurar);

  Future<void> abrir(
    WidgetTester tester,
    Iterable<String> permisos, {
    Size tamano = const Size(411, 800),
    double escala = 1.0,
  }) async {
    // Pantalla de telefono: el boton flotante y la barra de pestanas deben
    // caber igual que en la app.
    tester.view.physicalSize = tamano;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos(permisos),
        child: MaterialApp(
          builder: (contexto, hijo) => MediaQuery(
            data: MediaQuery.of(
              contexto,
            ).copyWith(textScaler: TextScaler.linear(escala)),
            child: hijo!,
          ),
          home: const InventarioScreen(),
        ),
      ),
    );
    await esperarRed(tester);
  }

  const todos = [
    Permisos.stockLeer,
    Permisos.productosLeer,
    Permisos.productosCrear,
    Permisos.almacenesLeer,
    Permisos.almacenesCrear,
    Permisos.kardexLeer,
    Permisos.alertasLeer,
    Permisos.movimientosCrear,
    Permisos.ajustesCrear,
    Permisos.transferenciasCrear,
  ];

  testWidgets('con todos los permisos hay cinco pestanas y cinco acciones', (
    tester,
  ) async {
    await abrir(tester, todos);

    for (final etiqueta in [
      'Stock',
      'Productos',
      'Almacenes',
      'Kardex',
      'Alertas',
    ]) {
      expect(
        find.widgetWithText(Tab, etiqueta),
        findsOneWidget,
        reason: etiqueta,
      );
    }

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    for (final accion in [
      'Entrada o salida',
      'Ajuste',
      'Transferencia',
      'Nuevo producto',
      'Nuevo almacén',
    ]) {
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(accion),
        ),
        findsOneWidget,
        reason: accion,
      );
    }
  });

  const cincoAcciones = [
    'Entrada o salida',
    'Ajuste',
    'Transferencia',
    'Nuevo producto',
    'Nuevo almacén',
  ];

  testWidgets('en un telefono de 640 dp de alto las cinco acciones caben '
      'enteras', (tester) async {
    await abrir(tester, todos, tamano: const Size(320, 640));

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // Sin la hoja desplazable y de alto libre, la ultima accion se cortaba
    // ("BOTTOM OVERFLOWED BY 40 PIXELS") y la prueba fallaba por la excepcion.
    expect(tester.takeException(), isNull);
    for (final accion in cincoAcciones) {
      final texto = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(accion),
      );
      expect(texto, findsOneWidget, reason: accion);
      expect(tester.getRect(texto).bottom, lessThanOrEqualTo(640));
    }
  });

  testWidgets('con la letra al doble la hoja se desplaza y llega a la ultima '
      'accion', (tester) async {
    await abrir(tester, todos, tamano: const Size(360, 640), escala: 2.0);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final hoja = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(Scrollable),
    );
    final ultima = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('Nuevo almacén'),
    );
    await tester.scrollUntilVisible(ultima, 80, scrollable: hoja);
    expect(ultima, findsOneWidget);
    expect(tester.getRect(ultima).bottom, lessThanOrEqualTo(640));
  });

  testWidgets('solo lectura de productos: una vista, sin barra ni boton', (
    tester,
  ) async {
    await abrir(tester, [Permisos.productosLeer]);

    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(Tab), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('el kardex se ve solo con kardex:leer (no depende de Reportes)', (
    tester,
  ) async {
    await abrir(tester, [Permisos.kardexLeer, Permisos.stockLeer]);

    expect(find.widgetWithText(Tab, 'Kardex'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Stock'), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Productos'), findsNothing);
    expect(find.widgetWithText(Tab, 'Alertas'), findsNothing);
  });

  testWidgets('quien solo puede dar de alta almacenes SI ve el boton', (
    tester,
  ) async {
    // Defecto de la app terminada: con almacenes:crear como unico permiso de
    // alta el boton no aparecia y HU61 era inalcanzable.
    await abrir(tester, [Permisos.almacenesLeer, Permisos.almacenesCrear]);

    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testWidgets('registrar un movimiento exige poder elegir producto y almacen', (
    tester,
  ) async {
    // Sin productos:leer ni almacenes:leer los selectores responderian 403:
    // mejor no ofrecer la accion.
    await abrir(tester, [Permisos.stockLeer, Permisos.movimientosCrear]);

    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('alta de producto sin poder leer el catalogo no se ofrece', (
    tester,
  ) async {
    await abrir(tester, [Permisos.stockLeer, Permisos.productosCrear]);

    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('si la puerta se abrio por un permiso sin pestana lo explica', (
    tester,
  ) async {
    await abrir(tester, [Permisos.movimientosLeer]);

    expect(
      find.text('Su rol no tiene permisos de consulta de inventario.'),
      findsOneWidget,
    );
    expect(find.byType(FloatingActionButton), findsNothing);
  });
}
