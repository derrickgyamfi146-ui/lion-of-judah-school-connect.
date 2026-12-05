// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/auth_session_controller.dart';
import 'auth/secure_auth_repository.dart';
import 'auth/session_token_store.dart';
import 'auth/supabase_identity_provider.dart';
import 'data/attendance_repository.dart';
import 'data/attendance_sync_coordinator.dart';
import 'data/authenticated_fee_invoice_refresher.dart';
import 'data/authenticated_roster_refresher.dart';
import 'data/fee_payment_sync_coordinator.dart';
import 'data/encrypted_student_registration_draft_repository.dart';
import 'data/local_database.dart';
import 'data/fee_repository.dart';
import 'data/school_cache_repository.dart';
import 'school/authenticated_school_app.dart';
import 'school/office_setup_screen.dart';
import 'school/school_role_welcome_screen.dart';

const _supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://iofpbswuowyujmgwxvds.supabase.co',
);
const _supabasePublishableKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
  defaultValue: 'sb_publishable_Xb_qxeGurBVRWCkc9vlQHg_PNHVY73O',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const apiAddress = String.fromEnvironment('SCHOOL_API_BASE_URL');
  final apiUri = Uri.tryParse(apiAddress.trim());

  if (apiAddress.trim().isEmpty ||
      apiUri == null ||
      apiUri.scheme != 'https' ||
      apiUri.host.isEmpty) {
    runApp(const SchoolSetupApp(
      message: 'The shared school service is not connected yet.',
      detail: 'Supabase identity is configured, but the trusted school API '
          'must be deployed before school accounts and records can be used.',
    ));
    return;
  }

  try {
    await Supabase.initialize(
      url: _supabaseUrl,
      publishableKey: _supabasePublishableKey,
    );

    final identityProvider = SupabaseIdentityProviderSessionClient();
    final secureStorage = FlutterSecureKeyValueStorage();
    final tokenStore = SecureSessionTokenStore(secureStorage);
    final studentRegistrationDrafts =
        EncryptedStudentRegistrationDraftRepository(
      localDatabase: LocalDatabase.instance,
      secureStorage: secureStorage,
    );
    final api = createSupabaseSchoolApiClient(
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
    final attendanceSync = AttendanceSyncCoordinator(
      apiBaseUri: apiUri,
      accessTokenProvider: identityProvider.freshAccessToken,
    );

    runApp(AuthenticatedSchoolApp(
      session: session,
      cache: cache,
      studentRegistrationDraftRepository: studentRegistrationDrafts,
      attendanceRepository: AttendanceRepository(),
      attendanceSyncCoordinator: attendanceSync,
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
        accessTokenProvider: identityProvider.freshAccessToken,
      ),
      guardianApi: api,
    ));
  } catch (_) {
    runApp(const SchoolSetupApp(
      message: 'Secure services could not start.',
      detail: 'Check the Supabase project configuration and school API '
          'address. No local or demo account has been created.',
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
          seedColor: const Color(0xFF142B4A),
          primary: const Color(0xFF142B4A),
          secondary: const Color(0xFFD5A83A),
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F8FA),
      ),
      home: SchoolRoleWelcomeScreen(
        unavailableMessage: message,
        unavailableDetail: detail,
      ),
    );
  }
}
