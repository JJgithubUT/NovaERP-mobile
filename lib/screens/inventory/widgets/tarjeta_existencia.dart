import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';
import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../models/inventario.dart';
import '../../../services/inventario_service.dart';

/// BASE de inventario: tarjeta con la existencia de un producto en un almacen,
/// para los formularios que mueven stock (HU62 movimiento, HU64 ajuste y HU65
/// transferencia). Ya hecha: ninguna HU la edita.
///
/// Consulta `InventarioService.existenciaEn` cada vez que cambia el producto o
/// el almacen y muestra la existencia fisica y la disponible. Si se le da un
/// [cambio] (positivo = entra stock, negativo = sale), tambien muestra el
/// saldo que quedaria. [alCargar] devuelve la fila al formulario (null = ese
/// par nunca ha tenido movimientos, o la consulta fallo) para que valide la
/// cantidad antes de enviarla.
///
/// Sin permiso de stock (`inventario:stock:leer`) la consulta responde 403: la
/// tarjeta lo trata como "no disponible" y no estorba al formulario.
class TarjetaExistencia extends StatefulWidget {
  const TarjetaExistencia({
    super.key,
    required this.productoId,
    required this.almacenId,
    this.titulo = 'Existencia en el almacén',
    this.cambio,
    this.alCargar,
  });

  final String? productoId;
  final String? almacenId;

  /// Rotulo de la tarjeta ("Existencia en el almacén de origen").
  final String titulo;

  /// Efecto de la operacion sobre la existencia fisica (+ entra, - sale).
  final Decimal? cambio;

  /// Se llama con la fila cargada, o null si no hay fila o fallo la consulta.
  final ValueChanged<StockDisponible?>? alCargar;

  @override
  State<TarjetaExistencia> createState() => _TarjetaExistenciaState();
}

class _TarjetaExistenciaState extends State<TarjetaExistencia> {
  final _servicio = InventarioService();

  bool _cargando = false;
  bool _fallo = false;
  StockDisponible? _fila;

  // Sube con cada consulta: una respuesta vieja (otro producto u otro almacen)
  // se descarta.
  int _consulta = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(TarjetaExistencia anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.productoId != widget.productoId ||
        anterior.almacenId != widget.almacenId) {
      _cargar();
    }
  }

  Future<void> _cargar() async {
    final productoId = widget.productoId;
    final almacenId = widget.almacenId;
    final consulta = ++_consulta;

    if (productoId == null || almacenId == null) {
      setState(() {
        _cargando = false;
        _fallo = false;
        _fila = null;
      });
      return;
    }

    setState(() {
      _cargando = true;
      _fallo = false;
      _fila = null;
    });

    StockDisponible? fila;
    var fallo = false;
    try {
      fila = await _servicio.existenciaEn(
        productoId: productoId,
        almacenId: almacenId,
      );
    } catch (_) {
      fallo = true;
    }
    if (!mounted || consulta != _consulta) return;
    setState(() {
      _cargando = false;
      _fallo = fallo;
      _fila = fila;
    });
    widget.alCargar?.call(fila);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.productoId == null || widget.almacenId == null) {
      return const SizedBox.shrink();
    }

    final Widget contenido;
    if (_cargando) {
      contenido = const Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
          SizedBox(width: 10),
          // Expanded: con la letra al 200 % el texto no cabe en una linea.
          Expanded(
            child: Text(
              'Consultando existencia…',
              style: TextStyle(fontSize: 13),
            ),
          ),
        ],
      );
    } else if (_fallo) {
      contenido = Row(
        children: [
          const Expanded(
            child: Text(
              'No se pudo consultar la existencia.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ),
          TextButton(onPressed: _cargar, child: const Text('Reintentar')),
        ],
      );
    } else {
      final fisico = _fila?.cantidadDec ?? Decimal.cero;
      final saldo = widget.cambio == null ? null : fisico + widget.cambio!;
      contenido = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _fila == null
                ? 'Sin existencias: este producto nunca ha tenido movimientos '
                      'en este almacén.'
                : 'Físico ${Formato.cantidad(_fila!.cantidad)} · '
                      'Disponible ${Formato.cantidad(_fila!.disponible)}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.black,
            ),
          ),
          if (saldo != null) ...[
            const SizedBox(height: 4),
            Text(
              'Saldo resultante: ${Formato.cantidad(saldo.toString())}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: saldo.esNegativo
                    ? AppColors.primary
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ],
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        // 0.06 y no 0.1: con el tinte mas fuerte el texto secundario sobre este
        // fondo queda justo por debajo de 4.5:1.
        color: AppColors.grey.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.titulo,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          contenido,
        ],
      ),
    );
  }
}
