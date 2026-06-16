// Unit tests for pure app logic that doesn't require the native engine.
// (Engine behavior is covered by the native test suite and tool/ffi_smoke.dart.)
import 'package:flutter_test/flutter_test.dart';
import 'package:sounds_good/modules/playground/playground_page.dart';

void main() {
  group('bandFor — describes the range only, never an effect', () {
    test('delta', () => expect(bandFor(2), contains('Delta')));
    test('theta', () => expect(bandFor(6), contains('Theta')));
    test('alpha', () => expect(bandFor(10), contains('Alpha')));
    test('beta', () => expect(bandFor(20), contains('Beta')));
    test('gamma', () => expect(bandFor(40), contains('Gamma')));
    test('boundaries', () {
      expect(bandFor(4), contains('Theta')); // 4 is start of theta
      expect(bandFor(13), contains('Beta')); // 13 is start of beta
    });
  });
}
