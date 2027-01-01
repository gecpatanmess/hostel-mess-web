import 'package:flutter_test/flutter_test.dart';
import 'package:hostelmessmanagment/update_service.dart';

void main() {
  group('AppUpdateService.isUpdateAvailable', () {
    test('Returns false when installed version matches latest version', () {
      expect(AppUpdateService.isUpdateAvailable('2.0.12', '2.0.12'), isFalse);
      expect(AppUpdateService.isUpdateAvailable('2.0.12+139', '2.0.12'), isFalse);
      expect(AppUpdateService.isUpdateAvailable('2.0.12', 'v2.0.12'), isFalse);
    });

    test('Returns true only when latest version is strictly newer', () {
      expect(AppUpdateService.isUpdateAvailable('2.0.8', '2.0.12'), isTrue);
      expect(AppUpdateService.isUpdateAvailable('2.0.11', '2.0.12'), isTrue);
      expect(AppUpdateService.isUpdateAvailable('2.1.0', '2.0.12'), isFalse);
      expect(AppUpdateService.isUpdateAvailable('2.0.13', '2.0.12'), isFalse);
    });
  });
}
