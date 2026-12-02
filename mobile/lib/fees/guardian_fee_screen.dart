// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/school_api_client.dart';
import '../school/school_communications_screen.dart';

/// Read-only guardian fee view. Every child and invoice is loaded from the
/// authenticated API; the app does not accept a client-supplied relationship.
class GuardianFeeScreen extends StatefulWidget {
  const GuardianFeeScreen({
    super.key,
    required this.schoolId,
    required this.userId,
    required this.api,
  });

  final String schoolId;
  final String userId;
  final SchoolApiClient api;

  @override
  State<GuardianFeeScreen> createState() => _GuardianFeeScreenState();
}

class _GuardianFeeScreenState extends State<GuardianFeeScreen> {
  late Future<List<GuardianLinkedChild>> _children;
  Future<List<Map<String, Object?>>>? _invoices;
  String? _selectedStudentId;

  @override
  void initState() {
    super.initState();
    _children = widget.api.fetchGuardianChildren(widget.schoolId);
  }

  void _selectChild(String? studentId) {
    if (studentId == null) return;
    setState(() {
      _selectedStudentId = studentId;
      _invoices = widget.api.fetchFeeInvoices(
        widget.schoolId,
        studentId: studentId,
      );
    });
  }

  int _amount(Object? value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 0;
    if (value is num && value.isFinite) return value.toInt();
    return 0;
  }

  String _money(Object? value) => 'GH₵ ' + (_amount(value) / 100).toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My children’s school fees'),
        actions: [
          IconButton(
            tooltip: 'Announcements and homework',
            icon: const Icon(Icons.campaign_outlined),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => SchoolCommunicationsScreen(
                  schoolId: widget.schoolId,
                  userId: widget.userId,
                  api: widget.api,
                ),
              ),
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<GuardianLinkedChild>>(
        future: _children,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Could not load verified child links. Please contact the school if a child is missing.'),
              ),
            );
          }
          final children = snapshot.data ?? const <GuardianLinkedChild>[];
          if (children.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No verified children are linked to this account yet. Ask the school office to verify the parent-child link.'),
              ),
            );
          }
          final selected = children.any((child) => child.studentId == _selectedStudentId)
              ? _selectedStudentId
              : children.first.studentId;
          if (_selectedStudentId == null && _invoices == null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _selectedStudentId == null) _selectChild(selected);
            });
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Choose your child', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: selected,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: children.map((child) => DropdownMenuItem(
                  value: child.studentId,
                  child: Text('${child.studentName} • ${child.admissionNumber}'),
                )).toList(),
                onChanged: _selectChild,
              ),
              const SizedBox(height: 20),
              const Text('Fee invoices', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              if (_invoices == null)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                FutureBuilder<List<Map<String, Object?>>>(
                  future: _invoices,
                  builder: (context, invoiceSnapshot) {
                    if (invoiceSnapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (invoiceSnapshot.hasError) {
                      return const Text('Could not load fee invoices. Check your connection and try again.');
                    }
                    final invoices = invoiceSnapshot.data ?? const <Map<String, Object?>>[];
                    if (invoices.isEmpty) return const Text('There are no issued fee invoices for this child.');
                    return Column(
                      children: invoices.map((invoice) => Card(
                        child: ListTile(
                          title: Text(invoice['invoiceNumber'] as String? ?? 'Fee invoice'),
                          subtitle: Text(
                            '${invoice['description'] as String? ?? ''}\n'
                            'Due: ${_money(invoice['amountDuePesewas'])}  •  '
                            'Paid: ${_money(invoice['amountPaidPesewas'])}\n'
                            'Balance: ${_money(invoice['balancePesewas'])}',
                          ),
                          isThreeLine: true,
                        ),
                      )).toList(),
                    );
                  },
                ),
              const SizedBox(height: 12),
              const Text('This is a read-only view. Contact the school office for payment and receipt confirmation.'),
            ],
          );
        },
      ),
    );
  }
}
