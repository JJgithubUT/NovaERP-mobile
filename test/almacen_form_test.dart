import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/config/api_constants.dart';
import 'package:novaerpmobile/core/config/app_colors.dart';
import 'package:novaerpmobile/core/config/app_theme.dart';
import 'package:novaerpmobile/core/network/api_client.dart';
import 'package:novaerpmobile/core/widgets/campo_formulario.dart';
import 'package:novaerpmobile/screens/inventory/forms/almacen_form.dart';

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

/// Contraste entre dos colores opacos segun WCAG (de 1 a 21). El minimo AA para
/// texto normal es 4.5.
double contraste(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final claro = la > lb ? la : lb;
  final oscuro = la > lb ? lb : la;
  return (claro + 0.05) / (oscuro + 0.05);
}

/// Color con el que se pinta de verdad un texto (ya mezclado con el estilo por
/// defecto del tema).
Color colorDelTexto(WidgetTester tester, Finder texto) {
  final parrafo = tester.renderObject<RenderParagraph>(
    find.descendant(of: texto, matching: find.byType(RichText)).first,
  );
  return parrafo.text.style!.color!;
}

/// HU61 - formulario de alta de almacen: validaciones, cuerpo enviado,
/// errores del servidor con el mensaje del criterio, resaltado de campo y
/// proteccion contra el doble envio. Con el tema real de la app.
void main() {
  late ApiFalsa api;

  setUp(() => api = ApiFalsa.instalar());
  tearDown(ApiFalsa.restaurar);

  const criterio = 'No fue posible registrar el almacén.';
  const respuestaCreado = {
    'id': 'nuevo-1',
    'nombre': 'Bodega Norte',
    'ubicacion': null,
    'activo': true,
  };

  bool? resultado;

  /// Abre el formulario como lo hace la pantalla base: empujado sobre otra
  /// ruta, devolviendo true si se guardo.
  Future<void> abrir(WidgetTester tester, {double escalaDeLetra = 1.0}) async {
    resultado = null;
    // Pantalla de telefono.
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (contexto, hijo) => MediaQuery(
          data: MediaQuery.of(
            contexto,
          ).copyWith(textScaler: TextScaler.linear(escalaDeLetra)),
          child: hijo!,
        ),
        home: Builder(
          builder: (contexto) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async =>
                    resultado = await abrirAltaAlmacen(contexto),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  final campoNombre = find.byType(TextFormField).at(0);
  final campoUbicacion = find.byType(TextFormField).at(1);
  final botonRegistrar = find.byType(ElevatedButton);

  CampoFormulario campo(WidgetTester tester, int indice) =>
      tester.widget<CampoFormulario>(find.byType(CampoFormulario).at(indice));

  Future<void> registrar(WidgetTester tester) async {
    await tester.tap(botonRegistrar);
    await tester.pump();
    await esperarRed(tester);
  }

  group('contenido del formulario', () {
    testWidgets('pide nombre y ubicacion y muestra el estado sin editarlo', (
      tester,
    ) async {
      await abrir(tester);

      expect(find.text('Nuevo almacén'), findsOneWidget);
      expect(find.text('Nombre'), findsOneWidget);
      expect(find.text('Dirección o ubicación (opcional)'), findsOneWidget);
      expect(find.text('Registrar almacén'), findsOneWidget);
      expect(find.byType(TextFormField), findsNWidgets(2));

      // El estado es informativo: el backend siempre crea el almacen activo.
      expect(find.text('Estado: Activo'), findsOneWidget);
      expect(find.text('Un almacén nuevo nace activo.'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.byType(DropdownButtonFormField<bool>), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('el boton y los campos tienen area tactil suficiente', (
      tester,
    ) async {
      await abrir(tester);

      expect(tester.getSize(botonRegistrar).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(campoNombre).height, greaterThanOrEqualTo(40));
      expect(tester.getSize(campoUbicacion).height, greaterThanOrEqualTo(40));
    });
  });

  group('validacion local (nada sale al servidor)', () {
    testWidgets('nombre vacio: El nombre es obligatorio', (tester) async {
      await abrir(tester);

      await tester.tap(botonRegistrar);
      await tester.pump();

      expect(find.text('El nombre es obligatorio'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('nombre de solo espacios tambien es obligatorio', (
      tester,
    ) async {
      await abrir(tester);

      await tester.enterText(campoNombre, '    ');
      await tester.tap(botonRegistrar);
      await tester.pump();

      expect(find.text('El nombre es obligatorio'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('nombre de mas de 200 caracteres se rechaza', (tester) async {
      await abrir(tester);

      await tester.enterText(campoNombre, 'N' * 201);
      await tester.tap(botonRegistrar);
      await tester.pump();

      expect(find.text('Máximo 200 caracteres'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('ubicacion de mas de 200 caracteres se rechaza', (
      tester,
    ) async {
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.enterText(campoUbicacion, 'U' * 201);
      await tester.tap(botonRegistrar);
      await tester.pump();

      expect(find.text('Máximo 200 caracteres'), findsOneWidget);
      expect(api.peticiones, isEmpty);
    });

    testWidgets('exactamente 200 caracteres si se acepta', (tester) async {
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'N' * 200);
      await tester.enterText(campoUbicacion, 'U' * 200);
      await registrar(tester);

      final envio = api.de('POST', ApiConstants.almacenes).single;
      expect((envio.cuerpo as Map)['nombre'], 'N' * 200);
      expect((envio.cuerpo as Map)['ubicacion'], 'U' * 200);
    });
  });

  group('cuerpo enviado y cierre', () {
    testWidgets('manda nombre y ubicacion recortados y devuelve true', (
      tester,
    ) async {
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, '  Bodega Norte  ');
      await tester.enterText(campoUbicacion, '  Monterrey, N.L.  ');
      await registrar(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.almacenes).single.cuerpo, {
        'nombre': 'Bodega Norte',
        'ubicacion': 'Monterrey, N.L.',
      });
      // Se cerro el formulario y quien lo abrio supo que se guardo.
      expect(find.text('Nuevo almacén'), findsNothing);
      expect(resultado, isTrue);
    });

    testWidgets('sin ubicacion la clave ni siquiera viaja', (tester) async {
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);

      final cuerpo = api.de('POST', ApiConstants.almacenes).single.cuerpo;
      expect(cuerpo, {'nombre': 'Bodega Norte'});
      expect((cuerpo as Map).containsKey('ubicacion'), isFalse);
    });

    testWidgets('una ubicacion de solo espacios tampoco se envia', (
      tester,
    ) async {
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.enterText(campoUbicacion, '     ');
      await registrar(tester);

      expect(api.de('POST', ApiConstants.almacenes).single.cuerpo, {
        'nombre': 'Bodega Norte',
      });
    });

    testWidgets('el boton "listo" del teclado en la ubicacion registra', (
      tester,
    ) async {
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.enterText(campoUbicacion, 'Puebla');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await esperarRed(tester);

      expect(api.de('POST', ApiConstants.almacenes), hasLength(1));
    });

    testWidgets('cerrar sin guardar devuelve false y no envia nada', (
      tester,
    ) async {
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega a medias');
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo almacén'), findsNothing);
      expect(resultado, isFalse);
      expect(api.peticiones, isEmpty);
    });
  });

  group('errores del servidor', () {
    testWidgets('nombre repetido: criterio, causa y campo resaltado', (
      tester,
    ) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'Ya existe un almacen con ese nombre en este tenant.',
        'campo': 'nombre',
      }, estado: 422);
      await abrir(tester);

      await tester.enterText(campoNombre, 'Almacén Central');
      await registrar(tester);

      // Primero el mensaje del criterio, luego la causa del servidor.
      expect(
        find.text(
          '$criterio\nYa existe un almacen con ese nombre en este tenant.',
        ),
        findsOneWidget,
      );
      expect(campo(tester, 0).resaltado, isTrue);
      expect(campo(tester, 1).resaltado, isFalse);
      // El formulario sigue abierto y se puede volver a intentar.
      expect(find.text('Nuevo almacén'), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(botonRegistrar).onPressed,
        isNotNull,
      );
      expect(resultado, isNull);
    });

    testWidgets('corregir el nombre quita el resaltado y se puede reintentar', (
      tester,
    ) async {
      var intentos = 0;
      api.en('POST', ApiConstants.almacenes, (peticion) {
        intentos++;
        if ((peticion.cuerpo as Map)['nombre'] == 'Almacén Central') {
          return const Respuesta(422, {
            'detail': 'Ya existe un almacen con ese nombre en este tenant.',
            'campo': 'nombre',
          });
        }
        return const Respuesta(201, respuestaCreado);
      });
      await abrir(tester);

      await tester.enterText(campoNombre, 'Almacén Central');
      await registrar(tester);
      expect(campo(tester, 0).resaltado, isTrue);

      await tester.enterText(campoNombre, 'Almacén Central 2');
      await tester.pump();
      expect(campo(tester, 0).resaltado, isFalse);

      await registrar(tester);
      await tester.pumpAndSettle();

      expect(intentos, 2);
      expect(
        (api.de('POST', ApiConstants.almacenes).last.cuerpo as Map)['nombre'],
        'Almacén Central 2',
      );
      expect(resultado, isTrue);
    });

    testWidgets('el servidor puede senalar la ubicacion', (tester) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'ubicacion excede el largo maximo (200 caracteres).',
        'campo': 'ubicacion',
      }, estado: 422);
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.enterText(campoUbicacion, 'Calle 1');
      await registrar(tester);

      expect(campo(tester, 0).resaltado, isFalse);
      expect(campo(tester, 1).resaltado, isTrue);
    });

    testWidgets('un campo que el formulario no tiene no resalta nada', (
      tester,
    ) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'Dato invalido.',
        'campo': 'cantidad',
      }, estado: 422);
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);

      expect(find.text('$criterio\nDato invalido.'), findsOneWidget);
      expect(campo(tester, 0).resaltado, isFalse);
      expect(campo(tester, 1).resaltado, isFalse);
    });

    testWidgets('conflicto sin campo: solo el banner, nada resaltado', (
      tester,
    ) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail':
            'El registro ya existe o entra en conflicto con otro; reintente.',
      }, estado: 422);
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);

      expect(
        find.text(
          '$criterio\nEl registro ya existe o entra en conflicto con otro; '
          'reintente.',
        ),
        findsOneWidget,
      );
      expect(campo(tester, 0).resaltado, isFalse);
    });

    testWidgets('error 500: criterio y una causa generica, sin tecnicismos', (
      tester,
    ) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'Traceback (most recent call last)...',
      }, estado: 500);
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);

      expect(
        find.text('$criterio\nIntente de nuevo en unos minutos.'),
        findsOneWidget,
      );
      expect(find.textContaining('Traceback'), findsNothing);
      expect(
        tester.widget<ElevatedButton>(botonRegistrar).onPressed,
        isNotNull,
      );
    });

    testWidgets('sin permiso (403): criterio y causa', (tester) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'No cuenta con permisos para esta operacion',
        'permiso_requerido': 'inventario:almacenes:crear',
      }, estado: 403);
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);

      expect(
        find.text('$criterio\nNo cuenta con permisos para esta operación.'),
        findsOneWidget,
      );
    });

    testWidgets('sin red: criterio y aviso de conexion, y se puede reintentar', (
      tester,
    ) async {
      var intentos = 0;
      api.en('POST', ApiConstants.almacenes, (_) {
        intentos++;
        if (intentos == 1) {
          throw DioException(
            requestOptions: RequestOptions(path: ApiConstants.almacenes),
            type: DioExceptionType.connectionError,
          );
        }
        return const Respuesta(201, respuestaCreado);
      });
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);

      // Sin respuesta no se sabe si el almacen llego a crearse: se pide
      // comprobarlo antes de repetir.
      expect(
        find.text(
          '$criterio\nNo se pudo conectar con el servidor. Revise su conexión '
          'e intente de nuevo.\nAntes de repetirlo, compruebe si el almacén ya '
          'quedó registrado (por ejemplo, en la lista de almacenes).',
        ),
        findsOneWidget,
      );
      // No se filtra la URL tecnica del cliente.
      expect(find.textContaining('Destino'), findsNothing);
      expect(campo(tester, 0).resaltado, isFalse);

      await registrar(tester);
      await tester.pumpAndSettle();
      expect(intentos, 2);
      expect(resultado, isTrue);
    });

    testWidgets('un nuevo intento limpia el aviso anterior', (tester) async {
      var intentos = 0;
      api.en('POST', ApiConstants.almacenes, (_) {
        intentos++;
        return intentos == 1
            ? const Respuesta(500, {'detail': 'boom'})
            : const Respuesta(201, respuestaCreado);
      });
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);
      expect(find.textContaining(criterio), findsOneWidget);

      // Al enviar de nuevo el aviso viejo desaparece de inmediato.
      await tester.tap(botonRegistrar);
      await tester.pump();
      expect(find.textContaining(criterio), findsNothing);
      await esperarRed(tester);
    });
  });

  group('un solo envio', () {
    testWidgets('doble toque seguido no duplica el POST', (tester) async {
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      // Dos toques antes de que la pantalla alcance a redibujar el boton
      // bloqueado: el backend no tiene idempotencia y crearia dos almacenes.
      await tester.tap(botonRegistrar);
      await tester.tap(botonRegistrar);
      await tester.pump();
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(api.de('POST', ApiConstants.almacenes), hasLength(1));
      expect(resultado, isTrue);
    });

    testWidgets('mientras envia: boton bloqueado, campos deshabilitados y '
        'no se puede cerrar', (tester) async {
      final pausado = _AdaptadorPausado(api);
      ApiClient.instancia.adaptadorParaPruebas = pausado;
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.tap(botonRegistrar);
      await tester.pump();

      // La peticion esta en vuelo.
      expect(tester.widget<ElevatedButton>(botonRegistrar).onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Registrar almacén'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(0)).enabled,
        isFalse,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).enabled,
        isFalse,
      );

      // Cerrar ahora dejaria el almacen creado sin aviso ni recarga.
      await tester.tap(find.byType(CloseButton));
      await tester.pump();
      expect(find.text('Nuevo almacén'), findsOneWidget);

      // Llega la respuesta: se cierra y devuelve true.
      pausado.liberar.complete();
      await esperarRed(tester);
      await tester.pumpAndSettle();
      expect(find.text('Nuevo almacén'), findsNothing);
      expect(resultado, isTrue);
      expect(api.de('POST', ApiConstants.almacenes), hasLength(1));
    });

    testWidgets('si el envio falla se puede cerrar de nuevo y devuelve false', (
      tester,
    ) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'boom',
      }, estado: 500);
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await registrar(tester);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.text('Nuevo almacén'), findsNothing);
      expect(resultado, isFalse);
    });

    testWidgets('si la pantalla se cierra por fuera a mitad del envio, la '
        'respuesta no truena', (tester) async {
      final pausado = _AdaptadorPausado(api);
      ApiClient.instancia.adaptadorParaPruebas = pausado;
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.tap(botonRegistrar);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Algo ajeno al formulario (por ejemplo cerrar sesion) lo saca de la
      // pila con la peticion en vuelo.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.text('Nuevo almacén'), findsNothing);

      pausado.liberar.complete();
      await esperarRed(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(resultado, isFalse);
    });
  });

  group('lo que viaja y lo que no', () {
    testWidgets('el estado no viaja: el backend siempre crea el almacen '
        'activo', (tester) async {
      api.responde(
        'POST',
        ApiConstants.almacenes,
        respuestaCreado,
        estado: 201,
      );
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.enterText(campoUbicacion, 'Puebla');
      await registrar(tester);

      final cuerpo =
          api.de('POST', ApiConstants.almacenes).single.cuerpo as Map;
      expect(cuerpo.keys, unorderedEquals(['nombre', 'ubicacion']));
      expect(cuerpo.containsKey('activo'), isFalse);
    });

    testWidgets('"siguiente" del teclado en el nombre pasa a la ubicacion', (
      tester,
    ) async {
      await abrir(tester);

      await tester.enterText(campoNombre, 'Bodega Norte');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();

      final ubicacion = tester.widget<EditableText>(
        find.byType(EditableText).at(1),
      );
      expect(ubicacion.focusNode.hasFocus, isTrue);
      expect(api.peticiones, isEmpty);
    });
  });

  group('letra grande', () {
    testWidgets('con la letra al doble el formulario y sus avisos no '
        'desbordan', (tester) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'Ya existe un almacen con ese nombre en este tenant. ' * 4,
        'campo': 'nombre',
      }, estado: 422);
      await abrir(tester, escalaDeLetra: 2.0);
      expect(tester.takeException(), isNull);

      await tester.enterText(campoNombre, 'Almacén ${'central ' * 20}');
      await tester.enterText(campoUbicacion, 'Calle ${'larga ' * 25}');
      // Con la letra grande el boton queda lejos: se envia con el "listo" del
      // teclado.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await esperarRed(tester);

      // El aviso queda al final de la pagina: se baja hasta el.
      await tester.scrollUntilVisible(
        find.textContaining(criterio),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(tester.takeException(), isNull);
      expect(find.textContaining(criterio), findsOneWidget);
    });
  });

  group('contraste y accesibilidad', () {
    /// Fondo opaco del recuadro mas cercano al texto.
    Color fondoPropio(WidgetTester tester, Finder texto) =>
        (tester
                    .widget<Container>(
                      find
                          .ancestor(of: texto, matching: find.byType(Container))
                          .first,
                    )
                    .decoration!
                as BoxDecoration)
            .color!;

    testWidgets('los textos del formulario llegan a 4.5:1', (tester) async {
      await abrir(tester);

      // Recuadro del estado: fondo propio y opaco.
      for (final texto in ['Estado: Activo', 'Un almacén nuevo nace activo.']) {
        expect(
          contraste(
            colorDelTexto(tester, find.text(texto)),
            fondoPropio(tester, find.text(texto)),
          ),
          greaterThanOrEqualTo(4.5),
          reason: '"$texto"',
        );
      }
      // Etiquetas y ayudas, directo sobre el fondo de la pantalla.
      for (final texto in [
        'Nombre',
        'Debe ser único: no puede repetir el de otro almacén.',
        'Dirección o ubicación (opcional)',
        'Ciudad, domicilio o referencia de la bodega.',
      ]) {
        expect(
          contraste(
            colorDelTexto(tester, find.text(texto)),
            AppColors.background,
          ),
          greaterThanOrEqualTo(4.5),
          reason: '"$texto"',
        );
      }
      // La sugerencia de cada campo, sobre el blanco del campo.
      for (final texto in ['Ej. Almacén central', 'Ej. Monterrey, N.L.']) {
        expect(
          contraste(colorDelTexto(tester, find.text(texto)), Colors.white),
          greaterThanOrEqualTo(4.5),
          reason: '"$texto"',
        );
      }
      // Boton: texto blanco sobre el guinda.
      expect(
        contraste(
          colorDelTexto(tester, find.text('Registrar almacén')),
          AppColors.primary,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('la sugerencia de cada campo se distingue de lo escrito', (
      tester,
    ) async {
      await abrir(tester);

      // El tema de la app la pinta igual que el texto escrito (negro): un
      // campo vacio parecia prellenado.
      for (final sugerencia in ['Ej. Almacén central', 'Ej. Monterrey, N.L.']) {
        expect(
          colorDelTexto(tester, find.text(sugerencia)),
          AppColors.textSecondary,
          reason: sugerencia,
        );
      }
      final escrito = tester
          .widget<EditableText>(find.byType(EditableText).first)
          .style
          .color!;
      expect(escrito, isNot(AppColors.textSecondary));
      expect(contraste(escrito, Colors.white), greaterThanOrEqualTo(7));
    });

    testWidgets('el aviso de error del servidor se lee', (tester) async {
      api.responde('POST', ApiConstants.almacenes, {
        'detail': 'Ya existe un almacen con ese nombre en este tenant.',
        'campo': 'nombre',
      }, estado: 422);
      await abrir(tester);
      await tester.enterText(campoNombre, 'Almacén Central');
      await registrar(tester);

      final aviso = find.text(
        '$criterio\nYa existe un almacen con ese nombre en este tenant.',
      );
      // El recuadro es un tinte translucido sobre el fondo de la pantalla.
      final fondo = Color.alphaBlend(
        fondoPropio(tester, aviso),
        AppColors.background,
      );
      expect(
        contraste(colorDelTexto(tester, aviso), fondo),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('cada campo se anuncia con su nombre y el estado se lee de '
        'un tiron', (tester) async {
      final semantica = tester.ensureSemantics();
      try {
        await abrir(tester);

        expect(
          find.semantics.byLabel(RegExp('^Nombre')).evaluate().single,
          isSemantics(isTextField: true),
        );
        expect(
          find.semantics
              .byLabel(RegExp(r'^Dirección o ubicación \(opcional\)'))
              .evaluate()
              .single,
          isSemantics(isTextField: true),
        );
        expect(
          find.semantics
              .byLabel('Estado: Activo\nUn almacén nuevo nace activo.')
              .evaluate(),
          hasLength(1),
        );
        expect(
          find.semantics.byLabel('Registrar almacén').evaluate().single,
          isSemantics(isButton: true, isEnabled: true),
        );
      } finally {
        semantica.dispose();
      }
    });
  });
}
