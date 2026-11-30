import 'package:flutter/material.dart';

import '../../../core/config/app_colors.dart';

/// BASE de inventario: pastilla de filtro que comparten las consultas (stock,
/// kardex, valuacion, alertas y catalogo). Ya hecha: ninguna HU la edita.
///
/// Sin [valor] muestra el [marcador] ("Todos los productos") y al tocarla abre
/// el selector. Con [valor] pinta la eleccion y una "x" para quitar el filtro;
/// la pastilla y la "x" miden 40 dp de alto para poder tocarlas con el pulgar.
///
/// Estilo: mismo que las opciones de filtro del resto de la app (blanca con
/// borde fino; activa en guinda con texto blanco). Sin icono a la izquierda:
/// solo una flecha discreta que indica que abre un selector.
class ChipFiltro extends StatelessWidget {
  const ChipFiltro({
    super.key,
    required this.icono,
    required this.marcador,
    required this.onTap,
    this.valor,
    this.onLimpiar,
  });

  /// Se conserva por compatibilidad con quienes la usan; ya no se dibuja.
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
    final colorTexto = activo ? AppColors.white : AppColors.black;
    final radio = BorderRadius.circular(10);
    final conX = activo && onLimpiar != null;

    return Material(
      color: activo ? AppColors.primary : AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radio,
        side: BorderSide(
          color: activo
              ? AppColors.primary
              : AppColors.grey.withValues(alpha: 0.35),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40, maxWidth: 220),
              child: Padding(
                padding: EdgeInsets.only(left: 14, right: conX ? 2 : 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        valor ?? marcador,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: activo
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: colorTexto,
                        ),
                      ),
                    ),
                    if (!conX) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 18,
                        color: activo
                            ? AppColors.white.withValues(alpha: 0.85)
                            : AppColors.grey,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (conX)
            Tooltip(
              message: 'Quitar filtro',
              child: InkResponse(
                radius: 20,
                onTap: onLimpiar,
                child: SizedBox(
                  width: 36,
                  height: 40,
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: AppColors.white.withValues(alpha: 0.9),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
