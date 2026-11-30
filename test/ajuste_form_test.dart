import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/auth/permisos.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/utils/decimal.dart';
import 'package:novaerpmobile/core/utils/formato.dart';
import 'package:novaerpmobile/core/widgets/campo_formulario.dart';
import 'package:novaerpmobile/screens/inventory/forms/ajuste_form.dart';
import 'package:novaerpmobile/screens/inventory/widgets/selectores.dart';
import 'package:provider/provider.dart';

import 'ayuda/api_falsa.dart';

/// Adaptador que retiene la peticion hasta que la prueba la libera: permite ver
/// el formulario "a mitad de envio" sin depender de los tiempos de la red.
class _AdaptadorPausado implements HttpClientAdapter {
  _AdaptadorPausado(this._interno);

  final ApiFalsa _interno;
  final liberar = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await liberar.future;
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

/// Deja pasar todo salvo las lecturas (GET), que retiene hasta que la prueba las
/// libera: permite ver el formulario mientras una consulta sigue en vuelo.
class _AdaptadorQueRetieneLecturas implements HttpClientAdapter {
  _AdaptadorQueRetieneLecturas(this._interno, {this.dejarPasar = 0});

  final ApiFalsa _interno;
  final liberar = Completer<void>();

  /// Cuantas lecturas pasan sin esperar antes de empezar a retener (por
  /// ejemplo, la comprobacion de la existencia que se hace justo antes de
  /// enviar un conteo fisico).
  int dejarPasar;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method.toUpperCase() == 'GET') {
      if (dejarPasar > 0) {
        dejarPasar--;
      } else {
        await liberar.future;
      }
    }
    return _interno.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

/// Deja correr la red simulada hasta que [listo] se cumpla (como mucho unos
/// segundos). Espera lo justo en vez de un tiempo fijo: las pruebas son rapidas
/// y no dependen de que la maquina vaya holgada. Termina con un cuadro con
/// tiempo para que asienten las transiciones (por ejemplo el aviso de error
/// que se desvanece al corregir el campo).
Future<void> esperarHasta(WidgetTester tester, bool Function() listo) async {
  for (var i = 0; i < 120 && !listo(); i++) {
    await esperarRed(tester, milisegundos: 25);
  }
  await tester.pump(const Duration(milliseconds: 300));
}

/// HU64: formulario de ajuste de inventario.
///
/// La logica pura (mapeo de motivos, diferencia de un conteo, saldo) se prueba
/// directo y sin Flutter. El formulario se prueba contra el backend simulado
/// (`ApiFalsa`): lo que se ve, el cuerpo EXACTO que sale hacia
/// `POST /ajustes/` y lo que pasa cuando el servidor rechaza el ajuste.
void main() {
  Decimal d(String texto) => Decimal.parse(texto);

  group('MotivoAjuste: del catalogo del issue al codigo del backend', () {
    test('son los cinco motivos del issue, en su orden y con su nombre', () {
      expect(
        [for (final m in MotivoAjuste.values) m.etiqueta],
        ['Merma', 'Conteo físico', 'Daño', 'Robo', 'Corrección de captura'],
      );
    });

    test('cada motivo se guarda con el codigo que acepta el backend', () {
      expect(
        {for (final m in MotivoAjuste.values) m.etiqueta: m.codigo},
        {
          'Merma': 'merma',
          'Conteo físico': 'conteo_fisico',
          'Daño': 'merma',
          'Robo': 'merma',
          'Corrección de captura': 'otro',
        },
      );
    });

    test('ningun codigo se sale de los tres que admite el backend', () {
      const admitidos = {'conteo_fisico', 'merma', 'otro'};
      for (final motivo in MotivoAjuste.values) {
        expect(admitidos, contains(motivo.codigo), reason: motivo.etiqueta);
      }
    });

    test('los codigos del backend tienen su nombre en Formato', () {
      // Lo que `seRegistraComo` le dice al usuario sale de `Formato`: si un
      // codigo no tuviera nombre, el aviso mostraria el codigo crudo.
      for (final motivo in MotivoAjuste.values) {
        expect(
          Formato.motivoAjuste(motivo.codigo),
          isNot(motivo.codigo),
          reason: motivo.etiqueta,
        );
      }
    });

    test('avisa con que nombre queda registrado solo cuando difiere', () {
      expect(MotivoAjuste.merma.seRegistraComo, isNull);
      expect(MotivoAjuste.conteoFisico.seRegistraComo, isNull);
      expect(MotivoAjuste.danio.seRegistraComo, 'Merma');
      expect(MotivoAjuste.robo.seRegistraComo, 'Merma');
      expect(MotivoAjuste.correccionDeCaptura.seRegistraComo, 'Otro');
    });

    test('solo el conteo fisico admite capturar la existencia contada', () {
      expect(MotivoAjuste.values.where((m) => m.esConteo), [
        MotivoAjuste.conteoFisico,
      ]);
    });
  });

  group('cambioDeAjuste: la cantidad con el signo de la direccion', () {
    test('sumar deja la cantidad como se escribio', () {
      expect(cambioDeAjuste('5', suma: true), d('5'));
      expect(cambioDeAjuste(' 2.5 ', suma: true), d('2.5'));
    });

    test('restar la vuelve negativa', () {
      expect(cambioDeAjuste('5', suma: false), d('-5'));
      expect(cambioDeAjuste('0.125', suma: false), d('-0.125'));
    });

    test('lo que no es una cantidad valida no da ningun cambio', () {
      for (final texto in [
        null,
        '',
        '   ',
        'abc',
        '0',
        '0.000',
        '-3',
        '1.2345',
        '1234567890',
        '1.2.3',
        '1,5',
      ]) {
        expect(
          cambioDeAjuste(texto, suma: true),
          isNull,
          reason: 'texto: "$texto"',
        );
      }
    });
  });

  group('diferenciaDeConteo: lo contado menos la existencia fisica', () {
    test('contar de mas da una diferencia positiva', () {
      expect(diferenciaDeConteo('40', d('35.000')), d('5'));
    });

    test('contar de menos da una diferencia negativa', () {
      expect(diferenciaDeConteo('30', d('35.000')), d('-5'));
    });

    test('contar lo mismo que hay da cero', () {
      expect(diferenciaDeConteo('35', d('35.000'))!.esCero, isTrue);
      expect(diferenciaDeConteo('35.0', d('35'))!.esCero, isTrue);
    });

    test('contar cero es valido: faltan todas las unidades', () {
      expect(diferenciaDeConteo('0', d('35.000')), d('-35'));
    });

    test('la resta es exacta con decimales (no hay error de redondeo)', () {
      expect(diferenciaDeConteo('12.5', d('10.000')), d('2.5'));
      // Con double, 0.3 - 0.1 da 0.19999999999999998.
      expect(diferenciaDeConteo('0.3', d('0.1')), d('0.2'));
    });

    test('lo que no es un numero valido no da diferencia', () {
      for (final texto in [null, '', 'abc', '-1', '1,5', '1.2345', '9' * 10]) {
        expect(
          diferenciaDeConteo(texto, d('35.000')),
          isNull,
          reason: 'texto: "$texto"',
        );
      }
    });
  });

  group('cantidadAjusteParaEnviar: con su signo y sin ceros de relleno', () {
    test('quita los ceros de relleno de los decimales', () {
      expect(cantidadAjusteParaEnviar(d('-35.000')), '-35');
      expect(cantidadAjusteParaEnviar(d('2.500')), '2.5');
      expect(cantidadAjusteParaEnviar(d('0.050')), '0.05');
      expect(cantidadAjusteParaEnviar(d('-0.5')), '-0.5');
    });

    test('no toca los ceros de un entero', () {
      expect(cantidadAjusteParaEnviar(d('100')), '100');
      expect(cantidadAjusteParaEnviar(d('1000.000')), '1000');
      expect(cantidadAjusteParaEnviar(d('-10')), '-10');
    });
  });

  group('mensajeSaldoNegativo: restar mas de lo que hay', () {
    test('avisa con la existencia actual cuando el saldo seria negativo', () {
      expect(
        mensajeSaldoNegativo(cambio: d('-8'), fisico: d('5.000')),
        'El ajuste deja el saldo en negativo (existencia actual: 5).',
      );
      expect(
        mensajeSaldoNegativo(cambio: d('-2000'), fisico: d('1500.500')),
        'El ajuste deja el saldo en negativo (existencia actual: 1,500.5).',
      );
    });

    test('dejar el saldo en cero esta permitido', () {
      expect(mensajeSaldoNegativo(cambio: d('-5'), fisico: d('5.000')), isNull);
    });

    test('sumar nunca deja el saldo en negativo', () {
      expect(mensajeSaldoNegativo(cambio: d('3'), fisico: d('5.000')), isNull);
      expect(mensajeSaldoNegativo(cambio: d('3'), fisico: d('0')), isNull);
    });

    test('con decimales la comparacion es exacta', () {
      // 0.1 + 0.2 no es 0.3 con double; con Decimal si.
      expect(
        mensajeSaldoNegativo(cambio: d('-0.3'), fisico: d('0.1') + d('0.2')),
        isNull,
      );
      expect(
        mensajeSaldoNegativo(cambio: d('-0.301'), fisico: d('0.300')),
        'El ajuste deja el saldo en negativo (existencia actual: 0.3).',
      );
    });
  });

  group('formulario', () {
    late ApiFalsa api;
    bool? resultado;

    setUp(() {
      api = ApiFalsa.instalar();
      resultado = null;
    });
    tearDown(ApiFalsa.restaurar);

    const criterio = 'No fue posible registrar el ajuste de inventario.';
    const nombreProducto = 'Tornillo hexagonal';
    const nombreAlmacen = 'Almacén Oaxaca';
    const stockInsuficiente =
        'Stock insuficiente: la operacion dejaria el stock por debajo de cero.';

    Map<String, dynamic> producto({
      String id = 'p1',
      String sku = 'PRD-0030',
      String nombre = nombreProducto,
    }) => {
      'id': id,
      'sku': sku,
      'nombre': nombre,
      'descripcion': null,
      'costo_referencia': '12.5000',
      'precio_venta': '20.0000',
      'stock_minimo': '5.000',
      'activo': true,
    };

    Map<String, dynamic> existencia(
      String fisico, {
      String reservado = '0.000',
    }) => {
      'sku': 'PRD-0030',
      'producto': nombreProducto,
      'almacen': nombreAlmacen,
      'cantidad': fisico,
      'reservado': reservado,
      'disponible': (d(fisico) - d(reservado)).toString(),
    };

    /// El backend simulado: dos productos, un almacen y, si [fisico] no es
    /// null, la existencia de ese par (null = nunca tuvo movimientos). El POST
    /// responde 201 como el servidor real.
    void prepararApi({String? fisico = '35.000', String reservado = '0.000'}) {
      api.responde(
        'GET',
        ApiConstants.productos,
        ApiFalsa.pagina([
          producto(),
          producto(id: 'p2', sku: 'PRD-0031', nombre: 'Tuerca hexagonal'),
        ]),
      );
      api.responde(
        'GET',
        ApiConstants.almacenes,
        ApiFalsa.pagina([
          {
            'id': 'a1',
            'nombre': nombreAlmacen,
            'ubicacion': 'Oaxaca, Oax.',
            'activo': true,
          },
        ]),
      );
      api.responde(
        'GET',
        ApiConstants.stockDisponible,
        ApiFalsa.pagina([
          if (fisico != null) existencia(fisico, reservado: reservado),
        ]),
      );
      api.responde('POST', ApiConstants.ajustes, {
        'id': 'ef496278-a3bc-4b48-a335-fd983aeff434',
        'producto_id': 'p1',
        'almacen_id': 'a1',
        'motivo': 'merma',
        'cantidad': '-3',
        'aprobado_por': 'u1',
        'created_at': '2026-11-23T06:16:49.614664+00:00',
      }, estado: 201);
    }

    /// Abre el formulario como lo hace InventarioScreen (con la sesion de quien
    /// puede ajustar y consultar existencias, salvo que se diga otra cosa) y
    /// guarda lo que devuelve.
    Future<void> abrir(
      WidgetTester tester, {
      double alto = 1400,
      Iterable<String> permisos = const [
        Permisos.ajustesCrear,
        Permisos.productosLeer,
        Permisos.almacenesLeer,
        Permisos.stockLeer,
      ],
      bool conSesion = true,
    }) async {
      // Ancho de telefono: lo que no cabe a lo ancho se vuelve un error de
      // desbordamiento y la prueba falla. El alto deja que la lista construya
      // el formulario completo (una lista no construye lo que queda lejos de la
      // pantalla y los textos de arriba no se podrian comprobar).
      tester.view.physicalSize = Size(411, alto);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final app = MaterialApp(
        home: Builder(
          builder: (contexto) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => resultado = await abrirAjuste(contexto),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        conSesion
            ? ChangeNotifierProvider.value(
                value: sesionConPermisos(permisos),
                child: app,
              )
            : app,
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    Future<void> elegirMotivo(WidgetTester tester, String etiqueta) async {
      await tester.tap(find.byType(DropdownButtonFormField<MotivoAjuste>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(etiqueta).last);
      await tester.pumpAndSettle();
    }

    /// Elige en la hoja de seleccion (la base la prueba por su lado). Con el
    /// campo ya elegido se vuelve a tocar su texto actual.
    Future<void> elegirEnLaHoja(
      WidgetTester tester, {
      required String campoActual,
      required String elegir,
    }) async {
      await tester.tap(find.text(campoActual));
      await tester.pump(const Duration(milliseconds: 400));
      await esperarHasta(tester, () => find.text(elegir).evaluate().isNotEmpty);
      await tester.tap(find.text(elegir));
      await tester.pump(const Duration(milliseconds: 400));
    }

    /// La tarjeta de existencia ya termino de consultar (con fila, sin fila o
    /// con error).
    bool tarjetaConsultada() =>
        find.textContaining('Consultando existencia').evaluate().isEmpty &&
        (find.textContaining('Físico ').evaluate().isNotEmpty ||
            find.textContaining('Sin existencias').evaluate().isNotEmpty ||
            find.textContaining('No se pudo consultar').evaluate().isNotEmpty);

    Future<void> elegirElProducto(WidgetTester tester) => elegirEnLaHoja(
      tester,
      campoActual: 'Elegir producto',
      elegir: nombreProducto,
    );

    /// Con el producto ya elegido, la tarjeta consulta la existencia al elegir
    /// el almacen: se espera a que termine.
    Future<void> elegirElAlmacen(WidgetTester tester) async {
      await elegirEnLaHoja(
        tester,
        campoActual: 'Elegir almacén',
        elegir: nombreAlmacen,
      );
      await esperarHasta(tester, tarjetaConsultada);
    }

    /// Producto y almacen elegidos y la existencia ya consultada.
    Future<void> elegirElPar(WidgetTester tester) async {
      await elegirElProducto(tester);
      await elegirElAlmacen(tester);
    }

    Finder campo(String etiqueta) => find.descendant(
      of: find.widgetWithText(CampoFormulario, etiqueta),
      matching: find.byType(TextFormField),
    );

    /// Lleva a la pantalla lo que la lista aun no construyo o dejo fuera.
    Future<void> verEnPantalla(WidgetTester tester, Finder finder) async {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
    }

    /// Escribe y deja pasar el tiempo de las transiciones: el aviso de error de
    /// un campo aparece y se desvanece con una animacion corta, y hasta que
    /// termina el texto viejo sigue en el arbol.
    Future<void> escribir(
      WidgetTester tester,
      String etiqueta,
      String texto,
    ) async {
      await verEnPantalla(tester, campo(etiqueta));
      await tester.enterText(campo(etiqueta), texto);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> tocar(WidgetTester tester, String texto) async {
      await verEnPantalla(tester, find.text(texto));
      await tester.tap(find.text(texto));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Finder botonRegistrar() =>
        find.widgetWithText(ElevatedButton, 'Registrar ajuste');

    /// El boton esta girando: hay un envio en curso.
    bool enviando() => find
        .descendant(
          of: find.byType(ElevatedButton),
          matching: find.byType(CircularProgressIndicator),
        )
        .evaluate()
        .isNotEmpty;

    /// Toca "Registrar ajuste" y espera a que termine el envio (si lo hubo).
    Future<void> registrar(WidgetTester tester) async {
      await verEnPantalla(tester, botonRegistrar());
      await tester.tap(botonRegistrar());
      await tester.pump();
      await esperarHasta(tester, () => !enviando());
    }

    /// Cuerpo del unico POST que salio.
    dynamic cuerpoEnviado() =>
        api.de('POST', ApiConstants.ajustes).single.cuerpo;

    bool resaltadoCampo(WidgetTester tester, String etiqueta) => tester
        .widget<CampoFormulario>(find.widgetWithText(CampoFormulario, etiqueta))
        .resaltado;

    bool resaltadoSeleccion(WidgetTester tester, String etiqueta) => tester
        .widget<CampoSeleccion>(find.widgetWithText(CampoSeleccion, etiqueta))
        .resaltado;

    /// El desplegable del motivo tiene el borde grueso de "este campo".
    bool resaltadoMotivo(WidgetTester tester) {
      final decoracion = tester
          .widget<DropdownButtonFormField<MotivoAjuste>>(
            find.byType(DropdownButtonFormField<MotivoAjuste>),
          )
          .decoration;
      final borde = decoracion.enabledBorder! as OutlineInputBorder;
      return borde.borderSide.width > 1;
    }

    Future<void> cerrarElFormulario(WidgetTester tester) async {
      await tester.pumpAndSettle();
      expect(resultado, isTrue);
    }

    group('lo que se ve', () {
      testWidgets(
        'muestra los campos y el aviso de que se aplica de inmediato',
        (tester) async {
          prepararApi();
          await abrir(tester);

          expect(find.text('Ajuste de inventario'), findsOneWidget);
          for (final etiqueta in [
            'Motivo',
            'Producto',
            'Almacén',
            'Dirección del ajuste',
            'Cantidad',
          ]) {
            expect(find.text(etiqueta), findsOneWidget, reason: etiqueta);
          }
          expect(find.text('Elegir motivo'), findsOneWidget);
          expect(find.text('Sumar'), findsOneWidget);
          expect(find.text('Restar'), findsOneWidget);
          await verEnPantalla(tester, botonRegistrar());
          expect(
            find.text(
              'El ajuste se aplica de inmediato y queda registrado con su '
              'nombre.',
            ),
            findsOneWidget,
          );
          // El backend no tiene flujo de aprobacion: no se promete ninguno.
          expect(find.textContaining('Pendiente'), findsNothing);
          expect(find.textContaining('aprobación'), findsNothing);
        },
      );

      testWidgets('el desplegable ofrece exactamente los cinco motivos del '
          'catalogo', (tester) async {
        prepararApi();
        await abrir(tester);

        await tester.tap(find.byType(DropdownButtonFormField<MotivoAjuste>));
        await tester.pumpAndSettle();

        final etiquetas = [for (final m in MotivoAjuste.values) m.etiqueta];
        for (final etiqueta in etiquetas) {
          expect(find.text(etiqueta), findsOneWidget, reason: etiqueta);
        }
        // En el orden del issue, de arriba hacia abajo.
        final alturas = [
          for (final e in etiquetas) tester.getTopLeft(find.text(e)).dy,
        ];
        expect([...alturas]..sort(), alturas);
      });

      testWidgets('un campo sin tocar no se marca como error: elegir el '
          'motivo no pide la cantidad', (tester) async {
        prepararApi();
        await abrir(tester);

        await elegirMotivo(tester, 'Merma');

        expect(find.text('Ingrese la cantidad'), findsNothing);
        expect(find.text('Elija un motivo.'), findsNothing);
      });

      testWidgets('las areas tactiles miden al menos 40 dp', (tester) async {
        prepararApi();
        await abrir(tester);

        expect(
          tester
              .getSize(find.byType(DropdownButtonFormField<MotivoAjuste>))
              .height,
          greaterThanOrEqualTo(48),
        );
        expect(
          tester.getSize(find.byType(SegmentedButton<bool>)).height,
          greaterThanOrEqualTo(40),
        );
        await verEnPantalla(tester, botonRegistrar());
        expect(
          tester.getSize(find.byType(ElevatedButton)).height,
          greaterThanOrEqualTo(48),
        );
      });

      testWidgets('el lector de pantalla oye la etiqueta de cada control', (
        tester,
      ) async {
        prepararApi();
        final semantica = tester.ensureSemantics();
        await abrir(tester);

        String etiquetaDe(Finder finder) =>
            tester.getSemantics(finder).getSemanticsData().label;

        expect(
          etiquetaDe(find.byType(DropdownButtonFormField<MotivoAjuste>)),
          allOf(contains('Motivo'), contains('Elegir motivo')),
        );
        expect(
          etiquetaDe(find.byType(SegmentedButton<bool>)),
          contains('Dirección del ajuste'),
        );
        expect(
          etiquetaDe(find.widgetWithText(CampoSeleccion, 'Producto')),
          contains('Producto: sin elegir'),
        );
        expect(etiquetaDe(campo('Cantidad')), contains('Cantidad'));
        semantica.dispose();
      });
    });

    group('motivo del catalogo', () {
      for (final motivo in MotivoAjuste.values) {
        testWidgets(
          'el motivo "${motivo.etiqueta}" se envia como ${motivo.codigo}',
          (tester) async {
            prepararApi();
            await abrir(tester);
            await elegirMotivo(tester, motivo.etiqueta);

            // Solo avisa "Se registra como" cuando el nombre elegido no es el
            // que queda guardado.
            final aviso = motivo.seRegistraComo;
            expect(
              aviso == null
                  ? find.textContaining('Se registra como')
                  : find.text('Se registra como: $aviso'),
              aviso == null ? findsNothing : findsOneWidget,
            );

            await elegirElPar(tester);
            await escribir(tester, 'Cantidad', '1');
            await registrar(tester);

            expect(cuerpoEnviado()['motivo'], motivo.codigo);
            await cerrarElFormulario(tester);
          },
        );
      }

      testWidgets('sin motivo no se envia nada, se pide elegirlo y se '
          'resalta', (tester) async {
        prepararApi();
        await abrir(tester);
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');
        expect(resaltadoMotivo(tester), isFalse);

        await registrar(tester);

        expect(find.text('Elija un motivo.'), findsOneWidget);
        expect(resaltadoMotivo(tester), isTrue);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);

        // Al elegirlo el aviso y el resaltado desaparecen y ya se puede
        // registrar.
        await elegirMotivo(tester, 'Merma');
        expect(find.text('Elija un motivo.'), findsNothing);
        expect(resaltadoMotivo(tester), isFalse);
        await registrar(tester);
        expect(api.de('POST', ApiConstants.ajustes), hasLength(1));
        await cerrarElFormulario(tester);
      });

      testWidgets('en una pantalla baja el aviso queda junto al boton, aunque '
          'el motivo no se vea', (tester) async {
        prepararApi();
        const alto = 560.0;
        await abrir(tester, alto: alto);
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');

        // Al llegar al boton el motivo (arriba del todo) ya salio de la
        // pantalla: el aviso tiene que verse sin desplazarse.
        await registrar(tester);

        final aviso = find.text('Elija un motivo.');
        expect(aviso, findsOneWidget);
        expect(tester.getTopLeft(aviso).dy, inInclusiveRange(0, alto));
        expect(tester.getBottomLeft(aviso).dy, lessThanOrEqualTo(alto));
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);
      });

      testWidgets('cambiar de motivo cambia lo que se envia', (tester) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Robo');
        expect(find.text('Se registra como: Merma'), findsOneWidget);

        await elegirMotivo(tester, 'Corrección de captura');
        expect(find.text('Se registra como: Merma'), findsNothing);
        expect(find.text('Se registra como: Otro'), findsOneWidget);

        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '1');
        await registrar(tester);

        expect(cuerpoEnviado()['motivo'], 'otro');
        await cerrarElFormulario(tester);
      });
    });

    group('validaciones locales', () {
      testWidgets('sin producto: lo pide, lo resalta y no envia', (
        tester,
      ) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await escribir(tester, 'Cantidad', '3');

        await registrar(tester);

        expect(find.text('Elija un producto.'), findsOneWidget);
        expect(resaltadoSeleccion(tester, 'Producto'), isTrue);
        expect(resaltadoSeleccion(tester, 'Almacén'), isFalse);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);

        // Elegido el producto, el aviso y el resaltado se van.
        await elegirElProducto(tester);
        expect(find.text('Elija un producto.'), findsNothing);
        expect(resaltadoSeleccion(tester, 'Producto'), isFalse);
      });

      testWidgets('sin almacen: lo pide, lo resalta y no envia', (
        tester,
      ) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElProducto(tester);
        await escribir(tester, 'Cantidad', '3');

        await registrar(tester);

        expect(find.text('Elija un almacén.'), findsOneWidget);
        expect(resaltadoSeleccion(tester, 'Almacén'), isTrue);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);

        await elegirElAlmacen(tester);
        expect(find.text('Elija un almacén.'), findsNothing);
        await registrar(tester);
        expect(api.de('POST', ApiConstants.ajustes), hasLength(1));
        await cerrarElFormulario(tester);
      });

      testWidgets('sin cantidad la pide, y con cero la rechaza', (
        tester,
      ) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);

        await registrar(tester);
        expect(find.text('Ingrese la cantidad'), findsOneWidget);

        await escribir(tester, 'Cantidad', '0');
        expect(find.text('Debe ser mayor que cero'), findsOneWidget);
        await registrar(tester);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);
      });

      testWidgets('rechaza mas de tres decimales y acepta la coma decimal', (
        tester,
      ) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);

        await escribir(tester, 'Cantidad', '1.2345');
        expect(find.text('Máximo 3 decimales'), findsOneWidget);

        // El teclado en espanol escribe coma: se convierte en punto.
        await escribir(tester, 'Cantidad', '1,5');
        expect(find.text('Máximo 3 decimales'), findsNothing);
        expect(
          tester.widget<TextFormField>(campo('Cantidad')).controller!.text,
          '1.5',
        );
        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '1.5');
        await cerrarElFormulario(tester);
      });

      testWidgets('rechaza mas de nueve digitos enteros y no deja teclear '
          'el signo menos', (tester) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);

        await escribir(tester, 'Cantidad', '1234567890');
        expect(find.text('Máximo 9 dígitos enteros'), findsOneWidget);
        await registrar(tester);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);

        // El sentido del ajuste se elige con Sumar / Restar, no con un signo:
        // el teclado no lo admite.
        await escribir(tester, 'Cantidad', '-3');
        expect(
          tester.widget<TextFormField>(campo('Cantidad')).controller!.text,
          '3',
        );
      });
    });

    group('cuerpo enviado', () {
      testWidgets('restar manda la cantidad negativa y cierra devolviendo '
          'true', (tester) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await tocar(tester, 'Restar');
        await escribir(tester, 'Cantidad', '3');

        await registrar(tester);

        expect(cuerpoEnviado(), {
          'motivo': 'merma',
          'producto_id': 'p1',
          'almacen_id': 'a1',
          'cantidad': '-3',
        });
        await cerrarElFormulario(tester);
        expect(find.text('Ajuste de inventario'), findsNothing);
      });

      testWidgets('sumar manda la cantidad positiva, sin ceros de relleno', (
        tester,
      ) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Conteo físico');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '12.50');

        await registrar(tester);

        expect(cuerpoEnviado(), {
          'motivo': 'conteo_fisico',
          'producto_id': 'p1',
          'almacen_id': 'a1',
          'cantidad': '12.5',
        });
        await cerrarElFormulario(tester);
      });

      testWidgets('restar con decimales manda el signo y los decimales', (
        tester,
      ) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Daño');
        await elegirElPar(tester);
        await tocar(tester, 'Restar');
        await escribir(tester, 'Cantidad', '0.125');

        await registrar(tester);

        expect(cuerpoEnviado()['cantidad'], '-0.125');
        expect(cuerpoEnviado()['motivo'], 'merma');
        await cerrarElFormulario(tester);
      });
    });

    group('existencia y saldo resultante', () {
      testWidgets('la tarjeta muestra la existencia y el saldo en vivo', (
        tester,
      ) async {
        prepararApi(fisico: '35.000', reservado: '5.000');
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);

        expect(find.text('Físico 35 · Disponible 30'), findsOneWidget);
        // Sin cantidad no hay saldo que mostrar.
        expect(find.textContaining('Saldo resultante'), findsNothing);

        await escribir(tester, 'Cantidad', '8');
        expect(find.text('Saldo resultante: 43'), findsOneWidget);

        await tocar(tester, 'Restar');
        expect(find.text('Saldo resultante: 27'), findsOneWidget);

        await escribir(tester, 'Cantidad', '');
        expect(find.textContaining('Saldo resultante'), findsNothing);
      });

      testWidgets('restar mas que la existencia fisica se rechaza antes de '
          'enviar', (tester) async {
        prepararApi(fisico: '5.000');
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await tocar(tester, 'Restar');

        await escribir(tester, 'Cantidad', '8');
        const mensaje =
            'El ajuste deja el saldo en negativo (existencia actual: 5).';
        expect(find.text(mensaje), findsOneWidget);
        await registrar(tester);
        expect(find.text(mensaje), findsOneWidget);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);

        // Restar exactamente lo que hay deja el saldo en cero: se puede.
        await escribir(tester, 'Cantidad', '5');
        expect(find.text(mensaje), findsNothing);
        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '-5');
        await cerrarElFormulario(tester);
      });

      testWidgets('cambiar a Sumar quita el aviso de saldo negativo', (
        tester,
      ) async {
        prepararApi(fisico: '5.000');
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await tocar(tester, 'Restar');
        await escribir(tester, 'Cantidad', '8');
        expect(
          find.text(
            'El ajuste deja el saldo en negativo (existencia actual: 5).',
          ),
          findsOneWidget,
        );

        // Sumar 8 a 5 si es posible: el aviso depende del sentido elegido.
        await tocar(tester, 'Sumar');
        expect(find.textContaining('saldo en negativo'), findsNothing);
        expect(find.text('Saldo resultante: 13'), findsOneWidget);
        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '8');
        await cerrarElFormulario(tester);
      });

      testWidgets('se valida contra la existencia fisica, no contra la '
          'disponible', (tester) async {
        // 30 de las 35 piezas estan reservadas: el servidor solo mira la
        // existencia fisica y el formulario tambien.
        prepararApi(fisico: '35.000', reservado: '30.000');
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await tocar(tester, 'Restar');

        await escribir(tester, 'Cantidad', '10');
        expect(find.textContaining('saldo en negativo'), findsNothing);
        await registrar(tester);

        expect(cuerpoEnviado()['cantidad'], '-10');
        await cerrarElFormulario(tester);
      });

      testWidgets('si no se conoce la existencia decide el servidor', (
        tester,
      ) async {
        // Un par que nunca tuvo movimientos no tiene fila de existencias.
        prepararApi(fisico: null);
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(422, {
            'detail': stockInsuficiente,
            'campo': 'cantidad',
            'stock_actual': '0',
          }),
        );
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await tocar(tester, 'Restar');
        await escribir(tester, 'Cantidad', '3');

        // El formulario no se adelanta: manda la peticion y explica el 422.
        await registrar(tester);

        expect(api.de('POST', ApiConstants.ajustes), hasLength(1));
        expect(
          find.text('$criterio\n$stockInsuficiente Existencia actual: 0.'),
          findsOneWidget,
        );
      });

      testWidgets('sin permiso de existencias no se consulta ni se muestra la '
          'tarjeta, y el servidor decide', (tester) async {
        // `inventario:stock:leer` no viene con `ajustes:crear`: sin el la
        // consulta responderia 403 y el aviso "no se pudo consultar" seria
        // falso (no es un fallo, es falta de permiso).
        prepararApi();
        await abrir(
          tester,
          permisos: const [
            Permisos.ajustesCrear,
            Permisos.productosLeer,
            Permisos.almacenesLeer,
          ],
        );
        await elegirMotivo(tester, 'Conteo físico');
        await elegirElProducto(tester);
        await elegirEnLaHoja(
          tester,
          campoActual: 'Elegir almacén',
          elegir: nombreAlmacen,
        );
        await esperarRed(tester);

        expect(api.de('GET', ApiConstants.stockDisponible), isEmpty);
        expect(find.text('Existencia en el almacén'), findsNothing);
        expect(find.textContaining('Consultando'), findsNothing);
        expect(find.textContaining('No se pudo consultar'), findsNothing);
        // Sin existencia con la que comparar no se ofrece contar.
        expect(find.text('Forma de captura'), findsNothing);

        // Sin existencia conocida el formulario no se adelanta al servidor.
        await tocar(tester, 'Restar');
        await escribir(tester, 'Cantidad', '400');
        expect(find.textContaining('saldo en negativo'), findsNothing);
        await registrar(tester);

        expect(cuerpoEnviado()['cantidad'], '-400');
        await cerrarElFormulario(tester);
      });

      testWidgets('sin sesion en el arbol (contexto sin AuthProvider) se '
          'consulta la existencia igual', (tester) async {
        prepararApi(fisico: '35.000');
        await abrir(tester, conSesion: false);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);

        expect(find.text('Físico 35 · Disponible 35'), findsOneWidget);
      });

      testWidgets('si la consulta de existencias falla el formulario sigue '
          'funcionando', (tester) async {
        // Con el permiso en la sesion, la consulta aun puede fallar (por
        // ejemplo si el rol cambio en el servidor): la tarjeta lo dice y el
        // servidor decide.
        prepararApi();
        api.responde('GET', ApiConstants.stockDisponible, {
          'detail': 'No cuenta con permisos para esta operacion',
          'permiso_requerido': 'inventario:stock:leer',
        }, estado: 403);
        await abrir(tester);
        await elegirMotivo(tester, 'Conteo físico');
        await elegirElPar(tester);

        expect(
          find.text('No se pudo consultar la existencia.'),
          findsOneWidget,
        );
        // Sin existencia con la que comparar no se ofrece contar.
        expect(find.text('Forma de captura'), findsNothing);

        await tocar(tester, 'Restar');
        await escribir(tester, 'Cantidad', '4');
        expect(find.textContaining('saldo en negativo'), findsNothing);
        await registrar(tester);

        expect(cuerpoEnviado()['cantidad'], '-4');
        await cerrarElFormulario(tester);
      });
    });

    group('conteo fisico: existencia contada', () {
      testWidgets('solo se ofrece con "Conteo físico" y la existencia a la '
          'vista', (tester) async {
        prepararApi();
        await abrir(tester);

        // Con otro motivo no hay forma de captura que elegir.
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        expect(find.text('Forma de captura'), findsNothing);

        await elegirMotivo(tester, 'Conteo físico');
        expect(find.text('Forma de captura'), findsOneWidget);
        expect(find.text('Sumar o restar'), findsOneWidget);
        // Por defecto se captura la diferencia, como con cualquier motivo.
        expect(find.text('Dirección del ajuste'), findsOneWidget);
        expect(
          find.widgetWithText(CampoFormulario, 'Existencia contada'),
          findsNothing,
        );
      });

      testWidgets('sin existencia con la que comparar no se ofrece', (
        tester,
      ) async {
        prepararApi(fisico: null);
        await abrir(tester);
        await elegirMotivo(tester, 'Conteo físico');
        await elegirElPar(tester);

        expect(find.text('Forma de captura'), findsNothing);
        expect(find.text('Dirección del ajuste'), findsOneWidget);
      });

      Future<void> prepararConteo(WidgetTester tester) async {
        await abrir(tester);
        await elegirMotivo(tester, 'Conteo físico');
        await elegirElPar(tester);
        await tocar(tester, 'Existencia contada');
      }

      testWidgets('contar de mas suma la diferencia', (tester) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);

        // En este modo se captura lo contado, no la direccion ni la cantidad.
        expect(
          find.widgetWithText(CampoFormulario, 'Existencia contada'),
          findsOneWidget,
        );
        expect(find.text('Dirección del ajuste'), findsNothing);
        expect(find.widgetWithText(CampoFormulario, 'Cantidad'), findsNothing);

        await escribir(tester, 'Existencia contada', '40');
        expect(find.text('Diferencia: +5'), findsOneWidget);
        expect(find.text('Saldo resultante: 40'), findsOneWidget);

        await registrar(tester);
        expect(cuerpoEnviado(), {
          'motivo': 'conteo_fisico',
          'producto_id': 'p1',
          'almacen_id': 'a1',
          'cantidad': '5',
        });
        await cerrarElFormulario(tester);
      });

      testWidgets('contar de menos resta la diferencia', (tester) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);

        await escribir(tester, 'Existencia contada', '30');
        expect(find.text('Diferencia: -5'), findsOneWidget);
        expect(find.text('Saldo resultante: 30'), findsOneWidget);

        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '-5');
        await cerrarElFormulario(tester);
      });

      testWidgets('si la existencia cambio mientras contaba no envia: avisa, '
          'actualiza la tarjeta y la diferencia', (tester) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);
        await escribir(tester, 'Existencia contada', '40');
        expect(find.text('Diferencia: +5'), findsOneWidget);

        // Mientras se contaba entraron 3 piezas: ahora hay 38 (la diferencia de
        // +5 ya no deja el saldo en lo contado).
        api.responde(
          'GET',
          ApiConstants.stockDisponible,
          ApiFalsa.pagina([existencia('38.000')]),
        );
        await registrar(tester);

        expect(api.de('POST', ApiConstants.ajustes), isEmpty);
        expect(
          find.text(
            'La existencia cambió mientras contaba: ahora es 38. Revise la '
            'diferencia y vuelva a registrar.',
          ),
          findsOneWidget,
        );
        // La tarjeta se refresca y la diferencia se recalcula con lo nuevo.
        await esperarHasta(
          tester,
          () => find.textContaining('Físico 38').evaluate().isNotEmpty,
        );
        expect(find.textContaining('Físico 38'), findsOneWidget);
        expect(find.text('Diferencia: +2'), findsOneWidget);
        expect(find.text('Saldo resultante: 40'), findsOneWidget);

        // Con la diferencia nueva a la vista, registrar si envia.
        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '2');
        await cerrarElFormulario(tester);
      });

      testWidgets('si no se puede comprobar la existencia al enviar, se envia '
          'igual (el servidor valida el saldo)', (tester) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);
        await escribir(tester, 'Existencia contada', '40');

        api.en('GET', ApiConstants.stockDisponible, (_) {
          throw StateError('sin conexion');
        });
        await registrar(tester);

        expect(cuerpoEnviado()['cantidad'], '5');
        await cerrarElFormulario(tester);
      });

      testWidgets('fuera del conteo no se vuelve a consultar la existencia al '
          'enviar', (tester) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');
        final consultas = api.de('GET', ApiConstants.stockDisponible).length;

        await registrar(tester);

        expect(api.de('GET', ApiConstants.stockDisponible).length, consultas);
        // Sin tocar la direccion el ajuste es de suma.
        expect(cuerpoEnviado()['cantidad'], '3');
        await cerrarElFormulario(tester);
      });

      testWidgets('contar cero es valido: se restan todas las unidades', (
        tester,
      ) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);

        await escribir(tester, 'Existencia contada', '0');
        expect(find.text('Diferencia: -35'), findsOneWidget);

        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '-35');
        await cerrarElFormulario(tester);
      });

      testWidgets('la diferencia es exacta con decimales', (tester) async {
        prepararApi(fisico: '10.000');
        await prepararConteo(tester);

        await escribir(tester, 'Existencia contada', '12.5');
        expect(find.text('Diferencia: +2.5'), findsOneWidget);

        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '2.5');
        await cerrarElFormulario(tester);
      });

      testWidgets('lo contado se compara con la existencia fisica, no con la '
          'disponible', (tester) async {
        // De las 35 piezas fisicas hay 5 reservadas: el servidor suma y resta
        // sobre las 35, asi que contar 40 es sumar 5 (no 10).
        prepararApi(fisico: '35.000', reservado: '5.000');
        await prepararConteo(tester);
        expect(find.text('Físico 35 · Disponible 30'), findsOneWidget);

        await escribir(tester, 'Existencia contada', '40');
        expect(find.text('Diferencia: +5'), findsOneWidget);
        expect(find.text('Saldo resultante: 40'), findsOneWidget);

        // Contar 35 (lo mismo que hay fisicamente) es no tener nada que ajustar,
        // aunque la disponible sea 30.
        await escribir(tester, 'Existencia contada', '35');
        expect(
          find.text(
            'La existencia contada coincide con la actual: no hay nada que '
            'ajustar.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Diferencia:'), findsNothing);

        await escribir(tester, 'Existencia contada', '40');
        await registrar(tester);
        expect(cuerpoEnviado()['cantidad'], '5');
        await cerrarElFormulario(tester);
      });

      testWidgets('contar lo mismo que hay: no hay nada que ajustar', (
        tester,
      ) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);

        await escribir(tester, 'Existencia contada', '35');
        const mensaje =
            'La existencia contada coincide con la actual: no hay nada que '
            'ajustar.';
        expect(find.text(mensaje), findsOneWidget);
        expect(find.textContaining('Diferencia:'), findsNothing);

        await registrar(tester);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);
      });

      testWidgets('sin escribir lo contado pide la existencia contada', (
        tester,
      ) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);

        await registrar(tester);

        expect(find.text('Ingrese la existencia contada'), findsOneWidget);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);
      });

      testWidgets('con otro producto lo contado ya no vale y se vuelve a '
          'elegir la forma de captura', (tester) async {
        prepararApi(fisico: '35.000');
        // La existencia depende del producto que se consulte.
        api.en('GET', ApiConstants.stockDisponible, (p) {
          final fisico = p.query['producto_id'] == 'p2' ? '10.000' : '35.000';
          return Respuesta(200, ApiFalsa.pagina([existencia(fisico)]));
        });
        await prepararConteo(tester);
        await escribir(tester, 'Existencia contada', '40');
        expect(find.text('Diferencia: +5'), findsOneWidget);

        await elegirEnLaHoja(
          tester,
          campoActual: nombreProducto,
          elegir: 'Tuerca hexagonal',
        );
        await esperarHasta(tester, tarjetaConsultada);

        // Con la existencia del producto nuevo vuelve a ofrecer la captura,
        // pero ya sin lo que se habia contado del anterior.
        expect(find.text('Físico 10 · Disponible 10'), findsOneWidget);
        expect(find.text('Forma de captura'), findsOneWidget);
        expect(
          find.widgetWithText(CampoFormulario, 'Existencia contada'),
          findsNothing,
        );
        await tocar(tester, 'Existencia contada');
        expect(
          tester
              .widget<TextFormField>(campo('Existencia contada'))
              .controller!
              .text,
          isEmpty,
        );
        expect(find.textContaining('Diferencia:'), findsNothing);
      });

      testWidgets('cambiar de motivo vuelve a la captura normal', (
        tester,
      ) async {
        prepararApi(fisico: '35.000');
        await prepararConteo(tester);
        await escribir(tester, 'Existencia contada', '40');

        await elegirMotivo(tester, 'Robo');
        expect(find.text('Forma de captura'), findsNothing);
        expect(find.text('Dirección del ajuste'), findsOneWidget);
        expect(
          find.widgetWithText(CampoFormulario, 'Cantidad'),
          findsOneWidget,
        );

        // Y al volver al conteo se parte de la captura normal.
        await elegirMotivo(tester, 'Conteo físico');
        expect(find.text('Forma de captura'), findsOneWidget);
        expect(
          find.widgetWithText(CampoFormulario, 'Existencia contada'),
          findsNothing,
        );
      });

      testWidgets('tras un 422 de stock se conserva lo contado y se recalcula '
          'con la existencia real', (tester) async {
        prepararApi(fisico: '35.000');
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(422, {
            'detail': stockInsuficiente,
            'campo': 'cantidad',
            'stock_actual': '3.000',
          }),
        );
        await prepararConteo(tester);
        await escribir(tester, 'Existencia contada', '30');
        expect(find.text('Diferencia: -5'), findsOneWidget);

        // La comprobacion previa al envio todavia ve 35; entre ella y el POST
        // otra persona saca piezas: el servidor responde 422 y la consulta que
        // sigue ya ve 3.
        var lecturas = 0;
        api.en('GET', ApiConstants.stockDisponible, (_) {
          lecturas++;
          return Respuesta(
            200,
            ApiFalsa.pagina([existencia(lecturas == 1 ? '35.000' : '3.000')]),
          );
        });
        await registrar(tester);
        await esperarHasta(
          tester,
          () => find.text('Físico 3 · Disponible 3').evaluate().isNotEmpty,
        );

        expect(
          find.text('$criterio\n$stockInsuficiente Existencia actual: 3.'),
          findsOneWidget,
        );
        // Sigue en la captura por existencia contada, con lo que ya se habia
        // escrito, y la diferencia se recalcula contra la existencia real.
        expect(
          tester
              .widget<TextFormField>(campo('Existencia contada'))
              .controller!
              .text,
          '30',
        );
        expect(resaltadoCampo(tester, 'Existencia contada'), isTrue);
        expect(find.text('Diferencia: +27'), findsOneWidget);
        expect(find.text('Saldo resultante: 30'), findsOneWidget);
      });

      testWidgets('mientras vuelve a consultar tras un 422 no se pierde la '
          'captura por existencia contada', (tester) async {
        prepararApi(fisico: '35.000');
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(422, {
            'detail': stockInsuficiente,
            'campo': 'cantidad',
            'stock_actual': '3.000',
          }),
        );
        await prepararConteo(tester);
        await escribir(tester, 'Existencia contada', '30');
        // La comprobacion previa al envio todavia ve 35 (pasa sin esperar); la
        // consulta que sigue al 422 ya ve 3.
        var consultas = 0;
        api.en('GET', ApiConstants.stockDisponible, (_) {
          consultas++;
          return Respuesta(
            200,
            ApiFalsa.pagina([existencia(consultas == 1 ? '35.000' : '3.000')]),
          );
        });

        // Desde aqui las lecturas quedan en espera (salvo la comprobacion
        // previa): se ve el formulario justo despues del 422, con la tarjeta
        // todavia consultando.
        final lecturas = _AdaptadorQueRetieneLecturas(api, dejarPasar: 1);
        ApiClient.instancia.adaptadorParaPruebas = lecturas;
        await registrar(tester);

        expect(find.textContaining('Consultando existencia'), findsOneWidget);
        expect(find.textContaining('Existencia actual: 3.'), findsOneWidget);
        // La captura no desaparece ni parpadea mientras llega la existencia
        // real: sigue lo escrito y la diferencia con lo ultimo que se sabia.
        expect(find.text('Forma de captura'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(campo('Existencia contada'))
              .controller!
              .text,
          '30',
        );
        expect(find.text('Diferencia: -5'), findsOneWidget);

        lecturas.liberar.complete();
        await esperarHasta(
          tester,
          () => find.text('Físico 3 · Disponible 3').evaluate().isNotEmpty,
        );
        expect(find.text('Diferencia: +27'), findsOneWidget);
      });

      testWidgets('si la existencia ya no se puede consultar vuelve la captura '
          'normal, y "Reintentar" permite volver a contar', (tester) async {
        prepararApi(fisico: '35.000');
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(422, {
            'detail': stockInsuficiente,
            'campo': 'cantidad',
            'stock_actual': '3.000',
          }),
        );
        await prepararConteo(tester);
        await escribir(tester, 'Existencia contada', '30');

        // La consulta que sigue al 422 falla (por ejemplo, se cayo la red).
        api.responde('GET', ApiConstants.stockDisponible, {
          'detail': 'boom',
        }, estado: 500);
        await registrar(tester);
        await esperarHasta(
          tester,
          () => find
              .text('No se pudo consultar la existencia.')
              .evaluate()
              .isNotEmpty,
        );

        // Sin existencia con la que comparar no se puede contar.
        expect(find.text('Forma de captura'), findsNothing);
        expect(
          find.widgetWithText(CampoFormulario, 'Existencia contada'),
          findsNothing,
        );
        expect(find.text('Dirección del ajuste'), findsOneWidget);

        // Vuelve el servicio: la tarjeta recupera la existencia y se ofrece de
        // nuevo contar, partiendo de la captura normal.
        api.responde(
          'GET',
          ApiConstants.stockDisponible,
          ApiFalsa.pagina([existencia('3.000')]),
        );
        await tester.tap(find.text('Reintentar'));
        await tester.pump();
        await esperarHasta(
          tester,
          () => find.text('Físico 3 · Disponible 3').evaluate().isNotEmpty,
        );
        expect(find.text('Forma de captura'), findsOneWidget);
        expect(
          find.widgetWithText(CampoFormulario, 'Existencia contada'),
          findsNothing,
        );
      });
    });

    group('errores del servidor', () {
      testWidgets('422 de stock: muestra el criterio, la causa y la '
          'existencia real, resalta la cantidad y consulta de nuevo', (
        tester,
      ) async {
        prepararApi(fisico: '35.000');
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(422, {
            'detail': stockInsuficiente,
            'campo': 'cantidad',
            'stock_actual': '2.000',
          }),
        );
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await tocar(tester, 'Restar');
        await escribir(tester, 'Cantidad', '3');
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(1));

        // Mientras tanto otra persona saco piezas: la existencia real es 2.
        api.responde(
          'GET',
          ApiConstants.stockDisponible,
          ApiFalsa.pagina([existencia('2.000')]),
        );
        await registrar(tester);
        await esperarHasta(
          tester,
          () => find.text('Físico 2 · Disponible 2').evaluate().isNotEmpty,
        );

        expect(
          find.text('$criterio\n$stockInsuficiente Existencia actual: 2.'),
          findsOneWidget,
        );
        expect(resaltadoCampo(tester, 'Cantidad'), isTrue);
        // La tarjeta volvio a consultar y ya muestra la existencia real.
        expect(api.de('GET', ApiConstants.stockDisponible), hasLength(2));
        // El formulario sigue en pie y se puede corregir.
        expect(
          tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
          isNotNull,
        );
        // Con la existencia real a la vista, el propio campo explica que 3 no
        // cabe.
        expect(
          find.text(
            'El ajuste deja el saldo en negativo (existencia actual: 2).',
          ),
          findsOneWidget,
        );

        // Al corregir la cantidad se quita el resaltado, pero la explicacion
        // del servidor sigue a la vista hasta el siguiente intento.
        await escribir(tester, 'Cantidad', '2');
        expect(resaltadoCampo(tester, 'Cantidad'), isFalse);
        expect(find.textContaining('Existencia actual: 2.'), findsOneWidget);
        expect(find.textContaining('saldo en negativo'), findsNothing);
      });

      testWidgets('422 del producto: lo resalta, y elegir otro quita el '
          'resaltado y el aviso', (tester) async {
        prepararApi();
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(422, {
            'detail': 'Producto no encontrado o dado de baja.',
            'campo': 'producto_id',
          }),
        );
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');

        await registrar(tester);

        expect(
          find.text('$criterio\nProducto no encontrado o dado de baja.'),
          findsOneWidget,
        );
        expect(resaltadoSeleccion(tester, 'Producto'), isTrue);
        expect(resaltadoSeleccion(tester, 'Almacén'), isFalse);

        await elegirEnLaHoja(
          tester,
          campoActual: nombreProducto,
          elegir: 'Tuerca hexagonal',
        );
        // Con otro producto la tarjeta consulta de nuevo: se espera a que
        // termine para no dejar una peticion en vuelo al cerrar la prueba.
        await esperarHasta(tester, tarjetaConsultada);
        expect(resaltadoSeleccion(tester, 'Producto'), isFalse);
        expect(find.textContaining('Producto no encontrado'), findsNothing);
      });

      testWidgets(
        '422 del motivo: lo explica y lo resalta, y elegir otro quita '
        'el aviso',
        (tester) async {
          prepararApi();
          api.en(
            'POST',
            ApiConstants.ajustes,
            (_) => const Respuesta(422, {
              'detail': 'motivo debe ser uno de: conteo_fisico, merma, otro.',
              'campo': 'motivo',
            }),
          );
          await abrir(tester);
          await elegirMotivo(tester, 'Merma');
          await elegirElPar(tester);
          await escribir(tester, 'Cantidad', '3');

          await registrar(tester);

          expect(
            find.text(
              '$criterio\nmotivo debe ser uno de: conteo_fisico, merma, otro.',
            ),
            findsOneWidget,
          );
          expect(resaltadoMotivo(tester), isTrue);
          // Elegir otro motivo quita el aviso y el resaltado.
          await elegirMotivo(tester, 'Robo');
          expect(find.textContaining('motivo debe ser uno de'), findsNothing);
          expect(resaltadoMotivo(tester), isFalse);
        },
      );

      testWidgets('un error del servidor (500) muestra el criterio y una '
          'causa generica, y el formulario se puede volver a usar', (
        tester,
      ) async {
        prepararApi();
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(500, {'detail': 'Traceback (most recent...'}),
        );
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');

        await registrar(tester);

        expect(
          find.text('$criterio\nIntente de nuevo en unos minutos.'),
          findsOneWidget,
        );
        // Nada de la traza del servidor llega al usuario.
        expect(find.textContaining('Traceback'), findsNothing);
        expect(
          tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
          isNotNull,
        );

        // El servidor se recupera: el mismo formulario registra el ajuste.
        api.responde('POST', ApiConstants.ajustes, {'id': 'x'}, estado: 201);
        await registrar(tester);
        expect(api.de('POST', ApiConstants.ajustes), hasLength(2));
        await cerrarElFormulario(tester);
      });

      testWidgets('sin permiso (403): el criterio y la causa', (tester) async {
        prepararApi();
        api.en(
          'POST',
          ApiConstants.ajustes,
          (_) => const Respuesta(403, {
            'detail': 'No cuenta con permisos para esta operacion',
            'permiso_requerido': 'inventario:ajustes:crear',
          }),
        );
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');

        await registrar(tester);

        expect(
          find.text('$criterio\nNo cuenta con permisos para esta operación.'),
          findsOneWidget,
        );
        expect(resultado, isNull);
      });

      testWidgets('sin conexion muestra el criterio y como reintentar, sin '
          'la direccion tecnica', (tester) async {
        prepararApi();
        var intentos = 0;
        api.en('POST', ApiConstants.ajustes, (_) {
          intentos++;
          if (intentos == 1) throw StateError('sin conexion');
          return const Respuesta(201, {'id': 'x'});
        });
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');

        await registrar(tester);

        // Sin respuesta no se sabe si el ajuste llego a guardarse y el backend
        // no deduplica: se pide comprobarlo antes de repetirlo.
        expect(
          find.text(
            '$criterio\nNo se pudo conectar con el servidor. Revise su '
            'conexión e intente de nuevo.\nAntes de repetirlo, compruebe si el '
            'ajuste ya quedó registrado (por ejemplo, en el Kardex).',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Destino'), findsNothing);

        // Vuelve la red: el mismo formulario registra el ajuste.
        await registrar(tester);
        expect(intentos, 2);
        await cerrarElFormulario(tester);
      });

      testWidgets('un nuevo intento limpia el aviso anterior', (tester) async {
        prepararApi();
        var intentos = 0;
        api.en('POST', ApiConstants.ajustes, (_) {
          intentos++;
          return intentos == 1
              ? const Respuesta(500, {'detail': 'boom'})
              : const Respuesta(201, {'id': 'x'});
        });
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');
        await registrar(tester);
        expect(find.textContaining(criterio), findsOneWidget);

        // Al enviar de nuevo el aviso viejo desaparece de inmediato.
        await verEnPantalla(tester, botonRegistrar());
        await tester.tap(botonRegistrar());
        await tester.pump();
        expect(find.textContaining(criterio), findsNothing);
        await esperarHasta(tester, () => !enviando());
        await cerrarElFormulario(tester);
      });

      testWidgets('un intento con la cantidad invalida tambien quita el aviso '
          'del servidor', (tester) async {
        prepararApi();
        api.responde('POST', ApiConstants.ajustes, {
          'detail': 'boom',
        }, estado: 500);
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');
        await registrar(tester);
        expect(find.textContaining(criterio), findsOneWidget);

        // Ahora la cantidad no es valida: el error queda bajo el campo y el
        // aviso del intento anterior ya no describe lo que pasa.
        await escribir(tester, 'Cantidad', '0');
        await registrar(tester);

        expect(find.text('Debe ser mayor que cero'), findsOneWidget);
        expect(find.textContaining(criterio), findsNothing);
        expect(api.de('POST', ApiConstants.ajustes), hasLength(1));
      });
    });

    group('un solo envio', () {
      Future<void> prepararEnvio(WidgetTester tester) async {
        prepararApi();
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');
        await verEnPantalla(tester, botonRegistrar());
      }

      testWidgets('la tecla "listo" del teclado no registra el ajuste: es '
          'irreversible y se registra con el boton', (tester) async {
        await prepararEnvio(tester);

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await esperarRed(tester);

        expect(api.de('POST', ApiConstants.ajustes), isEmpty);
        expect(find.text('Ajuste de inventario'), findsOneWidget);
      });

      testWidgets('un segundo toque no duplica el ajuste y el boton gira', (
        tester,
      ) async {
        await prepararEnvio(tester);

        // Dos toques seguidos, sin dar tiempo a repintar entre uno y otro: el
        // backend no tiene idempotencia y registraria el ajuste dos veces.
        await tester.tap(botonRegistrar());
        await tester.tap(botonRegistrar());
        await tester.pump();

        final boton = find.byType(ElevatedButton);
        expect(tester.widget<ElevatedButton>(boton).onPressed, isNull);
        expect(enviando(), isTrue);

        await esperarHasta(tester, () => !enviando());
        expect(api.de('POST', ApiConstants.ajustes), hasLength(1));
        await cerrarElFormulario(tester);
      });

      testWidgets('mientras se envia: campos bloqueados y no se puede salir', (
        tester,
      ) async {
        await prepararEnvio(tester);
        final pausado = _AdaptadorPausado(api);
        ApiClient.instancia.adaptadorParaPruebas = pausado;

        await tester.tap(botonRegistrar());
        await tester.pump();

        // La peticion esta en vuelo: todo queda bloqueado.
        expect(enviando(), isTrue);
        expect(
          tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
          isNull,
        );
        expect(
          tester.widget<TextFormField>(campo('Cantidad')).enabled,
          isFalse,
        );
        expect(
          tester
              .widget<DropdownButtonFormField<MotivoAjuste>>(
                find.byType(DropdownButtonFormField<MotivoAjuste>),
              )
              .onChanged,
          isNull,
        );
        expect(
          tester
              .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
              .onSelectionChanged,
          isNull,
        );
        for (final etiqueta in ['Producto', 'Almacén']) {
          expect(
            tester
                .widget<CampoSeleccion>(
                  find.widgetWithText(CampoSeleccion, etiqueta),
                )
                .onTap,
            isNull,
            reason: etiqueta,
          );
        }

        // Salir ahora dejaria al usuario sin saber como termino el ajuste: la
        // peticion sigue en el servidor.
        await tester.tap(find.byType(CloseButton));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Ajuste de inventario'), findsOneWidget);
        expect(resultado, isNull);

        // Llega la respuesta: se cierra y devuelve true.
        pausado.liberar.complete();
        await esperarHasta(tester, () => !enviando());
        await cerrarElFormulario(tester);
        expect(find.text('Ajuste de inventario'), findsNothing);
        expect(api.de('POST', ApiConstants.ajustes), hasLength(1));
      });

      testWidgets('cerrar sin guardar devuelve false y no envia nada', (
        tester,
      ) async {
        prepararApi();
        await abrir(tester);

        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();

        expect(resultado, isFalse);
        expect(api.de('POST', ApiConstants.ajustes), isEmpty);
      });

      testWidgets('si el envio falla se puede cerrar de nuevo y devuelve '
          'false', (tester) async {
        prepararApi();
        api.responde('POST', ApiConstants.ajustes, {
          'detail': 'boom',
        }, estado: 500);
        await abrir(tester);
        await elegirMotivo(tester, 'Merma');
        await elegirElPar(tester);
        await escribir(tester, 'Cantidad', '3');
        await registrar(tester);

        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();

        expect(find.text('Ajuste de inventario'), findsNothing);
        expect(resultado, isFalse);
      });
    });
  });
}
