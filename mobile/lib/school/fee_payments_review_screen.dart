// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../auth/school_api_client.dart';

class FeePaymentsReviewScreen extends StatefulWidget {
  const FeePaymentsReviewScreen({
    super.key,
    required this.schoolId,
    required this.api,
  });

  final String schoolId;
  final SchoolApiClient api;

  @override
  State<FeePaymentsReviewScreen> createState() =>
      _FeePaymentsReviewScreenState();
}

class _FeePaymentsReviewScreenState extends State<FeePaymentsReviewScreen> {
  final _uuid = const Uuid();
  final List<Map<String, Object?>> _payments = [];
  final Set<String> _reversingPayments = {};
  String? _nextCursor;
  String? _error;
  bool _loading = true;
  bool _loadingMore = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (append && (_nextCursor == null || _loadingMore)) return;
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _error = null;
      }
    });
    try {
      final page = await widget.api.fetchFeePayments(
        widget.schoolId,
        cursor: append ? _nextCursor : null,
        limit: 50,
      );
      final items = page['items'] as List<Map<String, Object?>>;
      if (!mounted) return;
      setState(() {
        if (!append) _payments.clear();
        _payments.addAll(items);
        _nextCursor = page['nextCursor'] as String?;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = error is SchoolApiException
            ? error.message
            : 'Could not load recorded payments. Check your internet connection and try again.';
      });
    }
  }

  String _money(Object? value) {
    final amount = int.tryParse(value?.toString() ?? '') ?? 0;
    return 'GH₵ ${(amount / 100).toStringAsFixed(2)}';
  }

  String _date(Object? value) {
    if (value is! String) return 'Date unavailable';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return 'Date unavailable';
    final local = parsed.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  String _method(Object? value) =>
      (value?.toString() ?? 'unknown').replaceAll('_', ' ');

  Future<String?> _askForReason(Map<String, Object?> payment) {
    return showDialog<String>(
      context: context,
      builder: (_) => _FeePaymentReversalReasonDialog(
        studentName: payment['studentName']?.toString() ?? 'Student',
        invoiceNumber: payment['invoiceNumber']?.toString() ?? 'Invoice',
        receiptNumber: payment['receiptNumber']?.toString() ?? 'Receipt',
        amount: _money(payment['amountPaidPesewas']),
      ),
    );
  }

  Future<void> _reverse(Map<String, Object?> payment) async {
    final paymentId = payment['paymentId'] as String;
    if (payment['isReversed'] == true ||
        _reversingPayments.contains(paymentId)) {
      return;
    }
    final reason = await _askForReason(payment);
    if (reason == null || !mounted) return;

    setState(() => _reversingPayments.add(paymentId));
    try {
      final result = await widget.api.reverseFeePayment(
        schoolId: widget.schoolId,
        paymentId: paymentId,
        operationId: _uuid.v4(),
        reason: reason,
      );
      if (!mounted) return;
      _changed = true;
      await _load();
      if (!mounted) return;
      final alreadyApplied = result['status'] == 'already_applied';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            alreadyApplied
                ? 'This reversal was already recorded. The original receipt remains in history.'
                : 'Payment reversed in the school ledger. The original receipt remains in history.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final code = error is SchoolApiException ? error.code : '';
      if (code == 'FEE_PAYMENT_ALREADY_REVERSED' ||
          code == 'FEE_PAYMENT_REVERSAL_CONFLICT') {
        _changed = true;
        await _load();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This payment was already reversed or changed. The ledger has been refreshed.'),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is SchoolApiException
                  ? error.message
                  : 'The reversal was not confirmed. Check the connection and refresh the ledger.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _reversingPayments.remove(paymentId));
    }
  }

  void _close() => Navigator.of(context).pop(_changed);

  Widget _paymentCard(Map<String, Object?> payment) {
    final reversed = payment['isReversed'] == true;
    final paymentId = payment['paymentId'] as String;
    final busy = _reversingPayments.contains(paymentId);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${payment['invoiceNumber']} • ${_money(payment['amountPaidPesewas'])}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text('Student: ${payment['studentName']}'),
            Text('Method: ${_method(payment['paymentMethod'])}'),
            Text('Original receipt: ${payment['receiptNumber']}'),
            Text('Recorded: ${_date(payment['serverCreatedAt'])}'),
            if (payment['referenceNote'] is String &&
                (payment['referenceNote'] as String).isNotEmpty)
              Text('Reference: ${payment['referenceNote']}'),
            const SizedBox(height: 8),
            if (reversed) ...[
              const Row(
                children: [
                  Icon(Icons.assignment_returned_outlined),
                  SizedBox(width: 8),
                  Text('Reversed in school ledger'),
                ],
              ),
              Text('Reversed: ${_date(payment['reversedAt'])}'),
              Text('Amount reversed: ${_money(payment['amountReversedPesewas'])}'),
              Text('Reason: ${payment['reversalReason']}'),
              const Text(
                'The original receipt is retained. No refund or transfer was made by this action.',
              ),
            ] else ...[
              const Text('Status: Recorded; not reversed'),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: busy ? null : () => _reverse(payment),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.undo),
                  label: Text(busy ? 'Reversing' : 'Reverse recorded payment'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Recorded payments'),
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _close,
            icon: const Icon(Icons.arrow_back),
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh payment ledger',
              onPressed: _loading || _loadingMore ? null : () => _load(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => _load(),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'Review payments confirmed by the school server. Only school administrators can reverse an entry.',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'A reversal restores the fee ledger balance, but does not return money or contact a bank or Mobile Money provider.',
                      ),
                      const SizedBox(height: 12),
                      if (_payments.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: Text('No recorded payments are available.'),
                          ),
                        ),
                      ..._payments.map(_paymentCard),
                      if (_nextCursor != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: OutlinedButton.icon(
                            onPressed: _loadingMore ? null : () => _load(append: true),
                            icon: _loadingMore
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.expand_more),
                            label: Text(_loadingMore ? 'Loading payments' : 'Load more payments'),
                          ),
                        ),
                    ],
                  ),
      );
}

class _FeePaymentReversalReasonDialog extends StatefulWidget {
  const _FeePaymentReversalReasonDialog({
    required this.studentName,
    required this.invoiceNumber,
    required this.receiptNumber,
    required this.amount,
  });

  final String studentName;
  final String invoiceNumber;
  final String receiptNumber;
  final String amount;

  @override
  State<_FeePaymentReversalReasonDialog> createState() =>
      _FeePaymentReversalReasonDialogState();
}

class _FeePaymentReversalReasonDialogState
    extends State<_FeePaymentReversalReasonDialog> {
  final _controller = TextEditingController();
  String? _validationMessage;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final reason = _controller.text.trim();
    if (reason.length < 3 || reason.length > 500) {
      setState(() {
        _validationMessage = 'Enter a reason from 3 to 500 characters.';
      });
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Reverse recorded payment?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Student: ${widget.studentName}'),
              Text('Invoice: ${widget.invoiceNumber}'),
              Text('Original receipt: ${widget.receiptNumber}'),
              Text('Amount to reverse: ${widget.amount}'),
              const SizedBox(height: 12),
              const Text(
                'This is a full correction to the school fee ledger. '
                'The original payment and receipt remain in history. '
                'It does not refund cash or send a bank or MoMo transfer.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: 'Reason for reversal',
                  hintText: 'Explain why this payment entry is wrong',
                  errorText: _validationMessage,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _confirm,
            child: const Text('Confirm reversal'),
          ),
        ],
      );
}
