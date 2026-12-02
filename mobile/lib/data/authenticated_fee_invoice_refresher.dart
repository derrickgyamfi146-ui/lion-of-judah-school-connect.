import '../auth/auth_session_controller.dart';
import '../auth/school_api_client.dart';
import 'fee_repository.dart';

/// Downloads server-authorized invoices into the current school's local cache.
/// It does not grant permissions: the API rechecks the bearer session and
/// school membership on every request.
class AuthenticatedFeeInvoiceRefresher {
  AuthenticatedFeeInvoiceRefresher({
    required AuthSessionController session,
    required SchoolApiClient api,
    required FeeRepository repository,
  })  : _session = session,
        _api = api,
        _repository = repository;

  final AuthSessionController _session;
  final SchoolApiClient _api;
  final FeeRepository _repository;

  Future<int> refreshCurrentSchool() async {
    if (!_session.isAuthenticated) {
      throw StateError('Sign in before refreshing fee invoices.');
    }
    final account = _session.account;
    final membership = _session.activeMembership;
    if (account == null ||
        membership == null ||
        !membership.isActive ||
        !account.user.accountActive ||
        membership.role.name != 'schoolAdmin') {
      throw StateError('An active school administrator session is required.');
    }

    final items = await _api.fetchFeeInvoices(membership.schoolId);
    final fetchedAt = DateTime.now().toUtc().toIso8601String();
    final invoices = items.map((item) {
      final due = _integer(item['amountDuePesewas']);
      final paid = _integer(item['amountPaidPesewas']);
      final balance = _integer(item['balancePesewas']);
      final schoolId = item['schoolId'] as String? ?? membership.schoolId;
      return CachedFeeInvoice(
        id: item['invoiceId'] as String,
        schoolId: schoolId,
        studentId: item['studentId'] as String,
        invoiceNumber: item['invoiceNumber'] as String,
        description: item['description'] as String,
        amountDuePesewas: due,
        amountPaidPesewas: paid,
        balancePesewas: balance,
        currency: item['currency'] as String,
        status: item['status'] as String,
        dueDate: item['dueDate'] as String?,
        updatedAt: fetchedAt,
      );
    }).toList(growable: false);

    await _repository.replaceAuthorizedInvoiceCache(
      schoolId: membership.schoolId,
      invoices: invoices,
    );
    return invoices.length;
  }

  int _integer(Object? value) {
    if (value is int) return value;
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }
    if (value is num && value.isFinite && value == value.roundToDouble()) {
      return value.toInt();
    }
    throw const FormatException('Fee amount must be a whole number of pesewas.');
  }
}
