// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../school/fee_invoice_creation_screen.dart';
import '../school/fee_payments_review_screen.dart';
import '../data/fee_repository.dart';
import '../data/authenticated_fee_invoice_refresher.dart';
import '../data/fee_payment_sync_coordinator.dart';

class FeeManagementScreen extends StatefulWidget {
  const FeeManagementScreen({super.key, required this.schoolId, required this.actorUserId, required this.repository, this.invoiceRefresher, this.paymentSyncCoordinator, this.api});
  final String schoolId;
  final String actorUserId;
  final FeeRepository repository;
  final AuthenticatedFeeInvoiceRefresher? invoiceRefresher;
  final FeePaymentSyncCoordinator? paymentSyncCoordinator;
  final SchoolApiClient? api;
  @override
  State<FeeManagementScreen> createState() => _FeeManagementScreenState();
}

class _FeeManagementScreenState extends State<FeeManagementScreen> {
  late Future<List<CachedFeeInvoice>> invoices;
  late Future<List<FeePaymentHistoryRecord>> payments;
  bool _refreshing = false;
  @override
  void initState() { super.initState(); _load(); }
  void _load() {
    invoices = widget.repository.invoicesForSchool(widget.schoolId);
    payments = widget.repository.paymentHistoryForSchool(schoolId: widget.schoolId, actorUserId: widget.actorUserId);
  }
  String _money(int p) => 'GH₵ ' + (p / 100).toStringAsFixed(2);

  Future<void> _syncPayments() async {
    final coordinator = widget.paymentSyncCoordinator;
    if (coordinator == null) return;
    setState(() => _refreshing = true);
    try {
      final summary = await coordinator.syncPending(schoolId: widget.schoolId, actorUserId: widget.actorUserId);
      if (summary.synced > 0 && widget.invoiceRefresher != null) {
        try { await widget.invoiceRefresher!.refreshCurrentSchool(); } catch (_) { /* Confirmed receipts remain valid; cached balances can refresh later. */ }
      }
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Payment sync: ' + summary.synced.toString() + ' confirmed, ' + summary.conflicted.toString() + ' need review, ' + summary.failed.toString() + ' not accepted.')));
    } on FeePaymentSyncException catch (error) {
      if (!mounted) return;
      final retryAfter = error.retryAfterSeconds;
      final message = retryAfter != null && retryAfter > 0
          ? 'The school server asked us to retry in about $retryAfter seconds. '
              'The payment remains saved on this phone.'
          : error.message;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Payment sync could not finish. Pending entries remain saved on this device.')));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }
  Future<void> _refreshInvoices() async {
    final refresher = widget.invoiceRefresher;
    setState(() => _refreshing = true);
    try {
      if (refresher != null) {
        final count = await refresher.refreshCurrentSchool();
        if (!mounted) return;
        setState(_load);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$count fee invoice(s) refreshed from the school server.')),
        );
      } else if (widget.api != null) {
        final records = await widget.api!.fetchFeeInvoices(widget.schoolId);
        final updatedAt = DateTime.now().toUtc().toIso8601String();
        final invoices = records.map((record) {
          int amount(String key) {
            final value = int.tryParse(record[key]?.toString() ?? '');
            if (value == null || value < 0) {
              throw const FormatException('Invalid fee amount from school server.');
            }
            return value;
          }
          return CachedFeeInvoice(
            id: record['invoiceId'] as String,
            schoolId: widget.schoolId,
            studentId: record['studentId'] as String,
            invoiceNumber: record['invoiceNumber'] as String,
            description: record['description'] as String,
            amountDuePesewas: amount('amountDuePesewas'),
            amountPaidPesewas: amount('amountPaidPesewas'),
            balancePesewas: amount('balancePesewas'),
            currency: record['currency'] as String,
            status: record['status'] as String,
            dueDate: record['dueDate'] as String?,
            updatedAt: updatedAt,
          );
        }).toList(growable: false);
        await widget.repository.replaceAuthorizedInvoiceCache(
          schoolId: widget.schoolId,
          invoices: invoices,
        );
        if (!mounted) return;
        setState(_load);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${invoices.length} fee invoice(s) refreshed from the school server.')),
        );
      } else {
        setState(_load);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Only saved invoices were reloaded. Connect the approved school API to download current invoices.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not refresh invoices. Check your connection and administrator sign-in.')),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _createInvoice() async {
    final api = widget.api;
    if (api == null) return;
    final issued = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FeeInvoiceCreationScreen(
          schoolId: widget.schoolId,
          api: api,
        ),
      ),
    );
    if (!mounted || issued != true) return;
    if (widget.invoiceRefresher != null) {
      await _refreshInvoices();
    } else {
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invoice issued. Refresh from the approved school service to load it here.')),
      );
    }
  }

  Future<void> _reviewPayments() async {
    final api = widget.api;
    if (api == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FeePaymentsReviewScreen(
          schoolId: widget.schoolId,
          api: api,
        ),
      ),
    );
    if (!mounted || changed != true) return;
    await _refreshInvoices();
  }

  Future<void> _showReceipt(FeePaymentHistoryRecord payment) async {
    if (!payment.isConfirmed) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Payment receipt'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.verified, size: 36),
            const SizedBox(height: 8),
            Text('Receipt number: ${payment.receiptNumber}'),
            Text('Invoice: ${payment.invoiceNumber}'),
            Text('Amount: ${_money(payment.amountPaidPesewas)}'),
            Text('Method: ${payment.paymentMethod.replaceAll('_', ' ')}'),
            Text('Recorded on this device: ${payment.receivedAtDevice}'),
            if (payment.referenceNote != null && payment.referenceNote!.isNotEmpty)
              Text('Reference: ${payment.referenceNote}'),
            const SizedBox(height: 8),
            const Text('This receipt number was returned by the school server after accepting the payment.'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _record(CachedFeeInvoice invoice) async {
    final amount = TextEditingController();
    final reference = TextEditingController();
    var method = 'cash';
    final result = await showDialog<FeePaymentDraftResult>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
      title: Text('Record payment - ' + invoice.invoiceNumber),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Outstanding: ' + _money(invoice.balancePesewas)),
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount received (GHS)')),
        DropdownButtonFormField<String>(initialValue: method, decoration: const InputDecoration(labelText: 'Payment method'), items: const [
          DropdownMenuItem(value: 'cash', child: Text('Cash')),
          DropdownMenuItem(value: 'bank_transfer', child: Text('Bank transfer')),
          DropdownMenuItem(value: 'mobile_money_manual', child: Text('Mobile Money (manual)')),
          DropdownMenuItem(value: 'cheque', child: Text('Cheque')),
          DropdownMenuItem(value: 'other', child: Text('Other')),
        ], onChanged: (v) { if (v != null) setDialogState(() => method = v); }),
        TextField(controller: reference, maxLength: 240, decoration: const InputDecoration(labelText: 'Reference / note (optional)')),
        const Text('Offline payments wait on this device until the school server confirms synchronization.'),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
        FilledButton(onPressed: () async {
          final raw = amount.text.trim();
          if (!RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(raw)) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid amount, e.g. 150.00.')));
            return;
          }
          final parts = raw.split('.');
          final pesewas = int.parse(parts[0]) * 100 + (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
          try {
            final saved = await widget.repository.savePaymentDraft(schoolId: widget.schoolId, actorUserId: widget.actorUserId, invoiceId: invoice.id, amountPaidPesewas: pesewas, paymentMethod: method, receivedAtDevice: DateTime.now(), referenceNote: reference.text);
            if (dialogContext.mounted) Navigator.pop(dialogContext, saved);
          } catch (_) {
            if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('Could not save payment. Check the amount and try again.')));
          }
        }, child: const Text('Save payment')),
      ],
    )));
    amount.dispose(); reference.dispose();
    if (!mounted || result == null) return;
    if (result.saved) {
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved on this device. This is not a confirmed receipt until synchronized.')));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.message ?? 'Payment could not be saved.')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('School fees'), actions: [if (widget.paymentSyncCoordinator != null) IconButton(tooltip: 'Synchronize pending payments', onPressed: _refreshing ? null : _syncPayments, icon: const Icon(Icons.sync)), IconButton(tooltip: 'Refresh invoices', onPressed: _refreshing ? null : _refreshInvoices, icon: _refreshing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh))]),
    body: FutureBuilder<List<CachedFeeInvoice>>(future: invoices, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return const Center(child: Text('Could not load saved fee invoices.'));
      final rows = snapshot.data ?? const <CachedFeeInvoice>[];
      return ListView(padding: const EdgeInsets.all(16), children: [
        if (widget.api != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              onPressed: _refreshing ? null : _reviewPayments,
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Review recorded payments'),
            ),
          ),
        if (widget.api != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilledButton.icon(
              onPressed: _refreshing ? null : _createInvoice,
              icon: const Icon(Icons.add_card_outlined),
              label: const Text('Issue fee invoice'),
            ),
          ),
        const Text('Invoice balances', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        const Text('Saved offline payments remain pending until the server confirms them.'),
        if (rows.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No invoices are saved on this device yet. Refresh invoices from the approved school service first.')),
        const SizedBox(height: 24),
        const Text('Payment history', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        FutureBuilder<List<FeePaymentHistoryRecord>>(
          future: payments,
          builder: (context, paymentSnapshot) {
            if (paymentSnapshot.connectionState == ConnectionState.waiting) {
              return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
            }
            if (paymentSnapshot.hasError) {
              return const Text('Could not load payment history from this device.');
            }
            final history = paymentSnapshot.data ?? const <FeePaymentHistoryRecord>[];
            if (history.isEmpty) return const Text('No payments have been recorded on this device.');
            return Column(
              children: history.map<Widget>((payment) {
                return Card(
                  child: ListTile(
                    onTap: payment.isConfirmed ? () => _showReceipt(payment) : null,
                    leading: Icon(payment.isConfirmed ? Icons.verified_outlined : Icons.pending_outlined),
                    title: Text(payment.invoiceNumber + ' • ' + _money(payment.amountPaidPesewas)),
                    subtitle: Text(payment.isConfirmed
                      ? 'Confirmed receipt: ' + payment.receiptNumber!
                      : payment.syncState == 'pending'
                        ? 'Pending synchronization — not a confirmed receipt'
                        : payment.syncState == 'conflict'
                          ? 'Needs review — no confirmed receipt'
                          : 'Not accepted — no confirmed receipt'),
                    isThreeLine: true,
                    trailing: payment.isConfirmed ? const Icon(Icons.chevron_right) : null,
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 12),
        ...rows.map((invoice) => Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(invoice.invoiceNumber, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(invoice.description),
          Text('Due: ' + _money(invoice.amountDuePesewas)),
          Text('Paid: ' + _money(invoice.amountPaidPesewas)),
          Text('Balance: ' + _money(invoice.balancePesewas), style: const TextStyle(fontWeight: FontWeight.w600)),
          if (invoice.dueDate != null) Text('Due date: ' + invoice.dueDate!),
          if (invoice.status == 'issued' && invoice.balancePesewas > 0) Align(alignment: Alignment.centerRight, child: FilledButton.tonalIcon(onPressed: () => _record(invoice), icon: const Icon(Icons.payments_outlined), label: const Text('Record payment'))),
        ])))),
      ]);
    }),
  );
}