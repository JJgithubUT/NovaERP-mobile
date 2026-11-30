/// HU66 - Exportacion del kardex a CSV (criterio 1 del issue: "exportable a
/// CSV") y etiquetas de documento de origen (criterio 4 de HU62).
///
/// Logica pura, sin Flutter: la pestana (`kardex_tab.dart`) solo pide los
/// datos, llama a [construirCsvKardex] y entrega el archivo con
/// `guardarArchivo`. El backend no exporta el kardex a CSV: el archivo se arma
/// aqui, en el dispositivo.
///
/// Formato del archivo:
///  - separador coma y saltos de linea CRLF (RFC 4180); un campo con coma,
///    comilla doble o salto de linea va entre comillas y las comillas se
///    duplican;
///  - primera fila = [encabezadoCsvKardex];
///  - fecha en hora LOCAL del dispositivo (`aaaa-mm-dd hh:mm`), igual que la
///    pantalla;
///  - numeros planos (punto decimal, sin separador de miles ni ceros de
///    relleno), calculados con `Decimal`: la cantidad lleva signo (negativa en
///    salidas); el saldo y el costo van vacios si no existen;
///  - los textos que empiezan con = + - @ (o tabulador o retorno) se anteponen
///    con una comilla simple: asi una hoja de calculo no los ejecuta como
///    formula (inyeccion de formulas: el nombre de un producto lo captura
///    cualquier usuario con permiso de alta);
///  - se entrega en UTF-8 CON marca de orden de bytes ([codificarCsvKardex]):
///    sin ella Excel lee mal los acentos.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../core/utils/decimal.dart';
import '../../../core/utils/formato.dart';
import '../../../models/inventario.dart';

const _columnaCosto = 'Costo unitario';

/// Columnas del CSV, en orden.
const encabezadoCsvKardex = <String>[
  'Fecha',
  'SKU',
  'Producto',
  'Almacén',
  'Tipo',
  'Cantidad',
  'Saldo',
  _columnaCosto,
  'Origen',
  'Referencia',
];

/// Documento de origen de un movimiento, tal como lo nombra la pantalla.
/// Un tipo desconocido se muestra tal cual llega (el backend no restringe el
/// catalogo de `referencia_tipo`).
String etiquetaOrigenKardex(String tipo) {
  const etiquetas = {
    'manual': 'Manual',
    'transferencia': 'Transferencia',
    'ajuste_inventario': 'Ajuste de inventario',
    'factura_venta': 'Factura de venta',
    'nota_credito': 'Nota de crédito',
    'recepcion_mercancia': 'Recepción de mercancía',
    'carga_inicial': 'Carga inicial',
  };
  return etiquetas[tipo] ?? tipo;
}

/// Los primeros 8 caracteres de la referencia (un UUID entero no cabe en una
/// fila del telefono; el CSV si lleva la referencia completa).
String referenciaCortaKardex(String referencia) =>
    referencia.length <= 8 ? referencia : referencia.substring(0, 8);

/// Arma el texto del CSV. [saldos] es el resultado de `calcularSaldos` (id de
/// movimiento -> saldo): una fila sin saldo deja la celda vacia en vez de
/// inventar un numero. Respeta el orden de [filas]. Cada registro, el ultimo
/// incluido, termina con CRLF.
///
/// Con [incluirCosto] en false se omite la columna "Costo unitario" completa
/// (encabezado y celdas): es informacion interna que solo ve quien puede ver
/// costos (ver `AuthProvider.veCostos`).
String construirCsvKardex(
  List<MovimientoKardex> filas,
  Map<int, Decimal> saldos, {
  bool incluirCosto = true,
}) {
  final salida = StringBuffer();
  void registro(List<String> celdas) {
    salida
      ..writeAll(celdas, ',')
      ..write('\r\n');
  }

  registro([
    for (final columna in encabezadoCsvKardex)
      if (incluirCosto || columna != _columnaCosto) _texto(columna),
  ]);
  for (final fila in filas) {
    final id = fila.movimientoId;
    final saldo = id == null ? null : saldos[id];
    final costo = Decimal.tryParse(fila.costoUnitario);
    final tipoOrigen = fila.referenciaTipo;
    registro([
      _texto(_fechaCsv(fila.ocurridoEn)),
      _texto(fila.sku),
      _texto(fila.producto),
      _texto(fila.almacen),
      _texto(Formato.tipoMovimiento(fila.tipo)),
      _numero(_plano(fila.cantidadConSigno)),
      _numero(saldo == null ? '' : _plano(saldo)),
      // El costo conserva al menos 2 decimales ("100.00") y hasta los 4 que
      // guarda el backend.
      if (incluirCosto) _numero(costo == null ? '' : _plano(costo, minimo: 2)),
      _texto(tipoOrigen == null ? '' : etiquetaOrigenKardex(tipoOrigen)),
      _texto(fila.referenciaId ?? ''),
    ]);
  }
  return salida.toString();
}

/// Bytes del archivo: UTF-8 con la marca de orden de bytes al inicio (EF BB
/// BF), para que Excel reconozca los acentos.
Uint8List codificarCsvKardex(String csv) =>
    Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)]);

/// Nombre del archivo exportado: `kardex-AAAAMMDD-HHMM.csv` en hora local.
String nombreArchivoKardex(DateTime ahora) {
  String dd(int n, [int ancho = 2]) => n.toString().padLeft(ancho, '0');
  final l = ahora.toLocal();
  return 'kardex-${dd(l.year, 4)}${dd(l.month)}${dd(l.day)}-'
      '${dd(l.hour)}${dd(l.minute)}.csv';
}

/// `aaaa-mm-dd hh:mm` en hora local, o vacio sin fecha.
String _fechaCsv(DateTime? fecha) {
  if (fecha == null) return '';
  String dd(int n, [int ancho = 2]) => n.toString().padLeft(ancho, '0');
  final l = fecha.toLocal();
  return '${dd(l.year, 4)}-${dd(l.month)}-${dd(l.day)} '
      '${dd(l.hour)}:${dd(l.minute)}';
}

/// Numero plano sin separador de miles ni ceros de relleno, conservando al
/// menos [minimo] decimales ("5.000" -> "5", "2.500" -> "2.5"; con minimo 2,
/// "100.0000" -> "100.00"). Pasa por `Decimal`: sin errores de redondeo.
String _plano(Decimal valor, {int minimo = 0}) {
  // 7 es la escala mas fina que entrega el backend (la valuacion).
  final texto = valor.toStringAsFixed(7);
  final piso = texto.indexOf('.') + 1 + minimo;
  var fin = texto.length;
  while (fin > piso && texto[fin - 1] == '0') {
    fin--;
  }
  final recortado = texto.substring(0, fin);
  return recortado.endsWith('.')
      ? recortado.substring(0, recortado.length - 1)
      : recortado;
}

/// Celda de texto: neutraliza las formulas y aplica el escape del CSV.
String _texto(String valor) {
  final seguro = valor.isNotEmpty && '=+-@\t\r'.contains(valor[0])
      ? "'$valor"
      : valor;
  return _escapar(seguro);
}

/// Celda numerica: un numero negativo empieza con "-" y no es una formula.
String _numero(String valor) => _escapar(valor);

String _escapar(String valor) {
  if (!valor.contains(RegExp('[",\r\n]'))) return valor;
  return '"${valor.replaceAll('"', '""')}"';
}
