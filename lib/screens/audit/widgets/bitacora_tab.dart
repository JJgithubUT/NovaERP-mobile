import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/utils/formato.dart';
import '../../../core/widgets/lista_paginada.dart';
import '../../../models/auditoria.dart';
import '../../../services/auditoria_service.dart';
import '../detalle_evento.dart';
import 'accion_exportar_bitacora.dart';

/// HU21 - Consulta de bitacora de auditoria del tenant.
///
/// Vista estrictamente de solo lectura (la bitacora es append-only), de lo mas
/// reciente a lo mas antiguo, con filtros por usuario, fecha, tipo de operacion y
/// entidad afectada. Al tocar un evento se abre su detalle (HU20). La
/// exportacion a CSV o PDF con los mismos filtros es de HU24
/// (`AccionExportarBitacora`, en su propio archivo).
///
/// El filtro de tenant lo aplica el backend: no existe forma de ver otro.
class BitacoraTab extends StatefulWidget {
  const BitacoraTab({super.key});

  @override
  State<BitacoraTab> createState() => BitacoraTabState();
}

class BitacoraTabState extends State<BitacoraTab> {
  static const _errorConsulta =
      'No fue posible consultar la bitácora de auditoría.';

  static const _operaciones = {
    'LOGIN': 'Ingresos',
    'LOGIN_FAILED': 'Fallos de acceso',
    'INSERT': 'Altas',
    'UPDATE': 'Cambios',
    'DELETE': 'Bajas',
    'EXPORT': 'Exportaciones',
  };

  /// Entidades mas comunes, como sugerencia del filtro (se acepta cualquiera).
  static const _entidadesComunes = [
    'usuario',
    'rol',
    'rol_permiso',
    'usuario_rol',
    'sesion',
    'notificacion',
    'tenant_modulo',
    'log_auditoria',
  ];

  final _servicio = AuditoriaService();
  final _listaKey = GlobalKey<ListaPaginadaState<EventoAuditoria>>();

  /// La bitacora solo trae usuario_id; los nombres se resuelven aparte.
  Map<String, String> _nombres = const {};

  String? _usuarioId;
  String? _operacion;
  String? _entidad;
  DateTime? _desde;
  DateTime? _hasta;

  int get _filtrosAvanzados =>
      [_usuarioId, _entidad, _desde, _hasta].where((f) => f != null).length;

  @override
  void initState() {
    super.initState();
    _cargarNombres();
  }

  Future<void> _cargarNombres() async {
    final nombres = await _servicio.nombresDeUsuario();
    if (mounted) setState(() => _nombres = nombres);
  }

  /// Vuelve a pedir la primera pagina con los filtros vigentes.
  void recargar() => _listaKey.currentState?.recargar();

  String _nombreDe(String? usuarioId) {
    if (usuarioId == null) return 'Sistema';
    return _nombres[usuarioId] ?? 'Usuario ${usuarioId.substring(0, 6)}…';
  }

  void _elegirOperacion(String? operacion) {
    if (operacion == _operacion) return;
    setState(() => _operacion = operacion);
    recargar();
  }

  Future<void> _abrirFiltros() async {
    final resultado = await showModalBottomSheet<_Filtros>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaFiltros(
        inicial: _Filtros(
          usuarioId: _usuarioId,
          entidad: _entidad,
          desde: _desde,
          hasta: _hasta,
        ),
        nombres: _nombres,
        entidades: _entidadesComunes,
      ),
    );
    if (resultado == null || !mounted) return;
    setState(() {
      _usuarioId = resultado.usuarioId;
      _entidad = resultado.entidad;
      _desde = resultado.desde;
      _hasta = resultado.hasta;
    });
    recargar();
  }

  void _limpiarFiltros() {
    setState(() {
      _usuarioId = null;
      _operacion = null;
      _entidad = null;
      _desde = null;
      _hasta = null;
    });
    recargar();
  }

  @override
  Widget build(BuildContext context) {
    final hayFiltros = _filtrosAvanzados > 0 || _operacion != null;

    // Los filtros viven FUERA de la lista para no reconstruirlos en cada consulta.
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Row(
            children: [
              _BotonBarra(
                texto: 'Filtros',
                destacado: _filtrosAvanzados > 0,
                contador: _filtrosAvanzados,
                onTap: _abrirFiltros,
              ),
              if (hayFiltros) ...[
                const SizedBox(width: 4),
                TextButton(
                  onPressed: _limpiarFiltros,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('Limpiar'),
                ),
              ],
              const Spacer(),
              // La exportacion a CSV o PDF es de HU24: usa los mismos filtros. Al
              // terminar se recarga la lista para que aparezca el evento EXPORT
              // que el backend acaba de registrar.
              AccionExportarBitacora(
                usuarioId: _usuarioId,
                operacion: _operacion,
                entidad: _entidad,
                desde: _desde,
                hasta: _hasta,
                onExportada: recargar,
              ),
            ],
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: [
              _Pastilla(
                etiqueta: 'Todos',
                activa: _operacion == null,
                onTap: () => _elegirOperacion(null),
              ),
              for (final e in _operaciones.entries)
                _Pastilla(
                  etiqueta: e.value,
                  activa: _operacion == e.key,
                  onTap: () => _elegirOperacion(e.key),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListaPaginada<EventoAuditoria>(
            key: _listaKey,
            // Cada evento es una tarjeta con su propio margen: sin lineas.
            separador: false,
            padding: const EdgeInsets.only(top: 4),
            cargar: (pagina) => _servicio.bitacora(
              pagina: pagina,
              usuarioId: _usuarioId,
              operacion: _operacion,
              entidad: _entidad,
              desde: _desde,
              hasta: _hasta,
            ),
            mensajeError: _errorConsulta,
            mensajeVacio: hayFiltros
                ? 'No se encontraron eventos para los criterios seleccionados.'
                : 'Aún no hay eventos registrados.',
            iconoVacio: Icons.fact_check_outlined,
            itemBuilder: (contexto, evento) => _FilaEvento(
              evento: evento,
              nombre: _nombreDe(evento.usuarioId),
              onAbrir: () => abrirDetalleEvento(
                contexto,
                evento,
                nombreUsuario: evento.usuarioId == null
                    ? null
                    : _nombres[evento.usuarioId],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Filtros {
  const _Filtros({this.usuarioId, this.entidad, this.desde, this.hasta});

  final String? usuarioId;
  final String? entidad;
  final DateTime? desde;
  final DateTime? hasta;
}

/// Hoja inferior con los filtros avanzados: usuario, entidad y rango de fechas.
class _HojaFiltros extends StatefulWidget {
  const _HojaFiltros({
    required this.inicial,
    required this.nombres,
    required this.entidades,
  });

  final _Filtros inicial;
  final Map<String, String> nombres;
  final List<String> entidades;

  @override
  State<_HojaFiltros> createState() => _HojaFiltrosState();
}

class _HojaFiltrosState extends State<_HojaFiltros> {
  late String? _usuarioId = widget.inicial.usuarioId;
  late DateTime? _desde = widget.inicial.desde;
  late DateTime? _hasta = widget.inicial.hasta;
  late final _entidad = TextEditingController(text: widget.inicial.entidad);

  @override
  void dispose() {
    _entidad.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha({required bool esDesde}) async {
    final actual = esDesde ? _desde : _hasta;
    final elegida = await showDatePicker(
      context: context,
      initialDate: actual ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      // El calendario usa los mismos colores que el resto de la app.
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
            primary: AppColors.primary,
            onPrimary: AppColors.white,
            surface: AppColors.white,
            onSurface: AppColors.black,
          ),
        ),
        child: child!,
      ),
    );
    if (elegida == null) return;
    setState(() => esDesde ? _desde = elegida : _hasta = elegida);
  }

  static InputDecoration _decoracionCampo(String etiqueta, {String? pista}) {
    OutlineInputBorder borde(Color color, [double ancho = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: ancho),
        );
    return InputDecoration(
      labelText: etiqueta,
      hintText: pista,
      labelStyle: const TextStyle(fontSize: 14, color: AppColors.grey),
      floatingLabelStyle: const TextStyle(
        color: AppColors.primary,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: TextStyle(
        fontSize: 14,
        color: AppColors.grey.withValues(alpha: 0.8),
      ),
      filled: true,
      fillColor: AppColors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: borde(AppColors.grey.withValues(alpha: 0.35)),
      enabledBorder: borde(AppColors.grey.withValues(alpha: 0.35)),
      focusedBorder: borde(AppColors.primary, 1.5),
    );
  }

  String _fecha(DateTime? f) {
    if (f == null) return 'Cualquiera';
    String dd(int n) => n.toString().padLeft(2, '0');
    return '${dd(f.day)}/${dd(f.month)}/${f.year}';
  }

  @override
  Widget build(BuildContext context) {
    final rangoInvalido =
        _desde != null && _hasta != null && _desde!.isAfter(_hasta!);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.grey.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'BITÁCORA DE AUDITORÍA',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6,
                    color: AppColors.grey,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Filtros',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: AppColors.black,
                  ),
                ),
                const SizedBox(height: 18),
                Divider(
                  height: 1,
                  color: AppColors.grey.withValues(alpha: 0.15),
                ),
                const SizedBox(height: 20),
                DropdownButtonFormField<String?>(
                  initialValue: _usuarioId,
                  isExpanded: true,
                  decoration: _decoracionCampo('Usuario'),
                  borderRadius: BorderRadius.circular(12),
                  dropdownColor: AppColors.white,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Todos'),
                    ),
                    for (final e in widget.nombres.entries)
                      DropdownMenuItem<String?>(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _usuarioId = v),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _entidad,
                  // Reconstruye las sugerencias resaltadas al escribir.
                  onChanged: (_) => setState(() {}),
                  decoration: _decoracionCampo(
                    'Entidad afectada',
                    pista: 'usuario, rol, sesion…',
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in widget.entidades)
                      _Pastilla(
                        etiqueta: e,
                        activa: _entidad.text.trim() == e,
                        compacta: true,
                        onTap: () => setState(() => _entidad.text = e),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _CampoFecha(
                        etiqueta: 'Desde',
                        valor: _fecha(_desde),
                        elegida: _desde != null,
                        onTap: () => _elegirFecha(esDesde: true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _CampoFecha(
                        etiqueta: 'Hasta',
                        valor: _fecha(_hasta),
                        elegida: _hasta != null,
                        onTap: () => _elegirFecha(esDesde: false),
                      ),
                    ),
                  ],
                ),
                if (rangoInvalido)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'La fecha inicial no puede ser posterior a la final.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          minimumSize: const Size.fromHeight(50),
                          side: BorderSide(
                            color: AppColors.primary.withValues(alpha: 0.35),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: () =>
                            Navigator.of(context).pop(const _Filtros()),
                        child: const Text('Quitar filtros'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: rangoInvalido
                            ? null
                            : () => Navigator.of(context).pop(
                                _Filtros(
                                  usuarioId: _usuarioId,
                                  entidad: _entidad.text.trim().isEmpty
                                      ? null
                                      : _entidad.text.trim(),
                                  desde: _desde,
                                  hasta: _hasta,
                                ),
                              ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: AppColors.primary.withValues(
                            alpha: 0.4,
                          ),
                          disabledForegroundColor: Colors.white,
                          elevation: 0,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: const Text('Aplicar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opcion de filtro: blanca con borde fino; activa en guinda con texto blanco
/// (mismo estilo que el filtro de fechas de Reportes).
class _Pastilla extends StatelessWidget {
  const _Pastilla({
    required this.etiqueta,
    required this.activa,
    required this.onTap,
    this.compacta = false,
  });

  final String etiqueta;
  final bool activa;
  final VoidCallback onTap;

  /// Version mas pequena, para las sugerencias de la hoja de filtros.
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(compacta ? 8 : 10);

    final pastilla = Material(
      color: activa ? AppColors.primary : AppColors.white,
      borderRadius: radio,
      child: InkWell(
        onTap: onTap,
        borderRadius: radio,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(
            horizontal: compacta ? 10 : 14,
            vertical: compacta ? 6 : 0,
          ),
          alignment: compacta ? null : Alignment.center,
          decoration: BoxDecoration(
            borderRadius: radio,
            border: Border.all(
              color: activa
                  ? AppColors.primary
                  : AppColors.grey.withValues(alpha: 0.25),
            ),
          ),
          child: Text(
            etiqueta,
            style: TextStyle(
              fontSize: compacta ? 12 : 13,
              fontWeight: activa ? FontWeight.w700 : FontWeight.w500,
              color: activa ? AppColors.white : AppColors.black,
            ),
          ),
        ),
      ),
    );

    if (compacta) return pastilla;
    return Padding(padding: const EdgeInsets.only(right: 8), child: pastilla);
  }
}

/// Selector de fecha de la hoja de filtros, con aspecto de campo.
class _CampoFecha extends StatelessWidget {
  const _CampoFecha({
    required this.etiqueta,
    required this.valor,
    required this.elegida,
    required this.onTap,
  });

  final String etiqueta;
  final String valor;
  final bool elegida;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(12);

    return Material(
      color: AppColors.white,
      borderRadius: radio,
      child: InkWell(
        onTap: onTap,
        borderRadius: radio,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: radio,
            border: Border.all(
              color: elegida
                  ? AppColors.primary
                  : AppColors.grey.withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etiqueta,
                style: const TextStyle(fontSize: 11.5, color: AppColors.grey),
              ),
              const SizedBox(height: 2),
              Text(
                valor,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: elegida ? FontWeight.w600 : FontWeight.w400,
                  color: elegida ? AppColors.black : AppColors.grey,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Boton de la barra de herramientas: blanco con borde fino; con filtros
/// aplicados se destaca en guinda y muestra cuantos hay.
class _BotonBarra extends StatelessWidget {
  const _BotonBarra({
    required this.texto,
    this.onTap,
    this.destacado = false,
    this.contador = 0,
  });

  final String texto;

  /// Si es null, el toque lo maneja el widget padre (p. ej. el menu).
  final VoidCallback? onTap;
  final bool destacado;
  final int contador;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(10);
    final contenido = Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        borderRadius: radio,
        border: Border.all(
          color: destacado
              ? AppColors.primary
              : AppColors.grey.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            texto,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
          if (contador > 0) ...[
            const SizedBox(width: 8),
            Container(
              constraints: const BoxConstraints(minWidth: 20),
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$contador',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.white,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return Material(
      color: AppColors.white,
      borderRadius: radio,
      child: onTap == null
          ? contenido
          : InkWell(onTap: onTap, borderRadius: radio, child: contenido),
    );
  }
}

class _FilaEvento extends StatelessWidget {
  const _FilaEvento({
    required this.evento,
    required this.nombre,
    required this.onAbrir,
  });

  final EventoAuditoria evento;
  final String nombre;
  final VoidCallback onAbrir;

  @override
  Widget build(BuildContext context) {
    // El tipo de operacion se distingue por el color de la franja lateral.
    final (color, etiqueta) = switch (evento.operacion.toUpperCase()) {
      'INSERT' => (AppColors.success, 'Alta'),
      'UPDATE' => (AppColors.primary, 'Cambio'),
      'DELETE' => (AppColors.primaryLight, 'Baja'),
      'LOGIN' => (AppColors.grey, 'Ingreso'),
      'LOGIN_FAILED' => (AppColors.warning, 'Fallo de acceso'),
      'EXPORT' => (AppColors.primary, 'Exportación'),
      _ => (AppColors.grey, evento.operacion),
    };
    final radio = BorderRadius.circular(16);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      decoration: BoxDecoration(
        borderRadius: radio,
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: AppColors.white,
        borderRadius: radio,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onAbrir,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: etiqueta),
                              TextSpan(
                                text: '  ·  ${evento.entidad}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.grey,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.1,
                            color: AppColors.black,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nombre,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.black,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${Formato.fechaHora(evento.ocurridoEn)}'
                          '${evento.ipOrigen == null ? '' : ' · ${evento.ipOrigen}'}',
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: AppColors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.grey,
                    size: 22,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
