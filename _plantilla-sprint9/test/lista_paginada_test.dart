import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaerpmobile/core/network/api_exception.dart';
import 'package:novaerpmobile/core/widgets/lista_paginada.dart';
import 'package:novaerpmobile/models/paginado.dart';

Paginado<String> _pagina(List<String> elementos) => Paginado(
  total: elementos.length,
  pagina: 1,
  tamanoPagina: 20,
  numeroPaginas: 1,
  elementos: elementos,
);

void main() {
  testWidgets('recargar durante una carga descarta la respuesta vieja', (
    tester,
  ) async {
    final pendientes = <Completer<Paginado<String>>>[];
    final llave = GlobalKey<ListaPaginadaState<String>>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListaPaginada<String>(
            key: llave,
            cargar: (_) {
              final c = Completer<Paginado<String>>();
              pendientes.add(c);
              return c.future;
            },
            itemBuilder: (_, e) => Text(e),
          ),
        ),
      ),
    );
    expect(pendientes, hasLength(1)); // primera consulta en vuelo

    // El usuario cambia la busqueda antes de que responda la primera.
    llave.currentState!.recargar();
    await tester.pump();
    expect(pendientes, hasLength(2), reason: 'la recarga debe pedir de nuevo');

    // La consulta nueva responde primero; la vieja llega tarde.
    pendientes[1].complete(_pagina(['nuevo']));
    await tester.pump();
    pendientes[0].complete(_pagina(['viejo']));
    await tester.pump();

    expect(find.text('nuevo'), findsOneWidget);
    expect(find.text('viejo'), findsNothing);
  });

  testWidgets('recargar vuelve a pedir la primera pagina', (tester) async {
    var llamadas = 0;
    final llave = GlobalKey<ListaPaginadaState<String>>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListaPaginada<String>(
            key: llave,
            cargar: (pagina) async {
              llamadas++;
              return _pagina(['fila $llamadas']);
            },
            itemBuilder: (_, e) => Text(e),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('fila 1'), findsOneWidget);

    await llave.currentState!.recargar();
    await tester.pumpAndSettle();

    expect(find.text('fila 2'), findsOneWidget);
    expect(find.text('fila 1'), findsNothing);
  });

  testWidgets('recargar vuelve al tope aunque la respuesta llegue de inmediato '
      '(cambiar un filtro estando abajo no deja ver solo las ultimas filas)', (
    tester,
  ) async {
    // 60 filas altas: hay desplazamiento. Despues de la recarga solo hay 3.
    var pocas = false;
    final llave = GlobalKey<ListaPaginadaState<String>>();
    Paginado<String> pagina(int n) => Paginado(
      total: pocas ? 3 : 60,
      pagina: n,
      tamanoPagina: 20,
      numeroPaginas: pocas ? 1 : 3,
      elementos: pocas
          ? ['fila 0', 'fila 1', 'fila 2']
          : [for (var i = 0; i < 20; i++) 'fila ${(n - 1) * 20 + i}'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListaPaginada<String>(
            key: llave,
            cargar: (n) async => pagina(n),
            itemBuilder: (_, e) => SizedBox(height: 80, child: Text(e)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // El usuario baja hasta el final de lo cargado.
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('fila 0'), findsNothing);

    // Cambia un filtro: la misma lista se recarga y ahora hay 3 resultados.
    pocas = true;
    await llave.currentState!.recargar();
    await tester.pumpAndSettle();

    expect(find.text('fila 0'), findsOneWidget);
    expect(find.text('fila 1'), findsOneWidget);
    expect(find.text('fila 2'), findsOneWidget);
    expect(tester.getTopLeft(find.text('fila 0')).dy, lessThan(100));
  });

  testWidgets('si lo cargado no llena la pantalla pide la siguiente pagina '
      'solo, hasta que haya de donde bajar', (tester) async {
    final pedidas = <int>[];
    Paginado<String> pagina(int n) => Paginado(
      total: 8,
      pagina: n,
      tamanoPagina: 2,
      numeroPaginas: 4,
      elementos: ['a$n', 'b$n'],
    );

    // Pantalla alta (zoom reducido o tableta): 2 filas de 56 dp no la llenan.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListaPaginada<String>(
            cargar: (n) async {
              pedidas.add(n);
              return pagina(n);
            },
            itemBuilder: (_, e) => SizedBox(height: 56, child: Text(e)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Sin tocar nada se trajeron las 4 paginas: las 8 filas caben en pantalla.
    expect(pedidas, [1, 2, 3, 4]);
    expect(find.text('a1'), findsOneWidget);
    expect(find.text('b4'), findsOneWidget);
  });

  testWidgets('actualizar reemplaza los datos sin vaciar la lista', (
    tester,
  ) async {
    var version = 1;
    final pendiente = <Completer<Paginado<String>>>[];
    final llave = GlobalKey<ListaPaginadaState<String>>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListaPaginada<String>(
            key: llave,
            cargar: (_) {
              if (version == 1) return Future.value(_pagina(['viejo']));
              final c = Completer<Paginado<String>>();
              pendiente.add(c);
              return c.future;
            },
            itemBuilder: (_, e) => Text(e),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('viejo'), findsOneWidget);

    version = 2;
    final futuro = llave.currentState!.actualizar();
    await tester.pump();

    // Mientras llegan los datos nuevos, lo anterior sigue visible y no hay
    // indicador de carga a pantalla completa.
    expect(find.text('viejo'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    pendiente.single.complete(_pagina(['nuevo']));
    await futuro;
    await tester.pump();
    expect(find.text('nuevo'), findsOneWidget);
    expect(find.text('viejo'), findsNothing);
  });

  testWidgets('con la letra al doble en un telefono chico el mensaje de vacio '
      'y el de error no se desbordan', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget lista({required bool falla}) => MaterialApp(
      builder: (contexto, hijo) => MediaQuery(
        data: MediaQuery.of(
          contexto,
        ).copyWith(textScaler: const TextScaler.linear(2.0)),
        child: hijo!,
      ),
      home: Scaffold(
        body: ListaPaginada<String>(
          key: ValueKey(falla),
          mensajeVacio:
              'Sin movimientos con estos filtros, pruebe quitando '
              'alguno de ellos',
          mensajeError: 'No fue posible consultar el kardex del producto.',
          causaDelError: (_) =>
              'No se pudo conectar con el servidor. Revise '
              'su conexion e intente de nuevo.',
          cargar: (_) async {
            if (falla) throw const ApiException(mensaje: 'sin red');
            return _pagina(const []);
          },
          itemBuilder: (_, e) => Text(e),
        ),
      ),
    );

    // Vacio: sin la vista desplazable el texto, de 5 lineas, no cabe en la
    // mitad de la pantalla (240 dp) y se desborda.
    await tester.pumpWidget(lista(falla: false));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Sin movimientos'), findsOneWidget);

    // Error: criterio, causa y boton, mas altos aun.
    await tester.pumpWidget(lista(falla: true));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('No fue posible consultar'), findsOneWidget);
    expect(find.textContaining('Revise'), findsOneWidget);
  });

  group('fallo al pedir una pagina posterior', () {
    // Pagina 1 con filas altas para que haya scroll y se pida la 2.
    Paginado<String> primera() => Paginado(
      total: 40,
      pagina: 1,
      tamanoPagina: 20,
      numeroPaginas: 2,
      elementos: [for (var i = 0; i < 20; i++) 'fila $i'],
    );

    Future<void> llegarAlFinal(
      WidgetTester tester,
      ApiException error, {
      String? mensajeError,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListaPaginada<String>(
              mensajeError: mensajeError,
              cargar: (pagina) async {
                if (pagina == 1) return primera();
                throw error;
              },
              itemBuilder: (_, e) => ListTile(title: Text(e)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
    }

    const caida = ApiException(
      mensaje:
          'No se pudo establecer la conexion.\n\nDestino: http://x/?page=2',
    );

    testWidgets('muestra el texto fijo del criterio, sin la URL tecnica', (
      tester,
    ) async {
      await llegarAlFinal(
        tester,
        caida,
        mensajeError: 'No fue posible generar el reporte.',
      );

      expect(find.text('No fue posible generar el reporte.'), findsOneWidget);
      expect(find.textContaining('Destino'), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('sin texto fijo conserva el mensaje del servidor', (
      tester,
    ) async {
      await llegarAlFinal(tester, caida);

      expect(find.textContaining('Destino'), findsOneWidget);
    });

    testWidgets(
      'el 403 conserva el detalle del permiso aunque haya texto fijo',
      (tester) async {
        await llegarAlFinal(
          tester,
          const ApiException(
            statusCode: 403,
            mensaje: 'Falta el permiso core:reportes:leer.',
          ),
          mensajeError: 'No fue posible generar el reporte.',
        );

        expect(
          find.text('Falta el permiso core:reportes:leer.'),
          findsOneWidget,
        );
        expect(find.text('No fue posible generar el reporte.'), findsNothing);
      },
    );
  });

  group('causaDelError: una linea de causa bajo el texto fijo', () {
    const criterio = 'No fue posible consultar el kardex del producto.';
    const sinRed = ApiException(
      mensaje:
          'No se pudo establecer la conexion.\n\nDestino: http://x/?page=1',
    );

    /// Cuenta las veces que se consulta, para saber cuando NO se usa.
    var consultas = 0;
    String? causa(ApiException e) {
      consultas++;
      return e.esErrorDeRed ? 'Revise su conexion.' : 'Intente mas tarde.';
    }

    setUp(() => consultas = 0);

    Future<void> abrir(
      WidgetTester tester, {
      required Future<Paginado<String>> Function(int pagina) cargar,
      String? mensajeError = criterio,
      bool conCausa = true,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListaPaginada<String>(
              mensajeError: mensajeError,
              causaDelError: conCausa ? causa : null,
              cargar: cargar,
              itemBuilder: (_, e) => ListTile(title: Text(e)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('sin conexion: el texto fijo y la causa, cada uno en su linea, '
        'sin la URL tecnica', (tester) async {
      await abrir(tester, cargar: (_) async => throw sinRed);

      expect(find.text(criterio), findsOneWidget);
      expect(find.text('Revise su conexion.'), findsOneWidget);
      expect(find.textContaining('Destino'), findsNothing);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('un error del servidor tambien agrega su causa', (
      tester,
    ) async {
      await abrir(
        tester,
        cargar: (_) async =>
            throw const ApiException(statusCode: 500, mensaje: 'Traceback...'),
      );

      expect(find.text(criterio), findsOneWidget);
      expect(find.text('Intente mas tarde.'), findsOneWidget);
      expect(find.textContaining('Traceback'), findsNothing);
    });

    testWidgets(
      'el 403 conserva el texto del servidor y no consulta la causa',
      (tester) async {
        await abrir(
          tester,
          cargar: (_) async => throw const ApiException(
            statusCode: 403,
            mensaje: 'Falta el permiso inventario:kardex:leer.',
          ),
        );

        expect(
          find.text('Falta el permiso inventario:kardex:leer.'),
          findsOneWidget,
        );
        expect(find.text(criterio), findsNothing);
        expect(find.text('Intente mas tarde.'), findsNothing);
        expect(consultas, 0);
      },
    );

    testWidgets(
      'un fallo inesperado al leer la respuesta muestra solo el texto '
      'fijo: no se sabe explicarlo (y no se hace pasar por falta de red)',
      (tester) async {
        await abrir(tester, cargar: (_) async => throw StateError('boom'));

        expect(find.text(criterio), findsOneWidget);
        expect(find.text('Revise su conexion.'), findsNothing);
        expect(find.text('Intente mas tarde.'), findsNothing);
        expect(consultas, 0);
      },
    );

    testWidgets('sin texto fijo no se usa: el mensaje del servidor basta', (
      tester,
    ) async {
      await abrir(
        tester,
        mensajeError: null,
        cargar: (_) async => throw sinRed,
      );

      expect(find.textContaining('Destino'), findsOneWidget);
      expect(find.text('Revise su conexion.'), findsNothing);
      expect(consultas, 0);
    });

    testWidgets('sin la funcion todo queda como antes: solo el texto fijo', (
      tester,
    ) async {
      await abrir(tester, conCausa: false, cargar: (_) async => throw sinRed);

      expect(find.text(criterio), findsOneWidget);
      expect(find.text('Revise su conexion.'), findsNothing);
    });

    testWidgets('al reintentar con exito la causa desaparece', (tester) async {
      var fallar = true;
      await abrir(
        tester,
        cargar: (_) async {
          if (fallar) throw sinRed;
          return _pagina(['fila 1']);
        },
      );
      expect(find.text('Revise su conexion.'), findsOneWidget);

      fallar = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(find.text('fila 1'), findsOneWidget);
      expect(find.text('Revise su conexion.'), findsNothing);
      expect(find.text(criterio), findsNothing);
    });

    testWidgets(
      'al fallar una pagina posterior el pie lleva el texto fijo y la '
      'causa',
      (tester) async {
        await abrir(
          tester,
          cargar: (pagina) async {
            if (pagina == 1) {
              return Paginado(
                total: 40,
                pagina: 1,
                tamanoPagina: 20,
                numeroPaginas: 2,
                elementos: [for (var i = 0; i < 20; i++) 'fila $i'],
              );
            }
            throw sinRed;
          },
        );
        await tester.drag(find.byType(ListView), const Offset(0, -5000));
        await tester.pumpAndSettle();

        expect(find.text(criterio), findsOneWidget);
        expect(find.text('Revise su conexion.'), findsOneWidget);
        expect(find.textContaining('Destino'), findsNothing);
        expect(find.text('Reintentar'), findsOneWidget);
      },
    );
  });
}
