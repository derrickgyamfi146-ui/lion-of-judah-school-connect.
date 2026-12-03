// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Honest, paper-first setup screen shown before the school service is ready.
/// It intentionally contains no demo student records or pretend actions.
class OfficeSetupScreen extends StatelessWidget {
  const OfficeSetupScreen({
    super.key,
    required this.message,
    required this.detail,
  });

  final String message;
  final String detail;

  static const _navy = Color(0xFF142B4A);
  static const _gold = Color(0xFFD5A83A);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('School office'),
        backgroundColor: _navy,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _navy,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.school_rounded, color: _gold, size: 34),
                SizedBox(height: 12),
                Text(
                  'Lion of Judah\nSchool Connect',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                    height: 1.15,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'A simpler way for the school office to organize records.',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(message,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.start),
          const SizedBox(height: 7),
          Text(detail, style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 20),
          const Text('SCHOOL OFFICE WORKSPACE',
              style: TextStyle(
                color: _navy,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.1,
              )),
          const SizedBox(height: 10),
          _ModuleTile(
            icon: Icons.people_alt_outlined,
            title: 'Student registration',
            subtitle: 'Enter student details from approved paper records.',
            status: 'Encrypted offline drafts are implemented, but saving requires a verified staff account. No official student record can be created until the school service is connected.',
            nextStep: 'Connect approved staff sign-in and the school database; then test encrypted drafts and safe syncing.',
          ),
          _ModuleTile(
            icon: Icons.class_outlined,
            title: 'Classes and subjects',
            subtitle: 'Organize classes, streams, subjects and school terms.',
            status: 'Academic setup foundations exist, but this phone has no live school class list.',
            nextStep: 'Connect the shared school service, then enter the school's real classes, streams, subjects and terms.',
          ),
          _ModuleTile(
            icon: Icons.fact_check_outlined,
            title: 'Attendance',
            subtitle: 'Office staff can enter information from class registers.',
            status: 'An attendance register and local draft storage exist, but there is no authorized class roster to select from.',
            nextStep: "Load the school's approved classes and students, then test saving and syncing attendance.",
          ),
          _ModuleTile(
            icon: Icons.assessment_outlined,
            title: 'Results',
            subtitle: 'Enter marks and publish them only after school approval.',
            status: 'Result-entry and review foundations exist, but they need real terms, subjects, authorized classes and staff accounts.',
            nextStep: 'Configure academic terms and permissions before entering or publishing marks.',
          ),
          _ModuleTile(
            icon: Icons.account_balance_wallet_outlined,
            title: 'School fees',
            subtitle: 'Record approved payments and balances in Ghana cedis.',
            status: 'Fee records and manual payment foundations exist, but there is no live school account or payment gateway connected.',
            nextStep: 'Set up the school's fee categories and payment controls in the shared service. Automatic payment collection is not active.',
          ),
          _ModuleTile(
            icon: Icons.campaign_outlined,
            title: 'Parent communication',
            subtitle: 'Share school notices with verified parent accounts.',
            status: 'Announcement and homework foundations exist, but parent identities and child links are not configured.',
            nextStep: 'Set up verified parent accounts and child links before sending real notices.',
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7E5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFEAD9A9)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(Icons.menu_book_outlined, color: _navy),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('Paper records can continue',
                        style: TextStyle(
                            color: _navy, fontWeight: FontWeight.bold)),
                  ),
                ]),
                SizedBox(height: 7),
                Text(
                  'Teachers do not have to start using their phones immediately. '
                  'The school office can enter approved information from notebooks '
                  'while the school moves gradually.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'SETUP STATUS',
            style: TextStyle(
              color: _navy,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 8),
          const _StatusLine('App screens and school workflows', 'Prepared'),
          const _StatusLine('Owner permission to develop', 'Received'),
          const _StatusLine('Secure shared school database', 'Not connected'),
          const _StatusLine('School staff accounts', 'Not created'),
          const _StatusLine('Real school records', 'Not loaded'),
          const SizedBox(height: 12),
          const Text(
            'The school owner has authorised this project. This is still the '
            'setup screen, not a live school database. No student or parent records '
            'are stored here. The secure shared service, staff access and backups '
            'must be configured before live school records can be entered.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.nextStep,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String status;
  final String nextStep;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: const Color(0xFFE9EEF5),
            foregroundColor: OfficeSetupScreen._navy,
            child: Icon(icon),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(subtitle),
                    const SizedBox(height: 14),
                    const Text('CURRENT STATUS',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(status),
                    const SizedBox(height: 14),
                    const Text('WHAT MUST HAPPEN NEXT',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(nextStep),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      );
}

class _StatusLine extends StatelessWidget {
  const _StatusLine(this.label, this.status);

  final String label;
  final String status;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(status,
                style: const TextStyle(
                    fontSize: 12, color: Colors.black54, fontWeight: FontWeight.w600)),
          ],
        ),
      );
}
