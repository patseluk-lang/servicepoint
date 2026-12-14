import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:servicepoint/features/auth/login_screen.dart';
import 'package:servicepoint/features/work_orders/work_order_details_screen.dart';

void main() {
  testWidgets('the login form asks for email and password before sending anything', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: LoginScreen())));

    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });

  test('the technician gets one next action per open status', () {
    expect(nextAction('ASSIGNED')?.action, 'accept');
    expect(nextAction('ACCEPTED')?.action, 'start');
    expect(nextAction('IN_PROGRESS')?.action, 'wait-parts');
    expect(nextAction('WAITING_FOR_PARTS')?.action, 'resume');
    expect(nextAction('COMPLETED'), isNull);
    expect(nextAction('NEW'), isNull);
  });
}
