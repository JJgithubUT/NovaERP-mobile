import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// Selector de rango de fechas compartido por los reportes.
///
/// Ofrece atajos (hoy, 7 dias, 30 dias) porque son el 90 % de las consultas
/// desde el telefono, y un rango a medida para el resto.
class FiltroFechas extends StatelessWidget {
  const FiltroFechas({
    super.key,
    required this.desde,
    required this.hasta,
    required this.onCambio,
  });

  final DateTime? desde;
  final DateTime? hasta;
  final void Function(DateTime? desde, DateTime? hasta) onCambio;

  bool get _hayFiltro => desde != null || hasta != null;

  String get _etiqueta {
    if (!_hayFiltro) return 'Todo el periodo';
    String dd(DateTime f) =>
        '${f.day.toString().padLeft(2, '0')}/${f.month.toString().padLeft(2, '0')}';
    if (desde != null && hasta != null) return '${dd(desde!)} – ${dd(hasta!)}';
    if (desde != null) return 'Desde ${dd(desde!)}';
    return 'Hasta ${dd(hasta!)}';
  }

  /// Primer dia de una ventana de [dias] dias que termina hoy ([hoy] incluido).
  ///
  /// Aritmetica de CALENDARIO, no de duracion: restar `Duration(days: n)` resta
  /// n x 24 h exactas y, si la ventana cruza el cambio de hora de primavera, cae
  /// a las 23:00 del dia anterior (un dia de mas en el reporte y en la etiqueta).
  @visibleForTesting
  static DateTime inicioUltimosDias(DateTime hoy, int dias) =>
      DateTime(hoy.year, hoy.month, hoy.day - (dias - 1));

  void _ultimosDias(int dias) {
    final hoy = DateTime.now();
    onCambio(inicioUltimosDias(hoy, dias), hoy);
  }

  Future<void> _rangoAMedida(BuildContext context) async {
    final hoy = DateTime.now();
    final rango = await showDateRangePicker(
      context: context,
      firstDate: DateTime(hoy.year - 5),
      lastDate: hoy,
      initialDateRange: desde != null && hasta != null
          ? DateTimeRange(start: desde!, end: hasta!)
          : null,
      helpText: 'Periodo del reporte',
      saveText: 'Aplicar',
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
    if (rango != null) onCambio(rango.start, rango.end);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          _Pastilla(
            etiqueta: 'Todo',
            activa: !_hayFiltro,
            onTap: () => onCambio(null, null),
          ),
          _Pastilla(
            etiqueta: 'Hoy',
            activa: false,
            onTap: () => _ultimosDias(1),
          ),
          _Pastilla(
            etiqueta: '7 días',
            activa: false,
            onTap: () => _ultimosDias(7),
          ),
          _Pastilla(
            etiqueta: '30 días',
            activa: false,
            onTap: () => _ultimosDias(30),
          ),
          _Pastilla(
            etiqueta: _hayFiltro ? _etiqueta : 'Personalizado',
            activa: _hayFiltro,
            icono: Icons.date_range_rounded,
            onTap: () => _rangoAMedida(context),
          ),
        ],
      ),
    );
  }
}

/// Opcion del filtro: blanca con borde fino; activa en guinda con texto blanco.
class _Pastilla extends StatelessWidget {
  const _Pastilla({
    required this.etiqueta,
    required this.activa,
    required this.onTap,
    this.icono,
  });

  final String etiqueta;
  final bool activa;
  final VoidCallback onTap;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    final colorTexto = activa ? AppColors.white : AppColors.black;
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
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icono != null) ...[
                  Icon(
                    icono,
                    size: 15,
                    color: activa ? AppColors.white : AppColors.grey,
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  etiqueta,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: activa ? FontWeight.w700 : FontWeight.w500,
                    color: colorTexto,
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
