import 'package:flutter/material.dart';

import '../../core/api_exception.dart';

/// Turns an API error of a work order action into text for the technician.
String describeActionError(ApiException e) {
  switch (e.code) {
    case 'VERSION_CONFLICT':
      return 'Someone else changed this work order. The latest version is shown, please check it and try again.';
    case 'WORK_ORDER_CLOSED':
      return 'This work order is already closed.';
    case 'INSUFFICIENT_STOCK':
      final items = (e.details['items'] as List<dynamic>? ?? const [])
          .map((i) => i as Map<String, dynamic>)
          .map((i) => '${i['sku']}: needed ${i['requested']}, in stock ${i['onHand']}')
          .join('\n');
      return 'Not enough spare parts in stock:\n$items';
    default:
      return e.message;
  }
}

void showActionError(BuildContext context, ApiException e) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(describeActionError(e)), duration: const Duration(seconds: 6)),
  );
}
