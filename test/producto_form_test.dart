import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/widgets/campo_formulario.dart';
import 'package:novaerpmobile/screens/inventory/forms/producto_form.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// HU57 - Alta de producto (issue #16): validacion en el cliente, cuerpo exacto
/// que se envia, errores del servidor (SKU duplicado con su campo resaltado) y
/// que el formulario no se pueda enviar dos veces.
///
/// Todo contra el backend simulado (`ayuda/api_falsa.dart`): no hay red.
void main() {
  late ApiFalsa api;

  /// Lo que devolvio `abrirAltaProducto` (null mientras el formulario sigue
  /// abierto).
  bool? resultado;

  setUp(() {
    api = ApiFalsa.instalar();
    resultado = null;
  });
  tearDown(ApiFalsa.restaurar);

  const criterio = 'No fue posible registrar el producto.';

  /// Fila que devuelve el POST real (escala sin normalizar: "9000").
  const productoCreado = {
    'id': '0bbcd715-4644-43cb-957a-59b853f874b9',
    'sku': 'LAP-001',
    'nombre': 'Laptop 15',
    'descripcion': null,
    'costo_referencia': '9000',
    'precio_venta': '13500',
    'stock_minimo': '5',
    'activo': true,
  };

  void respondeExito() =>
      api.responde('POST', ApiConstants.productos, productoCreado, estado: 201);

  void respondeError(int estado, Map<String, dynamic> cuerpo) =>
      api.responde('POST', ApiConstants.productos, cuerpo, estado: estado);

  /// Abre el formulario desde una pantalla con un boton "abrir", como lo hace
  /// InventarioScreen. [alto] grande evita desplazarse en pruebas que miran
  /// varios campos a la vez; [ancho] y [escala] (tamano de letra) sirven para
  /// probar un telefono chico con la letra agrandada.
  Future<void> abrir(
    WidgetTester tester, {
    double alto = 1600,
    double ancho = 411,
    double escala = 1.0,
  }) async {
    tester.view.physicalSize = Size(ancho, alto);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sesionConPermisos([
          Permisos.productosLeer,
          Permisos.productosCrear,
        ]),
        child: MaterialApp(
          builder: (contexto, hijo) => MediaQuery(
            data: MediaQuery.of(
              contexto,
            ).copyWith(textScaler: TextScaler.linear(escala)),
            child: hijo!,
          ),
          home: Builder(
            builder: (contexto) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    resultado = await abrirAltaProducto(contexto);
                  },
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Finder campoDe(String etiqueta) => find.byWidgetPredicate(
    (w) => w is CampoFormulario && w.etiqueta == etiqueta,
  );

  Finder entradaDe(String etiqueta) => find.descendant(
    of: campoDe(etiqueta),
    matching: find.byType(TextFormField),
  );

  String textoDe(WidgetTester tester, String etiqueta) =>
      tester.widget<TextFormField>(entradaDe(etiqueta)).controller!.text;

  bool resaltado(WidgetTester tester, String etiqueta) =>
      tester.widget<CampoFormulario>(campoDe(etiqueta)).resaltado;

  Future<void> escribir(
    WidgetTester tester,
    String etiqueta,
    String texto,
  ) async {
    await tester.ensureVisible(entradaDe(etiqueta));
    await tester.pump();
    await tester.enterText(entradaDe(etiqueta), texto);
  }

  Future<void> llenar(
    WidgetTester tester, {
    String sku = 'LAP-001',
    String nombre = 'Laptop 15',
    String? descripcion,
    String costo = '9000',
    String precio = '13500',
    String? minimo,
  }) async {
    await escribir(tester, 'SKU', sku);
    await escribir(tester, 'Nombre', nombre);
    if (descripcion != null) {
      await escribir(tester, 'Descripción (opcional)', descripcion);
    }
    await escribir(tester, 'Costo de referencia', costo);
    await escribir(tester, 'Precio de venta', precio);
    if (minimo != null) {
      await escribir(tester, 'Stock mínimo (opcional)', minimo);
    }
  }

  final botonRegistrar = find.widgetWithText(
    ElevatedButton,
    'Registrar producto',
  );

  /// Desplaza la lista hasta que [objetivo] este construido y a la vista (la
  /// lista solo construye lo que se ve, y con la letra grande el formulario es
  /// mas alto que la pantalla). El dedo baja por el margen izquierdo, donde no
  /// hay ningun campo que se quede con el gesto. [bajando] en false sube.
  Future<void> verHasta(
    WidgetTester tester,
    Finder objetivo, {
    bool bajando = true,
  }) async {
    final lista = find.byType(Scrollable).first;
    final inicio = tester.getTopLeft(lista) + const Offset(4, 300);
    for (var i = 0; i < 60 && objetivo.evaluate().isEmpty; i++) {
      await tester.dragFrom(inicio, Offset(0, bajando ? -150 : 150));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.ensureVisible(objetivo);
    // Deja asentarse el desplazamiento: el campo con el foco se vuelve a
    // mostrar solo y puede mover un poco la lista.
    await tester.pumpAndSettle();
  }

  /// Toca "Registrar producto" y espera a que termine la peticion simulada.
  Future<void> registrar(WidgetTester tester) async {
    await tester.ensureVisible(botonRegistrar);
    await tester.pump();
    await tester.tap(botonRegistrar);
    await esperarRed(tester);
  }

  Map<String, dynamic> cuerpoEnviado() => Map<String, dynamic>.from(
    api.de('POST', ApiConstants.productos).single.cuerpo as Map,
  );

  group('el formulario', () {
    testWidgets('trae los seis campos en orden, la nota y el boton', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.text('Nuevo producto'), findsOneWidget);
      expect(
        tester
            .widgetList<CampoFormulario>(find.byType(CampoFormulario))
            .map((c) => c.etiqueta)
            .toList(),
        [
          'SKU',
          'Nombre',
          'Descripción (opcional)',
          'Costo de referencia',
          'Precio de venta',
          'Stock mínimo (opcional)',
        ],
      );
      expect(
        find.text(
          'El producto nace Activo. Podrá editarlo o descontinuarlo desde su '
          'ficha.',
        ),
        findsOneWidget,
      );
      expect(botonRegistrar, findsOneWidget);
    });

    testWidgets('explica los limites de cada campo con su ayuda', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.text('Debe ser único en el catálogo.'), findsOneWidget);
      // Costo y precio: "no puede ser negativo" y el hint "0.00".
      expect(find.text('No puede ser negativo'), findsNWidgets(2));
      expect(find.text('0.00'), findsNWidgets(2));
      expect(find.text('Umbral de la alerta de stock mínimo'), findsOneWidget);
    });

    testWidgets('en un telefono se llega al boton desplazando la pantalla', (
      tester,
    ) async {
      await abrir(tester, alto: 800);

      await escribir(tester, 'SKU', 'LAP-001');
      await tester.scrollUntilVisible(
        botonRegistrar,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(botonRegistrar, findsOneWidget);
      // Area tactil comoda (>= 48 dp de alto).
      expect(tester.getSize(botonRegistrar).height, greaterThanOrEqualTo(48));
    });

    testWidgets('cada campo se anuncia con su etiqueta (lector de pantalla)', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      await abrir(tester);

      for (final etiqueta in [
        'SKU',
        'Nombre',
        'Descripción (opcional)',
        'Costo de referencia',
        'Precio de venta',
        'Stock mínimo (opcional)',
      ]) {
        expect(
          tester.getSemantics(entradaDe(etiqueta)).label,
          startsWith(etiqueta),
          reason: etiqueta,
        );
      }
      semantica.dispose();
    });

    testWidgets(
      'con la letra al doble en un telefono de 360 dp nada se desborda',
      (tester) async {
        await abrir(tester, alto: 640, ancho: 360, escala: 2.0);

        // Se recorre el formulario hasta el boton y se toca: salen los avisos.
        await verHasta(tester, botonRegistrar);
        await tester.tap(botonRegistrar);
        await esperarRed(tester);

        expect(tester.takeException(), isNull);
        expect(api.peticiones, isEmpty);
      },
    );

    testWidgets(
      'con la letra al triple los campos fuera de pantalla tambien se validan',
      (tester) async {
        await abrir(tester, alto: 640, ancho: 360, escala: 3.0);

        await verHasta(tester, botonRegistrar);
        // Con la letra asi de grande la lista (que solo construye lo que se ve)
        // deja todos los campos sin montar y `Form.validate` no tendria nada
        // que revisar: antes de revisarlos aparte se mandaba el alta vacia.
        final sinCamposMontados = find
            .byType(CampoFormulario)
            .evaluate()
            .isEmpty;

        await tester.tap(botonRegistrar);
        await esperarRed(tester);

        // El SKU vacio se detecta aunque su campo no este en pantalla: en el
        // propio campo (si la lista lo tuviera montado) o en el aviso.
        expect(find.textContaining('El SKU es obligatorio'), findsOneWidget);
        expect(api.peticiones, isEmpty);
        if (!sinCamposMontados) return;

        // El aviso nombra el campo; el boton sigue disponible.
        expect(find.text('SKU: El SKU es obligatorio'), findsOneWidget);
        await verHasta(tester, botonRegistrar);
        expect(
          tester.widget<ElevatedButton>(botonRegistrar).onPressed,
          isNotNull,
        );

        // Al volver arriba el campo senalado se ve resaltado; corregirlo
        // quita el resaltado y el aviso.
        await verHasta(tester, entradaDe('SKU'), bajando: false);
        expect(resaltado(tester, 'SKU'), isTrue);
        await tester.enterText(entradaDe('SKU'), 'LAP-001');
        await tester.pump();
        expect(resaltado(tester, 'SKU'), isFalse);
        expect(find.text('SKU: El SKU es obligatorio'), findsNothing);
      },
    );
  });

  group('un campo vacio fuera de la vista', () {
    testWidgets('al tocar registrar el formulario lleva a la vista el campo '
        'con error (el boton no parece muerto)', (tester) async {
      await abrir(tester, alto: 640, ancho: 360);
      // Todo lleno menos el SKU, que es el primer campo y queda arriba.
      await escribir(tester, 'Nombre', 'Laptop 15');
      await escribir(tester, 'Costo de referencia', '9000');
      await escribir(tester, 'Precio de venta', '13500');
      await verHasta(tester, botonRegistrar);
      // La barra mide 56: por encima de eso el SKU esta fuera de la vista.
      expect(tester.getTopLeft(entradaDe('SKU')).dy, lessThan(56));

      await tester.tap(botonRegistrar);
      await tester.pumpAndSettle();

      expect(find.text('El SKU es obligatorio'), findsOneWidget);
      final y = tester.getTopLeft(find.text('El SKU es obligatorio')).dy;
      expect(y, greaterThanOrEqualTo(56));
      expect(y, lessThan(640));
      expect(api.peticiones, isEmpty);
    });
  });

  group('validacion en el cliente (no sale ninguna peticion)', () {
    testWidgets('con todo vacio pide SKU, nombre, costo y precio', (
      tester,
    ) async {
      await abrir(tester);

      await registrar(tester);

      expect(find.text('El SKU es obligatorio'), findsOneWidget);
      expect(find.text('El nombre es obligatorio'), findsOneWidget);
      expect(find.text('Ingrese el costo de referencia'), findsOneWidget);
      expect(find.text('Ingrese el precio de venta'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('un SKU o nombre solo con espacios cuenta como vacio', (
      tester,
    ) async {
      await abrir(tester);
      await llenar(tester, sku: '   ', nombre: '  ');

      await registrar(tester);

      expect(find.text('El SKU es obligatorio'), findsOneWidget);
      expect(find.text('El nombre es obligatorio'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('respeta los largos maximos: SKU 64, nombre 200, texto 2000', (
      tester,
    ) async {
      await abrir(tester);
      await llenar(
        tester,
        sku: 'S' * 65,
        nombre: 'N' * 201,
        descripcion: 'D' * 2001,
      );

      await registrar(tester);

      expect(find.text('Máximo 64 caracteres'), findsOneWidget);
      expect(find.text('Máximo 200 caracteres'), findsOneWidget);
      expect(find.text('Máximo 2000 caracteres'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('en el limite exacto (64, 200 y 2000) si deja guardar', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(
        tester,
        sku: 'S' * 64,
        nombre: 'N' * 200,
        descripcion: 'D' * 2000,
      );

      await registrar(tester);

      expect(api.de('POST', ApiConstants.productos), hasLength(1));
    });

    testWidgets('costo y precio: maximo 10 enteros y 4 decimales', (
      tester,
    ) async {
      await abrir(tester);
      await llenar(tester, costo: '1.23456', precio: '12345678901');

      await registrar(tester);

      expect(find.text('Máximo 4 decimales'), findsOneWidget);
      expect(find.text('Máximo 10 dígitos enteros'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('stock minimo: maximo 9 enteros y 3 decimales', (tester) async {
      await abrir(tester);
      await llenar(tester, minimo: '1.2345');
      await registrar(tester);
      expect(find.text('Máximo 3 decimales'), findsOneWidget);

      await escribir(tester, 'Stock mínimo (opcional)', '1234567890');
      await tester.pump();
      expect(find.text('Máximo 9 dígitos enteros'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('un numero mal formado no pasa', (tester) async {
      await abrir(tester);
      await llenar(tester, costo: '1.2.3', precio: '.');

      await registrar(tester);

      expect(
        find.text('Ingrese un número válido (con punto decimal)'),
        findsNWidgets(2),
      );
      expect(api.peticiones, isEmpty);
    });

    testWidgets('el signo menos no se puede teclear: nada es negativo (CA2)', (
      tester,
    ) async {
      await abrir(tester);

      await escribir(tester, 'Costo de referencia', '-5');
      await escribir(tester, 'Precio de venta', '-12.50');
      await escribir(tester, 'Stock mínimo (opcional)', '-1');

      expect(textoDe(tester, 'Costo de referencia'), '5');
      expect(textoDe(tester, 'Precio de venta'), '12.50');
      expect(textoDe(tester, 'Stock mínimo (opcional)'), '1');
    });

    testWidgets('la coma decimal del teclado en espanol pasa a punto', (
      tester,
    ) async {
      await abrir(tester);

      await escribir(tester, 'Costo de referencia', '12,5');

      expect(textoDe(tester, 'Costo de referencia'), '12.5');
    });
  });

  group('lo que se envia', () {
    testWidgets('cuerpo exacto con descripcion y los tres numeros', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(
        tester,
        descripcion: 'Equipo de prueba',
        costo: '9000',
        precio: '13500.50',
        minimo: '5',
      );

      await registrar(tester);

      expect(cuerpoEnviado(), {
        'sku': 'LAP-001',
        'nombre': 'Laptop 15',
        'descripcion': 'Equipo de prueba',
        'costo_referencia': '9000',
        'precio_venta': '13500.50',
        'stock_minimo': '5',
      });
    });

    testWidgets('sin descripcion la clave no viaja y el minimo vacio es 0', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester);

      await registrar(tester);

      final cuerpo = cuerpoEnviado();
      expect(cuerpo, {
        'sku': 'LAP-001',
        'nombre': 'Laptop 15',
        'costo_referencia': '9000',
        'precio_venta': '13500',
        'stock_minimo': '0',
      });
      expect(cuerpo.containsKey('descripcion'), isFalse);
    });

    testWidgets('una descripcion de puros espacios tampoco viaja', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester, descripcion: '   ');

      await registrar(tester);

      expect(cuerpoEnviado().containsKey('descripcion'), isFalse);
    });

    testWidgets('recorta los espacios de SKU, nombre y descripcion', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(
        tester,
        sku: '  LAP-001 ',
        nombre: ' Laptop 15  ',
        descripcion: '  con espacios  ',
      );

      await registrar(tester);

      final cuerpo = cuerpoEnviado();
      expect(cuerpo['sku'], 'LAP-001');
      expect(cuerpo['nombre'], 'Laptop 15');
      expect(cuerpo['descripcion'], 'con espacios');
    });

    testWidgets('cero es valido en costo, precio y stock minimo (>= 0)', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester, costo: '0', precio: '0.00', minimo: '0');

      await registrar(tester);

      final cuerpo = cuerpoEnviado();
      expect(cuerpo['costo_referencia'], '0');
      expect(cuerpo['precio_venta'], '0.00');
      expect(cuerpo['stock_minimo'], '0');
    });

    testWidgets('acepta "5." y ".5" y los manda como "5" y "0.5"', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester, costo: '5.', precio: '.5', minimo: '2.');

      await registrar(tester);

      final cuerpo = cuerpoEnviado();
      expect(cuerpo['costo_referencia'], '5');
      expect(cuerpo['precio_venta'], '0.5');
      expect(cuerpo['stock_minimo'], '2');
    });

    testWidgets('quita los ceros a la izquierda y respeta la escala', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester, costo: '007.50', precio: '0012', minimo: '0.250');

      await registrar(tester);

      final cuerpo = cuerpoEnviado();
      expect(cuerpo['costo_referencia'], '7.50');
      expect(cuerpo['precio_venta'], '12');
      expect(cuerpo['stock_minimo'], '0.250');
    });

    testWidgets(
      'el maximo de 4 decimales de costo y 3 de stock sale tal cual',
      (tester) async {
        respondeExito();
        await abrir(tester);
        await llenar(
          tester,
          costo: '1234567890.1234',
          precio: '0.0001',
          minimo: '123456789.123',
        );

        await registrar(tester);

        final cuerpo = cuerpoEnviado();
        expect(cuerpo['costo_referencia'], '1234567890.1234');
        expect(cuerpo['precio_venta'], '0.0001');
        expect(cuerpo['stock_minimo'], '123456789.123');
      },
    );
  });

  group('cierre del formulario', () {
    testWidgets('al guardar se cierra y devuelve true', (tester) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester);

      await registrar(tester);
      await tester.pumpAndSettle();

      expect(resultado, isTrue);
      expect(find.text('Nuevo producto'), findsNothing);
      // El aviso verde lo pone InventarioScreen: el formulario no lo repite.
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('cerrar sin guardar devuelve false y no envia nada', (
      tester,
    ) async {
      await abrir(tester);
      await llenar(tester);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(resultado, isFalse);
      expect(find.text('Nuevo producto'), findsNothing);
      expect(api.peticiones, isEmpty);
    });
  });

  group('errores del servidor', () {
    testWidgets(
      'SKU duplicado: criterio + causa, resalta el SKU y editarlo lo quita',
      (tester) async {
        respondeError(422, {
          'detail': 'SKU ya existe en este tenant.',
          'campo': 'sku',
        });
        await abrir(tester);
        await llenar(tester, descripcion: 'Equipo de prueba');

        await registrar(tester);

        expect(
          find.text('$criterio\nSKU ya existe en este tenant.'),
          findsOneWidget,
        );
        expect(resaltado(tester, 'SKU'), isTrue);
        for (final otro in [
          'Nombre',
          'Descripción (opcional)',
          'Costo de referencia',
          'Precio de venta',
          'Stock mínimo (opcional)',
        ]) {
          expect(resaltado(tester, otro), isFalse, reason: otro);
        }
        // No se pierde lo capturado y el formulario sigue abierto.
        expect(textoDe(tester, 'Nombre'), 'Laptop 15');
        expect(textoDe(tester, 'Descripción (opcional)'), 'Equipo de prueba');
        expect(resultado, isNull);

        // Editar OTRO campo no quita el resaltado del SKU.
        await escribir(tester, 'Nombre', 'Laptop 15 pulgadas');
        await tester.pump();
        expect(resaltado(tester, 'SKU'), isTrue);

        // Editar el SKU si lo quita (y el mensaje, que hablaba del valor viejo).
        await escribir(tester, 'SKU', 'LAP-002');
        await tester.pump();
        expect(resaltado(tester, 'SKU'), isFalse);
        expect(
          find.text('$criterio\nSKU ya existe en este tenant.'),
          findsNothing,
        );
      },
    );

    for (final (campo, etiqueta) in [
      ('nombre', 'Nombre'),
      ('descripcion', 'Descripción (opcional)'),
      ('costo_referencia', 'Costo de referencia'),
      ('precio_venta', 'Precio de venta'),
      ('stock_minimo', 'Stock mínimo (opcional)'),
    ]) {
      testWidgets('un 422 con campo "$campo" resalta "$etiqueta"', (
        tester,
      ) async {
        respondeError(422, {'detail': 'Dato no valido.', 'campo': campo});
        await abrir(tester);
        await llenar(tester);

        await registrar(tester);

        expect(find.text('$criterio\nDato no valido.'), findsOneWidget);
        expect(resaltado(tester, etiqueta), isTrue);
        expect(resaltado(tester, 'SKU'), isFalse);
      });
    }

    testWidgets('un 422 sin campo (carrera por el SKU) solo trae el mensaje', (
      tester,
    ) async {
      respondeError(422, {
        'detail':
            'El registro ya existe o entra en conflicto con otro; '
            'reintente.',
      });
      await abrir(tester);
      await llenar(tester);

      await registrar(tester);

      expect(
        find.text(
          '$criterio\nEl registro ya existe o entra en conflicto con otro; '
          'reintente.',
        ),
        findsOneWidget,
      );
      for (final etiqueta in [
        'SKU',
        'Nombre',
        'Costo de referencia',
        'Precio de venta',
      ]) {
        expect(resaltado(tester, etiqueta), isFalse, reason: etiqueta);
      }
    });

    testWidgets('un campo que el formulario no tiene no resalta nada', (
      tester,
    ) async {
      respondeError(422, {'detail': 'Otra cosa.', 'campo': 'producto_id'});
      await abrir(tester);
      await llenar(tester);

      await registrar(tester);

      expect(find.text('$criterio\nOtra cosa.'), findsOneWidget);
      expect(resaltado(tester, 'SKU'), isFalse);
    });

    testWidgets('sin red: criterio + causa generica, sin la URL tecnica', (
      tester,
    ) async {
      api.en(
        'POST',
        ApiConstants.productos,
        (_) => throw const SocketException('sin red'),
      );
      await abrir(tester);
      await llenar(tester);

      await registrar(tester);

      // Sin respuesta no se sabe si el producto llego a crearse: se pide
      // comprobarlo antes de repetir.
      expect(
        find.text(
          '$criterio\nNo se pudo conectar con el servidor. Revise su '
          'conexión e intente de nuevo.\nAntes de repetirlo, compruebe si el '
          'producto ya quedó registrado (por ejemplo, en el catálogo).',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Destino'), findsNothing);
      expect(resaltado(tester, 'SKU'), isFalse);
    });

    testWidgets('error 500: criterio + "intente de nuevo", sin el traceback', (
      tester,
    ) async {
      respondeError(500, {'detail': 'Traceback (most recent call last)...'});
      await abrir(tester);
      await llenar(tester);

      await registrar(tester);

      expect(
        find.text('$criterio\nIntente de nuevo en unos minutos.'),
        findsOneWidget,
      );
      expect(find.textContaining('Traceback'), findsNothing);
    });

    testWidgets('403: explica que falta el permiso', (tester) async {
      respondeError(403, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:productos:crear',
      });
      await abrir(tester);
      await llenar(tester);

      await registrar(tester);

      expect(
        find.text('$criterio\nNo cuenta con permisos para esta operación.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'tras un fallo el formulario sigue usable y se puede reenviar',
      (tester) async {
        api.en(
          'POST',
          ApiConstants.productos,
          (_) => throw const SocketException('sin red'),
        );
        await abrir(tester);
        await llenar(tester);
        await registrar(tester);

        // Ni girando ni bloqueado: boton habilitado y campos editables.
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          tester.widget<ElevatedButton>(botonRegistrar).onPressed,
          isNotNull,
        );
        expect(tester.widget<TextFormField>(entradaDe('SKU')).enabled, isTrue);

        // Vuelve la red: el segundo intento guarda.
        respondeExito();
        await registrar(tester);
        await tester.pumpAndSettle();

        expect(api.de('POST', ApiConstants.productos), hasLength(2));
        expect(resultado, isTrue);
      },
    );

    testWidgets(
      'el mensaje de un intento fallido se reemplaza en el siguiente',
      (tester) async {
        respondeError(500, {'detail': 'x'});
        await abrir(tester);
        await llenar(tester);
        await registrar(tester);
        expect(find.textContaining('Intente de nuevo'), findsOneWidget);

        respondeError(422, {
          'detail': 'SKU ya existe en este tenant.',
          'campo': 'sku',
        });
        await registrar(tester);

        expect(find.textContaining('Intente de nuevo'), findsNothing);
        expect(
          find.text('$criterio\nSKU ya existe en este tenant.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'un fallo inesperado (no de la API): solo el criterio y el formulario '
      'sigue usable',
      (tester) async {
        respondeError(401, {'detail': 'No autorizado o sesion expirada'});
        await abrir(tester);
        // Un 401 avisa al AuthProvider para cerrar la sesion; aqui ese aviso
        // truena, que es la manera de provocar un error que no es de la API.
        ApiClient.instancia.onSesionInvalida = () =>
            throw StateError('falla inesperada');
        addTearDown(() => ApiClient.instancia.onSesionInvalida = null);
        await llenar(tester);

        await registrar(tester);

        // Sin causa que explicar: el criterio tal cual, sin trazas tecnicas.
        expect(find.text(criterio), findsOneWidget);
        expect(find.textContaining('falla inesperada'), findsNothing);
        expect(resaltado(tester, 'SKU'), isFalse);
        // No se queda girando: boton disponible y campos editables.
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          tester.widget<ElevatedButton>(botonRegistrar).onPressed,
          isNotNull,
        );
        expect(tester.widget<TextFormField>(entradaDe('SKU')).enabled, isTrue);
        expect(resultado, isNull);
      },
    );
  });

  group('sin dobles envios', () {
    testWidgets('dos toques en el mismo instante mandan una sola peticion', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester);

      await tester.ensureVisible(botonRegistrar);
      await tester.pump();
      await tester.tap(botonRegistrar);
      await tester.tap(botonRegistrar);
      await esperarRed(tester);

      expect(api.de('POST', ApiConstants.productos), hasLength(1));
    });

    testWidgets('la tecla "listo" del ultimo campo envia el formulario', (
      tester,
    ) async {
      respondeExito();
      await abrir(tester);
      await llenar(tester, minimo: '5');

      // Es lo que hace el teclado: enfocar el ultimo campo y pulsar "listo".
      await tester.showKeyboard(entradaDe('Stock mínimo (opcional)'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.productos), hasLength(1));
      expect(cuerpoEnviado()['stock_minimo'], '5');
      expect(resultado, isTrue);
    });

    testWidgets('"listo" con datos invalidos valida y no manda nada', (
      tester,
    ) async {
      await abrir(tester);
      await llenar(tester, sku: '', minimo: '1');

      await tester.showKeyboard(entradaDe('Stock mínimo (opcional)'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await esperarRed(tester);

      expect(find.text('El SKU es obligatorio'), findsOneWidget);
      expect(api.peticiones, isEmpty);
      expect(resultado, isNull);
    });

    testWidgets(
      'mientras envia: boton con indicador y deshabilitado, campos bloqueados '
      'y no se puede salir',
      (tester) async {
        respondeExito();
        final pausa = _AdaptadorConPausa(api);
        ApiClient.instancia.adaptadorParaPruebas = pausa;
        await abrir(tester);
        await llenar(tester);

        await tester.ensureVisible(botonRegistrar);
        await tester.pump();
        await tester.tap(botonRegistrar);
        await tester.pump();

        // El boton cambia el texto por el indicador y deja de responder.
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('Registrar producto'), findsNothing);
        expect(
          tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
          isNull,
        );
        expect(tester.widget<TextFormField>(entradaDe('SKU')).enabled, isFalse);

        // Otro toque en el boton deshabilitado no manda nada.
        await tester.tap(find.byType(ElevatedButton), warnIfMissed: false);
        // Intentar salir (cerrar con la X) no cierra el formulario.
        await tester.tap(find.byType(CloseButton));
        await tester.pump();
        expect(find.text('Nuevo producto'), findsOneWidget);

        await esperarRed(tester);
        expect(pausa.llegadas, 1);

        // Llega la respuesta: guarda y cierra.
        pausa.liberar();
        await esperarRed(tester);
        await tester.pumpAndSettle();

        expect(resultado, isTrue);
        expect(api.de('POST', ApiConstants.productos), hasLength(1));
      },
    );
  });

  group('ReglasProducto (logica pura)', () {
    test('normalizarNumero completa o recorta el punto suelto', () {
      expect(ReglasProducto.normalizarNumero('5.'), '5');
      expect(ReglasProducto.normalizarNumero('.5'), '0.5');
      expect(ReglasProducto.normalizarNumero(' 12.5 '), '12.5');
      expect(ReglasProducto.normalizarNumero('7'), '7');
      expect(ReglasProducto.normalizarNumero(''), '');
      expect(ReglasProducto.normalizarNumero(null), '');
    });

    test('normalizarNumero no inventa numeros de lo que no lo es', () {
      expect(ReglasProducto.normalizarNumero('.'), '.');
      expect(ReglasProducto.normalizarNumero('..5'), '..5');
      expect(ReglasProducto.normalizarNumero('5..'), '5..');
      expect(ReglasProducto.normalizarNumero('abc'), 'abc');
      expect(ReglasProducto.normalizarNumero('1.2.3'), '1.2.3');
    });

    test('numeroParaEnviar quita ceros a la izquierda y respeta la escala', () {
      expect(ReglasProducto.numeroParaEnviar('007.50'), '7.50');
      expect(ReglasProducto.numeroParaEnviar('12.50'), '12.50');
      expect(ReglasProducto.numeroParaEnviar('0'), '0');
      expect(ReglasProducto.numeroParaEnviar('0.0'), '0.0');
      expect(ReglasProducto.numeroParaEnviar('.5'), '0.5');
      expect(ReglasProducto.numeroParaEnviar('5.'), '5');
      expect(ReglasProducto.numeroParaEnviar('abc'), 'abc');
    });

    test('sku y nombre: obligatorios y con tope', () {
      expect(ReglasProducto.sku(null), 'El SKU es obligatorio');
      expect(ReglasProducto.sku('  '), 'El SKU es obligatorio');
      expect(ReglasProducto.sku('A' * 64), isNull);
      expect(ReglasProducto.sku('A' * 65), 'Máximo 64 caracteres');
      expect(ReglasProducto.nombre(''), 'El nombre es obligatorio');
      expect(ReglasProducto.nombre('N' * 200), isNull);
      expect(ReglasProducto.nombre('N' * 201), 'Máximo 200 caracteres');
    });

    test('la descripcion es opcional y tiene tope', () {
      expect(ReglasProducto.descripcion(''), isNull);
      expect(ReglasProducto.descripcion(null), isNull);
      expect(ReglasProducto.descripcion('D' * 2000), isNull);
      expect(ReglasProducto.descripcion('D' * 2001), 'Máximo 2000 caracteres');
    });

    test('costo y precio: obligatorios, >= 0, 10 enteros y 4 decimales', () {
      expect(
        ReglasProducto.costoReferencia(''),
        'Ingrese el costo de referencia',
      );
      expect(ReglasProducto.precioVenta(null), 'Ingrese el precio de venta');
      expect(ReglasProducto.costoReferencia('0'), isNull);
      expect(ReglasProducto.costoReferencia('0.0000'), isNull);
      expect(ReglasProducto.precioVenta('9999999999.9999'), isNull);
      expect(
        ReglasProducto.precioVenta('10000000000'),
        'Máximo 10 dígitos enteros',
      );
      expect(ReglasProducto.costoReferencia('1.00001'), 'Máximo 4 decimales');
      expect(ReglasProducto.costoReferencia('-1'), 'No puede ser negativo');
      expect(ReglasProducto.precioVenta('5.'), isNull);
      expect(ReglasProducto.precioVenta('.5'), isNull);
    });

    test('primerError devuelve el primer campo con error y su etiqueta', () {
      expect(
        ReglasProducto.primerError([
          ('sku', 'SKU', null),
          ('nombre', 'Nombre', 'El nombre es obligatorio'),
          ('costo_referencia', 'Costo de referencia', 'Máximo 4 decimales'),
        ]),
        (clave: 'nombre', texto: 'Nombre: El nombre es obligatorio'),
      );
    });

    test('primerError no inventa nada si todo esta bien', () {
      expect(
        ReglasProducto.primerError([
          ('sku', 'SKU', null),
          ('nombre', 'Nombre', null),
        ]),
        isNull,
      );
      expect(ReglasProducto.primerError(const []), isNull);
    });

    test('stock minimo: opcional, >= 0, 9 enteros y 3 decimales', () {
      expect(ReglasProducto.stockMinimo(''), isNull);
      expect(ReglasProducto.stockMinimo(null), isNull);
      expect(ReglasProducto.stockMinimo('0'), isNull);
      expect(ReglasProducto.stockMinimo('999999999.999'), isNull);
      expect(
        ReglasProducto.stockMinimo('1000000000'),
        'Máximo 9 dígitos enteros',
      );
      expect(ReglasProducto.stockMinimo('0.0001'), 'Máximo 3 decimales');
      expect(ReglasProducto.stockMinimo('-1'), 'No puede ser negativo');
    });
  });
}

/// Retiene la respuesta del backend simulado hasta que la prueba la libera:
/// asi se puede mirar el formulario "enviando". Cuenta cuantas peticiones
/// llegaron.
class _AdaptadorConPausa implements HttpClientAdapter {
  _AdaptadorConPausa(this._interno);

  final ApiFalsa _interno;
  final _liberada = Completer<void>();

  /// Peticiones que llegaron al adaptador (aunque aun no respondan).
  int llegadas = 0;

  void liberar() {
    if (!_liberada.isCompleted) _liberada.complete();
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    llegadas++;
    await _liberada.future;
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}
