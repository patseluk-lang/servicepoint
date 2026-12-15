import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../models/equipment.dart';
import 'equipment_screen.dart';

/// Scans the QR code on a unit of equipment and opens its history.
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _opened = false;
  String? _lastWrongCode;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_opened) {
      return;
    }
    for (final barcode in capture.barcodes) {
      final id = equipmentIdFromQr(barcode.rawValue);
      if (id != null) {
        _opened = true;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => EquipmentScreen(equipmentId: id)),
        );
        return;
      }
      // The camera reports the same code many times a second; tell about a wrong code once.
      if (barcode.rawValue != _lastWrongCode) {
        _lastWrongCode = barcode.rawValue;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('This is not a ServicePoint equipment code.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan equipment')),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'The app has no access to the camera. Allow it in the phone settings.'
                      : 'The camera could not be started.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Point the camera at the QR code on the equipment label'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
