import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_colors.dart';
import '../../core/utils/formato.dart';
import '../../models/auditoria.dart';
import '../../providers/auth_provider.dart';

/// HU20 - Detalle de un evento de la bitacora.
///
/// El registro automatico lo hace el backend: cada CREATE, UPDATE o DELETE
/// genera un evento append-only, con los datos sensibles enmascarados como
/// `[REDACTED]`. La app lo muestra en solo lectura y sin ninguna accion de
/// edicion o baja. Unica excepcion: el campo `cuerpo` (cuerpo de una
/// notificacion) se OCULTA, porque el backend lo audita sin enmascarar y puede
/// incluir enlaces con tokens de activacion o de restablecimiento.
///
/// Muestra los 7 campos obligatorios del registro: marca de tiempo (UTC),
/// tenant, usuario, IP de origen, tipo de operacion, id de la entidad afectada y
/// el payload diferencial (valores antes y despues).
///
/// Contrato que usa BitacoraTab (HU21): la funcion `abrirDetalleEvento`.
/// [nombreUsuario] es el nombre resuelto del usuario, si se pudo obtener.
Future<void> abrirDetalleEvento(
  BuildContext context,
  EventoAuditoria evento, {
  String? nombreUsuario,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) =>
          _DetalleEvento(evento: evento, nombreUsuario: nombreUsuario),
    ),
  );
}

const _redactado = '[REDACTED]';

/// Campos que la app NUNCA muestra aunque el backend los envie: el cuerpo de una
/// notificacion se audita sin enmascarar y puede incluir enlaces con tokens de
/// activacion o de restablecimiento de contrasena.
const _camposOcultos = {'cuerpo'};
const _oculto = '[OCULTO EN LA APP]';

const _etiquetasOperacion = {
  'INSERT': 'Alta',
  'UPDATE': 'Cambio',
  'DELETE': 'Baja',
  'LOGIN': 'Ingreso',
  'LOGIN_FAILED': 'Fallo de acceso',
  'ACCOUNT_LOCKED': 'Bloqueo de cuenta',
  'EXPORT': 'Exportación',
};

class _DetalleEvento extends StatelessWidget {
  const _DetalleEvento({required this.evento, this.nombreUsuario});

  final EventoAuditoria evento;
  final String? nombreUsuario;

  /// "2026-11-09 10:48:36 UTC": la hora exacta del registro, sin conversion.
  static String _utc(DateTime? momento) {
    if (momento == null) return '—';
    final u = momento.toUtc();
    String dd(int n, [int ancho = 2]) => n.toString().padLeft(ancho, '0');
    return '${u.year}-${dd(u.month)}-${dd(u.day)} '
        '${dd(u.hour)}:${dd(u.minute)}:${dd(u.second)} UTC';
  }

  @override
  Widget build(BuildContext context) {
    final tenant = context.watch<AuthProvider>().contexto?.tenant;
    final operacion = evento.operacion.toUpperCase();

    final etiqueta = _etiquetasOperacion[operacion] ?? evento.operacion;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: ListView(
          padding: EdgeInsets.zero,
          children: [
            _Cabecera(
              operacion: etiqueta,
              entidad: evento.entidad,
              idEvento: '${evento.id}',
              onVolver: () => Navigator.of(context).maybePop(),
            ),
            Transform.translate(
              offset: const Offset(0, -44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Seccion(
                          titulo: 'Datos del registro',
                          hijos: [
                            _Fila(
                              titulo: 'Fecha y hora (UTC)',
                              valor: _utc(evento.ocurridoEn),
                              detalle:
                                  'En su zona: ${Formato.fechaHora(evento.ocurridoEn)}',
                            ),
                            _Fila(
                              titulo: 'Tenant',
                              valor: tenant?.razonSocial ?? '—',
                              detalle: tenant?.id,
                            ),
                            _Fila(
                              titulo: 'Usuario',
                              valor:
                                  nombreUsuario ??
                                  (evento.usuarioId == null
                                      ? 'Sistema'
                                      : 'Usuario'),
                              detalle: evento.usuarioId,
                            ),
                            _Fila(
                              titulo: 'IP de origen',
                              valor: evento.ipOrigen ?? '—',
                            ),
                            _Fila(
                              titulo: 'Tipo de operación',
                              valor: etiqueta,
                              detalle: evento.operacion,
                            ),
                            _Fila(
                              titulo: 'Entidad afectada',
                              valor: evento.entidad,
                              detalle: evento.entidadId,
                            ),
                            _Fila(
                              titulo: 'Criticidad',
                              valor: evento.criticidad,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _Payload(evento: evento),
                        const SizedBox(height: 16),
                        const _Aviso(
                          texto:
                              'Los registros de auditoría son de solo lectura: '
                              'se almacenan de forma secuencial y no pueden '
                              'editarse ni borrarse.',
                          color: AppColors.grey,
                        ),
                        SizedBox(height: MediaQuery.paddingOf(context).bottom),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Franja primaria: flecha de volver, operacion, entidad y numero de evento.
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.operacion,
    required this.entidad,
    required this.idEvento,
    required this.onVolver,
  });

  final String operacion;
  final String entidad;
  final String idEvento;
  final VoidCallback onVolver;

  @override
  Widget build(BuildContext context) {
    final arriba = MediaQuery.paddingOf(context).top;

    return Container(
      width: double.infinity,
      color: AppColors.primary,
      child: Stack(
        children: [
          const Positioned(top: -70, right: -70, child: _Anillo(size: 240)),
          const Positioned(top: -20, right: -20, child: _Anillo(size: 140)),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: EdgeInsets.fromLTRB(28, arriba + 64, 28, 84),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BITÁCORA · EVENTO #$idEvento',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.0,
                        color: AppColors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      entidad,
                      style: const TextStyle(
                        fontSize: 28,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: AppColors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.white.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Text(
                        operacion,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Flecha fija en la esquina superior izquierda.
          Positioned(
            top: arriba + 8,
            left: 8,
            child: IconButton(
              onPressed: onVolver,
              icon: const Icon(Icons.arrow_back_rounded),
              color: AppColors.white,
              tooltip: 'Volver',
            ),
          ),
        ],
      ),
    );
  }
}

/// Aviso con franja lateral del [color] indicado.
class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto, required this.color, this.margen});

  final String texto;
  final Color color;
  final EdgeInsets? margen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margen,
      decoration: BoxDecoration(
        color: color == AppColors.grey
            ? AppColors.white
            : color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color == AppColors.grey
              ? AppColors.grey.withValues(alpha: 0.18)
              : color.withValues(alpha: 0.30),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  texto,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: color == AppColors.grey
                        ? AppColors.grey
                        : AppColors.black,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Anillo blanco muy tenue para la cabecera (mismo detalle que el login).
class _Anillo extends StatelessWidget {
  const _Anillo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: AppColors.white.withValues(alpha: 0.10),
            width: 1.5,
          ),
        ),
      ),
    );
  }
}

/// Payload diferencial: que cambio. En un UPDATE solo se listan los campos que
/// difieren; en un alta o una baja, todos los valores registrados.
class _Payload extends StatelessWidget {
  const _Payload({required this.evento});

  final EventoAuditoria evento;

  static String _texto(Object? valor) {
    if (valor == null) return '—';
    if (valor is String) return valor;
    if (valor is Map || valor is List) return jsonEncode(valor);
    return valor.toString();
  }

  @override
  Widget build(BuildContext context) {
    final antes = evento.valoresAntes;
    final despues = evento.valoresDespues;

    final filas = <Widget>[];
    String titulo;

    if (antes != null && despues != null) {
      titulo = 'Cambios (antes → después)';
      final claves = {...antes.keys, ...despues.keys}.toList()..sort();
      for (final c in claves) {
        if (_texto(antes[c]) == _texto(despues[c])) continue;
        filas.add(
          _FilaValor(
            clave: c,
            antes: antes[c],
            despues: despues[c],
            cambio: true,
          ),
        );
      }
      if (filas.isEmpty) {
        filas.add(
          const _SinValores('Sin diferencias en los campos registrados.'),
        );
      }
    } else if (despues != null) {
      titulo = 'Valores registrados';
      for (final c in (despues.keys.toList()..sort())) {
        filas.add(_FilaValor(clave: c, despues: despues[c]));
      }
    } else if (antes != null) {
      titulo = 'Valores eliminados';
      for (final c in (antes.keys.toList()..sort())) {
        filas.add(_FilaValor(clave: c, antes: antes[c], soloAntes: true));
      }
    } else {
      titulo = 'Payload diferencial';
      filas.add(const _SinValores('Este evento no registra valores.'));
    }

    final enmascarados = evento.camposEnmascarados;
    final ocultos = {
      ...?antes?.keys,
      ...?despues?.keys,
    }.where(_camposOcultos.contains).toList()..sort();
    return _Seccion(
      titulo: titulo,
      hijos: [
        if (enmascarados.isNotEmpty || ocultos.isNotEmpty)
          _Aviso(
            margen: const EdgeInsets.fromLTRB(18, 4, 18, 8),
            color: AppColors.warning,
            texto: [
              if (enmascarados.isNotEmpty)
                'Los datos sensibles (${enmascarados.join(', ')}) se '
                    'guardan enmascarados como $_redactado.',
              if (ocultos.isNotEmpty)
                'La app oculta ${ocultos.join(', ')}: puede incluir '
                    'enlaces con tokens.',
            ].join('\n'),
          ),
        ...filas,
      ],
    );
  }
}

class _FilaValor extends StatelessWidget {
  const _FilaValor({
    required this.clave,
    this.antes,
    this.despues,
    this.soloAntes = false,
    this.cambio = false,
  });

  final String clave;
  final Object? antes;
  final Object? despues;
  final bool soloAntes;

  /// Campo que cambio en un UPDATE: se muestran SIEMPRE los dos valores, el
  /// anterior tachado y el nuevo. No se decide por nulidad porque un campo que
  /// pasa a NULL (se limpia un bloqueo, se consume un token) mostraria el valor
  /// viejo como si siguiera vigente.
  final bool cambio;

  @override
  Widget build(BuildContext context) {
    final mostrarAmbos = cambio && !soloAntes;
    if (_camposOcultos.contains(clave)) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              clave,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.grey,
              ),
            ),
            const SizedBox(height: 3),
            const _Valor(_oculto),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            clave,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.grey,
            ),
          ),
          const SizedBox(height: 3),
          if (mostrarAmbos) ...[
            _Valor(_Payload._texto(antes), tachado: true),
            const SizedBox(height: 2),
            _Valor(_Payload._texto(despues)),
          ] else
            _Valor(_Payload._texto(soloAntes ? antes : (despues ?? antes))),
        ],
      ),
    );
  }
}

class _Valor extends StatelessWidget {
  const _Valor(this.texto, {this.tachado = false});

  final String texto;
  final bool tachado;

  @override
  Widget build(BuildContext context) {
    final enmascarado = texto == _redactado || texto == _oculto;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            texto,
            style: TextStyle(
              fontSize: 13,
              fontFamily: 'monospace',
              color: enmascarado
                  ? AppColors.warning
                  : (tachado ? AppColors.grey : AppColors.black),
              decoration: tachado ? TextDecoration.lineThrough : null,
              fontWeight: enmascarado ? FontWeight.w700 : FontWeight.normal,
            ),
          ),
        ),
      ],
    );
  }
}

/// Tarjeta blanca con etiqueta de seccion y filas separadas por lineas finas.
class _Seccion extends StatelessWidget {
  const _Seccion({required this.titulo, required this.hijos});

  final String titulo;
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    final linea = Divider(
      height: 1,
      indent: 18,
      endIndent: 18,
      color: AppColors.grey.withValues(alpha: 0.15),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.black.withValues(alpha: 0.08),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Text(
              titulo.toUpperCase(),
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
                color: AppColors.grey,
              ),
            ),
          ),
          for (var i = 0; i < hijos.length; i++) ...[
            if (i > 0 && hijos[i] is! _Aviso && hijos[i - 1] is! _Aviso) linea,
            hijos[i],
          ],
        ],
      ),
    );
  }
}

/// Fila de dato: etiqueta, valor y un detalle tecnico opcional (ids, codigos).
class _Fila extends StatelessWidget {
  const _Fila({required this.titulo, required this.valor, this.detalle});

  final String titulo;
  final String valor;
  final String? detalle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: const TextStyle(fontSize: 12, color: AppColors.grey),
          ),
          const SizedBox(height: 3),
          Text(
            valor,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: AppColors.black,
            ),
          ),
          if (detalle != null) ...[
            const SizedBox(height: 2),
            Text(
              detalle!,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: AppColors.grey.withValues(alpha: 0.95),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Mensaje cuando el payload no tiene nada que mostrar.
class _SinValores extends StatelessWidget {
  const _SinValores(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: 13,
          height: 1.4,
          color: AppColors.grey,
        ),
      ),
    );
  }
}
