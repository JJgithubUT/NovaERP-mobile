import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// BASE de inventario: pastilla de filtro que comparten las consultas (stock,
/// kardex, valuacion, alertas y catalogo). Ya hecha: ninguna HU la edita.
///
/// Sin [valor] muestra el [marcador] ("Todos los productos") y al tocarla abre
/// el selector. Con [valor] pinta la eleccion y una "x" para quitar el filtro;
/// la pastilla y la "x" miden 40 dp de alto para poder tocarlas con el pulgar.
class ChipFiltro extends StatelessWidget {
  const ChipFiltro({
    super.key,
    required this.icono,
    required this.marcador,
    required this.onTap,
    this.valor,
    this.onLimpiar,
  });

  final IconData icono;

  /// Texto cuando no hay filtro.
  final String marcador;

  /// Texto de la eleccion actual; null = sin filtro.
  final String? valor;

  final VoidCallback? onTap;
  final VoidCallback? onLimpiar;

  @override
  Widget build(BuildContext context) {
    final activo = valor != null;
    final color = activo ? AppColors.primary : AppColors.black;

    return Material(
      color: activo ? AppColors.primary.withValues(alpha: 0.08) : Colors.white,
      shape: StadiumBorder(
        side: BorderSide(
          color: activo
              ? AppColors.primary.withValues(alpha: 0.5)
              : AppColors.grey.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40, maxWidth: 220),
              child: Padding(
                padding: EdgeInsets.only(left: 12, right: activo ? 4 : 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icono, size: 16, color: color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        valor ?? marcador,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: activo
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (activo && onLimpiar != null)
            Tooltip(
              message: 'Quitar filtro',
              child: InkResponse(
                radius: 20,
                onTap: onLimpiar,
                child: const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(Icons.close, size: 16, color: AppColors.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
