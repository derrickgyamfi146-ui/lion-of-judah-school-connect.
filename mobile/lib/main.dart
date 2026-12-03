// ignore_for_file: deprecated_member_use

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'auth/auth_session_controller.dart';
import 'auth/firebase_identity_provider.dart';
import 'auth/secure_auth_repository.dart';
import 'auth/session_token_store.dart';
import 'data/attendance_repository.dart';
import 'data/authenticated_fee_invoice_refresher.dart';
import 'data/authenticated_roster_refresher.dart';
import 'data/fee_payment_sync_coordinator.dart';
import 'data/fee_repository.dart';
import 'data/school_cache_repository.dart';
import 'school/authenticated_school_app.dart';

const _navy = Color(0xFF142B4A);
const _gold = Color(0xFFD5A83A);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const apiAddress = String.fromEnvironment('SCHOOL_API_BASE_URL');
  final apiUri = Uri.tryParse(apiAddress.trim());

  if (apiAddress.trim().isEmpty ||
      apiUri == null ||
      apiUri.scheme != 'https' ||
      apiUri.host.isEmpty) {
    runApp(const SchoolSetupApp(
      message: 'The secure school server has not been connected yet.',
      detail: 'The app is ready to connect, but it needs the school API HTTPS '
          'address. We will not show a fake login or create sample school records.',
    ));
    return;
  }

  try {
    await Firebase.initializeApp();

    final identityProvider = FirebaseIdentityProviderSessionClient();
    final tokenStore = SecureSessionTokenStore(
      FlutterSecureKeyValueStorage(),
    );
    final api = createFirebaseSchoolApiClient(
      baseUri: apiUri,
      identityProvider: identityProvider,
    );
    final authRepository = SecureAuthRepository(
      identityProvider: identityProvider,
      tokenStore: tokenStore,
      schoolApi: api,
    );
    final session = AuthSessionController(authRepository);
    final cache = SchoolCacheRepository();
    final fees = FeeRepository();

    runApp(AuthenticatedSchoolApp(
      session: session,
      cache: cache,
      attendanceRepository: AttendanceRepository(),
      rosterRefresher: AuthenticatedRosterRefresher(
        session: session,
        api: api,
        cache: cache,
      ),
      feeInvoiceRefresher: AuthenticatedFeeInvoiceRefresher(
        session: session,
        api: api,
        repository: fees,
      ),
      feePaymentSyncCoordinator: FeePaymentSyncCoordinator(
        apiBaseUri: apiUri,
        accessTokenProvider: identityProvider.freshIdToken,
      ),
      guardianApi: api,
    ));
  } catch (_) {
    runApp(const SchoolSetupApp(
      message: 'The app could not start its secure services.',
      detail: 'Check that Firebase is configured for this Android app and that '
          'the school server address is correct. No local or demo account has been created.',
    ));
  }
}

class SchoolSetupApp extends StatelessWidget {
  const SchoolSetupApp({
    super.key,
    required this.message,
    required this.detail,
  });

  final String message;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lion of Judah School Connect',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _navy,
          primary: _navy,
          secondary: _gold,
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: _navy,
          foregroundColor: Colors.white,
        ),
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('Lion of Judah School Connect')),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.school_outlined, size: 64, color: _navy),
                    const SizedBox(height: 20),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    Text(detail, textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('What is already prepared',
                                style: TextStyle(fontWeight: FontWeight.bold)),
                            SizedBox(height: 10),
                            _SetupItem('Secure school sign-in integration'),
                            _SetupItem('Role-protected school workspace'),
                            _SetupItem('Offline attendance storage'),
                            _SetupItem('Student, results and fee API connections'),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Real student and parent records will only appear after '
                      'the school service is deployed and authorized accounts are created.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SetupItem extends StatelessWidget {
  const _SetupItem(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 7),
        child: Row(
          children: [
            const Icon(Icons.check_circle_outline, size: 18, color: _navy),
            const SizedBox(width: 9),
            Expanded(child: Text(label)),
          ],
        ),
      );
}
