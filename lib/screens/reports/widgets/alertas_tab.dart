import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/utils/formato.dart';
import '../../../core/widgets/lista_paginada.dart';
import '../../../models/auditoria.dart';
import '../../../services/auditoria_service.dart';
import '../../audit/detalle_evento.dart';

/// HU25 - Notificaciones automaticas de eventos criticos de seguridad.
///
/// El envio de las notificaciones (correo a los administradores del tenant) es
/// un proceso AUTOMATICO del backend: la app no lo dispara, no lo configura, no
/// ofrece interruptores para desactivarlo y el backend no expone un endpoint para
/// consultar su estado de entrega. Lo que SI puede mostrar con la API actual son
/// los eventos de seguridad de la bitacora que lo originan o lo acompanan, de
/// solo lectura:
///   - `ACCOUNT_LOCKED` (criticidad ALTA): cuenta bloqueada por intentos
///     fallidos. Es el evento que dispara el aviso por correo.
///   - `LOGIN_FAILED`: intento de acceso fallido (contexto; no notifica).
///
/// Al tocar una alerta se abre su detalle en la bitacora (HU20): ese es el
/// "enlace a auditoria". La lista no muestra los valores del evento. El detalle
/// oculta el campo `cuerpo` (puede traer enlaces con tokens) SOLO con la
/// correccion de HU20 del Sprint 8 aplicada (paquete CORRECCION-HU20): debe
/// estar en `main` antes que esta pestana.
///
/// Contrato que usa ReportesScreen: la clase `AlertasTab` (sin parametros).
/// [AlertasTabState.recargar] queda publico para refrescar desde fuera.
class AlertasTab extends StatefulWidget {
  const AlertasTab({super.key});

  @override
  State<AlertasTab> createState() => AlertasTabState();
}

class AlertasTabState extends State<AlertasTab> {
  static const _errorConsulta =
      'No fue posible consultar las alertas de seguridad.';

  /// Eventos que se consultan, por el filtro `operacion` de la bitacora (el
  /// backend no filtra por criticidad).
  static const _tipos = {
    'ACCOUNT_LOCKED': 'Bloqueos de cuenta',
    'LOGIN_FAILED': 'Intentos fallidos',
  };

  final _servicio = AuditoriaService();
  final _listaKey = GlobalKey<ListaPaginadaState<EventoAuditoria>>();

  /// La bitacora solo trae usuario_id; los nombres se resuelven aparte.
  Map<String, String> _nombres = const {};

  /// Lectura del directorio en curso (null = ninguna).
  Future<void>? _lecturaNombres;

  String _operacion = 'ACCOUNT_LOCKED';

  @override
  void initState() {
    super.initState();
    _cargarNombres();
  }

  /// Lee el directorio de usuarios (una sola lectura a la vez) y FUSIONA el
  /// resultado con lo ya resuelto: una lectura interrumpida (red, timeout)
  /// devuelve solo lo leido hasta ahi y no debe borrar nombres que ya se conocian.
  Future<void> _cargarNombres() => _lecturaNombres ??= _leerNombres();

  Future<void> _leerNombres() async {
    try {
      final nombres = await _servicio.nombresDeUsuario();
      if (mounted) setState(() => _nombres = {..._nombres, ...nombres});
    } finally {
      _lecturaNombres = null;
    }
  }

  bool _faltanNombres(List<EventoAuditoria> eventos) => eventos.any(
    (e) => e.usuarioId != null && !_nombres.containsKey(e.usuarioId),
  );

  /// Completa los nombres que faltan en [eventos] (directorio leido a medias, o
  /// usuario creado despues de abrir la pestana). Si ya hay una lectura en curso
  /// (la de initState) se ESPERA a que termine en vez de descartar la peticion, y
  /// solo se relee si despues de ella siguen faltando nombres: como mucho una
  /// lectura extra por carga de la primera pagina, y sin bucles aunque el
  /// directorio no se pueda leer (403).
  Future<void> _completarNombres(List<EventoAuditoria> eventos) async {
    try {
      final enCurso = _lecturaNombres;
      if (enCurso != null) {
        await enCurso;
        if (!mounted || !_faltanNombres(eventos)) return;
      }
      await _cargarNombres();
    } catch (_) {
      // Sin nombres la lista sigue funcionando: muestra el id abreviado.
    }
  }

  /// Vuelve a pedir la primera pagina.
  void recargar() => _listaKey.currentState?.recargar();

  void _elegirTipo(String operacion) {
    if (operacion == _operacion) return;
    setState(() => _operacion = operacion);
    recargar();
  }

  String _nombreDe(String? usuarioId) {
    if (usuarioId == null) return 'Cuenta desconocida';
    return _nombres[usuarioId] ?? 'Usuario ${usuarioId.substring(0, 6)}…';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.grey.withValues(alpha: 0.18)),
          ),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 3, color: AppColors.primary),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Avisos automáticos por correo',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.black,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Cuando una cuenta se bloquea por intentos fallidos, el '
                          'sistema avisa por correo a los administradores de la '
                          'organización. Los avisos son automáticos y no se pueden '
                          'desactivar. Aquí se muestran los eventos de seguridad; la '
                          'app no muestra el estado de entrega de los correos.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: AppColors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: [
              for (final e in _tipos.entries)
                _Pastilla(
                  etiqueta: e.value,
                  activa: _operacion == e.key,
                  onTap: () => _elegirTipo(e.key),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListaPaginada<EventoAuditoria>(
            key: _listaKey,
            cargar: (pagina) async {
              final lote = await _servicio.bitacora(
                pagina: pagina,
                operacion: _operacion,
              );
              // Pagina 1 = carga inicial, cambio de pastilla, deslizar para
              // actualizar y "Reintentar". Si alguna fila trae un usuario sin
              // nombre se completa el directorio. Al paginar (pagina > 1) no se
              // vuelve a pedir.
              if (mounted && pagina == 1 && _faltanNombres(lote.elementos)) {
                _completarNombres(lote.elementos);
              }
              return lote;
            },
            mensajeError: _errorConsulta,
            mensajeVacio: _operacion == 'ACCOUNT_LOCKED'
                ? 'No hay cuentas bloqueadas registradas.'
                : 'No hay intentos fallidos registrados.',
            iconoVacio: Icons.shield_outlined,
            itemBuilder: (contexto, evento) => _FilaAlerta(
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

/// Opcion del filtro: blanca con borde fino; activa en guinda con texto blanco
/// (mismo estilo que el filtro de fechas de Actividad).
class _Pastilla extends StatelessWidget {
  const _Pastilla({
    required this.etiqueta,
    required this.activa,
    required this.onTap,
  });

  final String etiqueta;
  final bool activa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(10);

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: activa ? AppColors.primary : AppColors.white,
        borderRadius: radio,
        child: InkWell(
          onTap: onTap,
          borderRadius: radio,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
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
                fontSize: 13,
                fontWeight: activa ? FontWeight.w700 : FontWeight.w500,
                color: activa ? AppColors.white : AppColors.black,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilaAlerta extends StatelessWidget {
  const _FilaAlerta({
    required this.evento,
    required this.nombre,
    required this.onAbrir,
  });

  final EventoAuditoria evento;
  final String nombre;
  final VoidCallback onAbrir;

  @override
  Widget build(BuildContext context) {
    final bloqueo = evento.operacion.toUpperCase() == 'ACCOUNT_LOCKED';
    final critica = evento.criticidad.toUpperCase() == 'ALTA';
    final color = bloqueo ? AppColors.primaryLight : AppColors.warning;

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
                // Franja de color: guinda para bloqueos, warning para intentos.
                Container(width: 4, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                bloqueo
                                    ? 'Cuenta bloqueada'
                                    : 'Intento fallido',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.1,
                                  color: AppColors.black,
                                ),
                              ),
                            ),
                            if (critica) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryLight.withValues(
                                    alpha: 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'ALTA',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: AppColors.primaryLight,
                                  ),
                                ),
                              ),
                            ],
                          ],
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
