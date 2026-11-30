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
    var saldoNegativo = false;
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
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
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
          TextButton(
            onPressed: _cargar,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
              textStyle: const TextStyle(fontWeight: FontWeight.w600),
            ),
            child: const Text('Reintentar'),
          ),
        ],
      );
    } else if (_fila == null) {
      contenido = const Text(
        'Sin existencias: este producto nunca ha tenido movimientos en este '
        'almacén.',
        style: TextStyle(
          fontSize: 13.5,
          height: 1.4,
          fontWeight: FontWeight.w500,
          color: AppColors.black,
        ),
      );
    } else {
      final fisico = _fila!.cantidadDec;
      final saldo = widget.cambio == null ? null : fisico + widget.cambio!;
      saldoNegativo = saldo?.esNegativo ?? false;
      contenido = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wrap: con letra grande las cifras bajan de linea en vez de cortarse.
          Wrap(
            spacing: 28,
            runSpacing: 10,
            children: [
              _Cifra(
                valor: Formato.cantidad(_fila!.cantidad),
                etiqueta: 'FÍSICO',
              ),
              _Cifra(
                valor: Formato.cantidad(_fila!.disponible),
                etiqueta: 'DISPONIBLE',
              ),
            ],
          ),
          if (saldo != null) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: AppColors.grey.withValues(alpha: 0.18)),
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Saldo resultante',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  Formato.cantidad(saldo.toString()),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: saldoNegativo ? AppColors.primary : AppColors.black,
                  ),
                ),
              ],
            ),
            if (saldoNegativo) ...[
              const SizedBox(height: 4),
              const Text(
                'La operación dejaría la existencia en negativo.',
                style: TextStyle(fontSize: 12, color: AppColors.primary),
              ),
            ],
          ],
        ],
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: saldoNegativo
              ? AppColors.primary.withValues(alpha: 0.35)
              : AppColors.grey.withValues(alpha: 0.22),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Franja: guinda si el saldo quedaria negativo; gris en otro caso.
            Container(
              width: 3,
              color: saldoNegativo
                  ? AppColors.primary
                  : AppColors.grey.withValues(alpha: 0.45),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.titulo.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    contenido,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cantidad grande con su etiqueta debajo.
class _Cifra extends StatelessWidget {
  const _Cifra({required this.valor, required this.etiqueta});

  final String valor;
  final String etiqueta;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          valor,
          style: const TextStyle(
            fontSize: 20,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: AppColors.black,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          etiqueta,
          style: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
