import 'package:integration_test/integration_test.dart';

import '../tool/local/debt_host_test.dart' as local;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  local.registerDebtCheck(android: true);
}
