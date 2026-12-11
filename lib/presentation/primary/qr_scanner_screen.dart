import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:smart_connect/domain/bluetooth/qr_pairing_payload.dart';
import 'package:smart_connect/state/ble_providers.dart';

class QrScannerScreen extends ConsumerStatefulWidget {
  const QrScannerScreen({super.key});

  @override
  ConsumerState<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends ConsumerState<QrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;
  String? _errorBanner;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;

      final parsed = QrPairingPayload.tryParse(raw);
      if (parsed == null) {
        if (mounted) {
          setState(() {
            _errorBanner = 'Unrecognized QR code. Scan the QR shown on Secondary.';
          });
        }
        continue;
      }

      _handled = true;
      await _controller.stop();
      await ref.read(bleConnectionProvider.notifier).authorizeQrPairing(parsed);
      if (mounted) {
        Navigator.of(context).pop(parsed);
      }
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0D14),
        title: const Text('Scan Secondary QR Code'),
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Camera error: ${error.errorCode.name}. Grant Camera permission in Settings to scan QR codes.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFFF5252), fontSize: 15),
                  ),
                ),
              );
            },
          ),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFF00E676), width: 3),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 36,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xE60A0D14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _errorBanner != null
                      ? const Color(0xFFFF5252)
                      : const Color(0xFF40C4FF),
                ),
              ),
              child: Text(
                _errorBanner ??
                    'Point your camera at the QR code shown on your Secondary vehicle display.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
