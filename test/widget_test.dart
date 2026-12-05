import 'package:flutter_test/flutter_test.dart';
import 'package:hotspotdrop/core/config.dart';

void main() {
  test('pairing code derives a stable HMAC key and signatures verify', () {
    final keyA = HdConfig.keyFromPairingCode('HD-7K2P-9QX4');
    final keyB = HdConfig.keyFromPairingCode('hd 7k2p 9qx4');
    expect(keyA, keyB, reason: 'code normalisation must make both devices agree');
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final sig = HdConfig.signatureFor(keyA, ts, '/link');
    expect(HdConfig.verify(keyB, sig, ts, '/link'), isTrue);
    final wrong = HdConfig.keyFromPairingCode('HD-XXXX-YYYY');
    expect(HdConfig.verify(wrong, sig, ts, '/link'), isFalse);
  });
}
