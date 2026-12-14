import 'package:flutter_test/flutter_test.dart';
import 'package:servicepoint/core/api_exception.dart';
import 'package:servicepoint/features/work_orders/action_errors.dart';
import 'package:servicepoint/features/work_orders/work_order_details_screen.dart';
import 'package:servicepoint/features/work_orders/work_report_screen.dart';
import 'package:servicepoint/models/spare_part.dart';

void main() {
  group('parseQuantity', () {
    test('accepts a dot or a comma and up to 3 decimals', () {
      expect(parseQuantity('2'), 2);
      expect(parseQuantity('1.5'), 1.5);
      expect(parseQuantity(' 0,125 '), 0.125);
    });

    test('rejects zero, negatives, text and more than 3 decimals', () {
      expect(parseQuantity('0'), isNull);
      expect(parseQuantity('-1'), isNull);
      expect(parseQuantity('two'), isNull);
      expect(parseQuantity('1.2345'), isNull);
      expect(parseQuantity(''), isNull);
    });
  });

  test('formatQuantity drops trailing zeros', () {
    expect(formatQuantity(2), '2');
    expect(formatQuantity(1.5), '1.5');
    expect(formatQuantity(12.345), '12.345');
  });

  test('parseLaborMinutes accepts whole minutes from 1 to one week', () {
    expect(parseLaborMinutes('45'), 45);
    expect(parseLaborMinutes('0'), isNull);
    expect(parseLaborMinutes('10081'), isNull);
    expect(parseLaborMinutes('1.5'), isNull);
  });

  test('diagnostics and parts are available only while the work is going on', () {
    expect(canRecordWork('IN_PROGRESS'), isTrue);
    expect(canRecordWork('WAITING_FOR_PARTS'), isTrue);
    expect(canRecordWork('ACCEPTED'), isFalse);
    expect(canRecordWork('COMPLETED'), isFalse);
  });

  test('a stock shortage lists every missing part', () {
    const error = ApiException(
      statusCode: 409,
      code: 'INSUFFICIENT_STOCK',
      message: 'Not enough spare parts in stock',
      details: {
        'items': [
          {'sku': 'GSK-700', 'requested': 2, 'onHand': 1},
          {'sku': 'HTR-500', 'requested': 1, 'onHand': 0},
        ],
      },
    );

    final text = describeActionError(error);

    expect(text, contains('GSK-700: needed 2, in stock 1'));
    expect(text, contains('HTR-500: needed 1, in stock 0'));
  });
}
