import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/permisos.dart';
import '../../../core/config/app_colors.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/descarga.dart';
import '../../../providers/auth_provider.dart';
import '../../../services/auditoria_service.dart';

/// HU24 - Exportacion de la bitacora de auditoria. Boton de la cabecera de la
/// bitacora (screens/audit/widgets/bitacora_tab.dart), junto a los filtros.
///
/// Menu con "Exportar a CSV" y "Exportar a PDF". Exporta con los MISMOS filtros
/// que la lista (los recibe como parametros) y entrega el archivo con
/// `guardarArchivo`. El menu muestra arriba, sin accion, un resumen de los
/// filtros que se aplicaran. Solo se muestra con el permiso
/// `core:bitacora:exportar`.
///
/// El backend agrega al archivo los metadatos (tenant, quien lo genero, fecha y
/// hora, filtros aplicados) y registra cada exportacion como un evento EXPORT en
/// la propia bitacora; por eso la app no agrega nada al archivo.
///
/// Error: "No fue posible exportar la bitácora de auditoría." Si el backend
/// rechaza la exportacion por exceder el tope de filas (400), se le suma su
/// detalle ("acote el rango de fechas u otros filtros").
///
/// Contrato que usa BitacoraTab: el nombre de la clase y sus parametros. El
/// ultimo ([onExportada]) es opcional.
class AccionExportarBitacora extends StatefulWidget {
  const AccionExportarBitacora({
    super.key,
    this.usuarioId,
    this.operacion,
    this.entidad,
    this.desde,
    this.hasta,
    this.onExportada,
  });

  /// Filtros vigentes de la bitacora.
  final String? usuarioId;
  final String? operacion;
  final String? entidad;
  final DateTime? desde;
  final DateTime? hasta;

  /// Se llama tras una exportacion correcta: el backend acaba de registrar el
  /// evento EXPORT y la bitacora debe volver a pedirse para mostrarlo.
  final VoidCallback? onExportada;

  @override
  State<AccionExportarBitacora> createState() => _AccionExportarBitacoraState();
}

class _AccionExportarBitacoraState extends State<AccionExportarBitacora> {
  static const _errorGeneral =
      'No fue posible exportar la bitácora de auditoría.';

  final _servicio = AuditoriaService();
  bool _exportando = false;

  /// Lo que se va a exportar, para que quien exporta no lo haga a ciegas.
  String get _resumenFiltros {
    String f(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    final partes = [
      if (widget.operacion != null) 'Operación: ${widget.operacion}',
      if (widget.usuarioId != null) 'Usuario filtrado',
      if (widget.entidad != null) 'Entidad: ${widget.entidad}',
      if (widget.desde != null) 'Desde: ${f(widget.desde!)}',
      if (widget.hasta != null) 'Hasta: ${f(widget.hasta!)}',
    ];
    return partes.isEmpty
        ? 'Sin filtros: toda la bitácora'
        : partes.join(' · ');
  }

  Future<void> _exportar(String formato) async {
    if (_exportando) return;
    setState(() => _exportando = true);
    final messenger = ScaffoldMessenger.of(context);
    void aviso(String texto, {bool exito = false, bool largo = false}) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          backgroundColor: exito ? AppColors.success : AppColors.primary,
          duration: Duration(seconds: largo ? 8 : 4),
          content: Text(texto, style: const TextStyle(color: Colors.white)),
        ),
      );
    }

    try {
      final archivo = await _servicio.exportarBitacora(
        formato: formato,
        usuarioId: widget.usuarioId,
        operacion: widget.operacion,
        entidad: widget.entidad,
        desde: widget.desde,
        hasta: widget.hasta,
      );
      await guardarArchivo(archivo);
      aviso('Bitácora exportada (${formato.toUpperCase()}).', exito: true);
      // Va despues del aviso (sale primero el mensaje) y de guardarArchivo (en
      // movil espera a la hoja de compartir): el evento EXPORT ya esta en la
      // base, asi que la lista lo trae en primer lugar.
      if (mounted) widget.onExportada?.call();
    } on ApiException catch (e) {
      // 403 (sin permiso) y 422 traen un mensaje especifico. El 400 (p. ej. el
      // tope de 20000 filas: "acote el rango de fechas u otros filtros")
      // conserva el texto fijado por el criterio y le suma el detalle del
      // backend, que es lo unico que le dice al usuario como resolverlo. Los
      // demas (red, 5xx), solo el texto fijado por el criterio.
      if (e.esPermisoDenegado || e.esReglaDeNegocio) {
        aviso(e.mensaje);
      } else if (e.statusCode == 400) {
        aviso('$_errorGeneral ${e.mensaje}', largo: true);
      } else {
        aviso(_errorGeneral);
      }
    } catch (_) {
      aviso(_errorGeneral);
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.puede(Permisos.bitacoraExportar)) return const SizedBox.shrink();

    if (_exportando) {
      // Mismo tamano que el boton para que la barra no salte.
      return const SizedBox(
        width: 96,
        height: 38,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: 'Exportar',
      onSelected: _exportar,
      color: AppColors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      offset: const Offset(0, 44),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 300),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'SE EXPORTARÁ',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.4,
                  color: AppColors.grey,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _resumenFiltros,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppColors.black,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(height: 1),
        const PopupMenuItem<String>(
          value: 'csv',
          child: Text('Exportar a CSV', style: TextStyle(fontSize: 14)),
        ),
        const PopupMenuItem<String>(
          value: 'pdf',
          child: Text('Exportar a PDF', style: TextStyle(fontSize: 14)),
        ),
      ],
      child: const _BotonExportar(),
    );
  }
}

/// Boton blanco con borde fino y texto guinda (mismo estilo que "Filtros").
class _BotonExportar extends StatelessWidget {
  const _BotonExportar();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.grey.withValues(alpha: 0.25)),
      ),
      child: const Text(
        'Exportar',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.primary,
        ),
      ),
    );
  }
}
