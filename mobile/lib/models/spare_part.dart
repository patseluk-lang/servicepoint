class SparePart {
  const SparePart({
    required this.id,
    required this.name,
    required this.sku,
    required this.unit,
    required this.quantityOnHand,
    required this.isLow,
  });

  factory SparePart.fromJson(Map<String, dynamic> json) {
    return SparePart(
      id: json['id'] as String,
      name: json['name'] as String,
      sku: json['sku'] as String,
      unit: json['unit'] as String,
      quantityOnHand: (json['quantityOnHand'] as num).toDouble(),
      isLow: json['isLow'] as bool,
    );
  }

  final String id;
  final String name;
  final String sku;
  final String unit;
  final double quantityOnHand;
  final bool isLow;
}

/// Reads a quantity typed by the technician. Accepts a comma or a dot and at most 3 decimals.
/// Returns null when the text is not a positive quantity.
double? parseQuantity(String text) {
  final normalized = text.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(normalized)) {
    return null;
  }
  final value = double.parse(normalized);
  return value > 0 ? value : null;
}

String formatQuantity(double value) {
  final text = value.toStringAsFixed(3);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}
