import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/lista_paginada.dart';
import '../../../models/inventario.dart';
import '../../../services/inventario_service.dart';
import 'mensajes_error.dart';

/// BASE de inventario: selectores compartidos por las HU que eligen un producto
/// o un almacen (HU62, HU64, HU65 en sus formularios; HU63, HU66, HU67 y HU68
/// como filtros). Ya hechos: ninguna HU los edita.
///
///   `elegirProducto`  -> hoja con busqueda contra el servidor (`?search=`)
///   `elegirAlmacen`   -> hoja que carga los almacenes (o usa la lista dada)
///   `CampoSeleccion`  -> campo que muestra la eleccion y abre la hoja
///
/// Las hojas miden el 85 % de la pantalla (menos el teclado) y se desplazan
/// por dentro; todo lo tocable tiene un `Material` detras para que se vea el
/// efecto al pulsar.

/// Selector de producto con busqueda contra el servidor.
///
/// El catalogo puede tener miles de filas, asi que no se descarga entero: se
/// reutiliza la busqueda paginada del backend (?search= sobre sku y nombre) y
/// se consulta mientras se escribe, con una pausa de 350 ms.
///
/// [soloActivos] es true para registrar operaciones (el backend rechaza un
/// producto descontinuado) y false para filtros de consulta, donde si interesa
/// ver el historial de uno descontinuado.
Future<Producto?> elegirProducto(
  BuildContext context, {
  bool soloActivos = true,
}) {
  return showModalBottomSheet<Producto>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HojaProductos(soloActivos: soloActivos),
  );
}

/// Selector de almacen. Son pocos por definicion, asi que se cargan todos y se
/// filtran en memoria.
///
/// Si se pasa [almacenes] se usa esa lista; si no, la hoja la pide al servidor
/// (con reintento si falla). [soloActivos] solo aplica a la carga propia: para
/// registrar operaciones hay que ofrecer unicamente los activos, para filtrar
/// consultas conviene ofrecer todos.
Future<Almacen?> elegirAlmacen(
  BuildContext context, {
  List<Almacen>? almacenes,
  String titulo = 'Elegir almacén',
  String? excluirId,
  bool soloActivos = true,
}) {
  return showModalBottomSheet<Almacen>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HojaAlmacenes(
      titulo: titulo,
      precargados: almacenes,
      excluirId: excluirId,
      soloActivos: soloActivos,
    ),
  );
}

// ------------------------------------------------------------------ hojas

/// Marco de las hojas: esquinas redondeadas, alto fijo que respeta el teclado
/// y un `Material` para que los `ListTile` pinten su efecto.
class _MarcoHoja extends StatelessWidget {
  const _MarcoHoja({required this.titulo, required this.children});

  final String titulo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final medidas = MediaQuery.of(context);
    final teclado = medidas.viewInsets.bottom;
    final alto = (medidas.size.height - teclado - medidas.padding.top) * 0.85;

    return Padding(
      padding: EdgeInsets.only(bottom: teclado),
      child: Material(
        color: AppColors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: alto,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 12, bottom: 18),
                  decoration: BoxDecoration(
                    color: AppColors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'INVENTARIO',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.6,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: AppColors.black,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

InputDecoration _decoracionBusqueda(String hint) {
  OutlineInputBorder borde(Color color, [double ancho = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: ancho),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
    // La lupa se conserva: dice de un vistazo que el campo busca.
    prefixIcon: const Icon(Icons.search_rounded, size: 20),
    prefixIconColor: AppColors.grey,
    filled: true,
    fillColor: AppColors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(vertical: 13),
    border: borde(AppColors.grey.withValues(alpha: 0.30)),
    enabledBorder: borde(AppColors.grey.withValues(alpha: 0.30)),
    focusedBorder: borde(AppColors.primary, 1.5),
  );
}

class _HojaProductos extends StatefulWidget {
  const _HojaProductos({required this.soloActivos});

  final bool soloActivos;

  @override
  State<_HojaProductos> createState() => _HojaProductosState();
}

class _HojaProductosState extends State<_HojaProductos> {
  final _servicio = InventarioService();
  final _busquedaController = TextEditingController();
  Timer? _pausa;

  String _busqueda = '';

  @override
  void dispose() {
    _pausa?.cancel();
    _busquedaController.dispose();
    super.dispose();
  }

  void _alEscribir(String valor) {
    _pausa?.cancel();
    _pausa = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final nueva = valor.trim();
      if (nueva != _busqueda) setState(() => _busqueda = nueva);
    });
  }

  @override
  Widget build(BuildContext context) {
    return _MarcoHoja(
      titulo: 'Elegir producto',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
          child: TextField(
            controller: _busquedaController,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: _decoracionBusqueda('Buscar por SKU o nombre'),
            onChanged: _alEscribir,
            onSubmitted: (valor) {
              _pausa?.cancel();
              setState(() => _busqueda = valor.trim());
            },
          ),
        ),
        Expanded(
          child: ListaPaginada<Producto>(
            // La Key incluye la busqueda: al cambiar, la lista se
            // reconstruye desde la pagina 1.
            key: ValueKey('productos-$_busqueda-${widget.soloActivos}'),
            // Texto fijo: sin el, un fallo de red mostraria el mensaje crudo con
            // la URL tecnica del servidor.
            mensajeError: 'No se pudieron cargar los productos.',
            cargar: (pagina) => _servicio.productos(
              pagina: pagina,
              busqueda: _busqueda.isEmpty ? null : _busqueda,
              soloActivos: widget.soloActivos ? true : null,
            ),
            mensajeVacio: _busqueda.isEmpty
                ? (widget.soloActivos
                      ? 'No hay productos activos'
                      : 'No hay productos')
                : 'Sin resultados para "$_busqueda"',
            iconoVacio: Icons.search_off,
            itemBuilder: (contexto, producto) => _FilaOpcion(
              titulo: producto.nombre,
              detalle: producto.sku,
              aviso: producto.activo ? null : 'Descontinuado',
              onTap: () => Navigator.of(contexto).pop(producto),
            ),
          ),
        ),
      ],
    );
  }
}

class _HojaAlmacenes extends StatefulWidget {
  const _HojaAlmacenes({
    required this.titulo,
    required this.precargados,
    required this.excluirId,
    required this.soloActivos,
  });

  final String titulo;
  final List<Almacen>? precargados;
  final String? excluirId;
  final bool soloActivos;

  @override
  State<_HojaAlmacenes> createState() => _HojaAlmacenesState();
}

class _HojaAlmacenesState extends State<_HojaAlmacenes> {
  final _servicio = InventarioService();

  List<Almacen>? _almacenes;
  String? _error;
  String _filtro = '';

  @override
  void initState() {
    super.initState();
    if (widget.precargados != null) {
      _almacenes = widget.precargados;
    } else {
      _cargar();
    }
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final acumulados = <Almacen>[];
      var pagina = 1;
      while (true) {
        final lote = await _servicio.almacenes(
          pagina: pagina,
          tamano: 100,
          soloActivos: widget.soloActivos ? true : null,
        );
        acumulados.addAll(lote.elementos);
        if (!lote.hayMasPaginas) break;
        pagina++;
      }
      if (!mounted) return;
      setState(() => _almacenes = acumulados);
    } on ApiException catch (e) {
      if (!mounted) return;
      // `causaDeError` y no `e.mensaje`: sin red, el mensaje crudo trae la URL
      // tecnica del servidor ("Destino: http://...") que el usuario no necesita.
      setState(
        () =>
            _error = causaDeError(e) ?? 'No se pudieron cargar los almacenes.',
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'No se pudieron cargar los almacenes.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final todos = (_almacenes ?? const <Almacen>[])
        .where((a) => a.id != widget.excluirId)
        .toList(growable: false);
    final texto = _filtro.toLowerCase();
    final visibles = texto.isEmpty
        ? todos
        : todos
              .where(
                (a) =>
                    a.nombre.toLowerCase().contains(texto) ||
                    (a.ubicacion ?? '').toLowerCase().contains(texto),
              )
              .toList(growable: false);

    return _MarcoHoja(
      titulo: widget.titulo,
      children: [
        if (todos.length > 8)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 4),
            child: TextField(
              decoration: _decoracionBusqueda('Buscar almacén'),
              onChanged: (v) => setState(() => _filtro = v.trim()),
            ),
          ),
        Expanded(child: _cuerpo(visibles, todos.isEmpty)),
      ],
    );
  }

  Widget _cuerpo(List<Almacen> visibles, bool sinAlmacenes) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _cargar,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: BorderSide(
                    color: AppColors.primary.withValues(alpha: 0.35),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }
    if (_almacenes == null) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }
    if (visibles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            sinAlmacenes
                ? 'No hay almacenes disponibles'
                : 'Sin resultados para "$_filtro"',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      itemCount: visibles.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        indent: 22,
        endIndent: 22,
        color: AppColors.grey.withValues(alpha: 0.15),
      ),
      itemBuilder: (contexto, indice) {
        final almacen = visibles[indice];
        final ubicacion = almacen.ubicacion ?? '';
        return _FilaOpcion(
          titulo: almacen.nombre,
          detalle: ubicacion.isEmpty ? null : ubicacion,
          aviso: almacen.activo ? null : 'Inactivo',
          onTap: () => Navigator.of(contexto).pop(almacen),
        );
      },
    );
  }
}

/// Fila de las hojas de seleccion: nombre, detalle en gris y, si aplica, un
/// aviso (descontinuado, inactivo) en color de advertencia. Sin iconos.
class _FilaOpcion extends StatelessWidget {
  const _FilaOpcion({
    required this.titulo,
    required this.onTap,
    this.detalle,
    this.aviso,
  });

  final String titulo;
  final String? detalle;
  final String? aviso;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              titulo,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: AppColors.black,
              ),
            ),
            if (detalle != null || aviso != null) ...[
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(
                  children: [
                    if (detalle != null) TextSpan(text: detalle),
                    if (detalle != null && aviso != null)
                      const TextSpan(text: '  ·  '),
                    if (aviso != null)
                      TextSpan(
                        text: aviso,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.warning,
                        ),
                      ),
                  ],
                ),
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Campo que abre un selector en vez de aceptar texto. Lo usan los formularios
/// de movimiento, ajuste y transferencia (HU62, HU64 y HU65).
class CampoSeleccion extends StatelessWidget {
  const CampoSeleccion({
    super.key,
    required this.icono,
    required this.marcador,
    required this.onTap,
    this.etiqueta,
    this.texto,
    this.detalle,
    this.resaltado = false,
  });

  /// Se conserva por compatibilidad con los formularios; ya no se dibuja.
  final IconData icono;

  /// Texto cuando aun no se ha elegido nada ("Elegir producto").
  final String marcador;

  /// Rotulo sobre el campo ("Producto"); tambien es lo que lee el lector de
  /// pantalla.
  final String? etiqueta;
  final String? texto;
  final String? detalle;
  final bool resaltado;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final vacio = texto == null;

    final campo = Semantics(
      button: true,
      label: etiqueta == null
          ? null
          : '$etiqueta: ${texto ?? 'sin elegir'}${detalle == null ? '' : ', $detalle'}',
      excludeSemantics: etiqueta != null,
      // Con `excludeSemantics` se descarta el nodo del InkWell: sin este onTap el
      // lector de pantalla veria un "boton" que no se puede activar.
      onTap: onTap,
      child: Material(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: resaltado
                    ? AppColors.primary
                    : AppColors.grey.withValues(alpha: 0.3),
                width: resaltado ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        texto ?? marcador,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: vacio
                              ? FontWeight.normal
                              : FontWeight.w500,
                          color: vacio
                              ? AppColors.textSecondary
                              : AppColors.black,
                        ),
                      ),
                      if (detalle != null && detalle!.isNotEmpty)
                        Text(
                          detalle!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: AppColors.grey,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (etiqueta == null) return campo;

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // La etiqueta ya va dentro de la semantica del campo: sin excluirla el
          // lector de pantalla la decia dos veces.
          ExcludeSemantics(
            child: Text(
              etiqueta!,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          campo,
        ],
      ),
    );
  }
}
