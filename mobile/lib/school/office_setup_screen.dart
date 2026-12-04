// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Honest, tappable workspace preview shown until the school's secure service
/// is configured. It shows real app sections without creating demo records.
class OfficeSetupScreen extends StatefulWidget {
  const OfficeSetupScreen({
    super.key,
    required this.message,
    required this.detail,
  });

  final String message;
  final String detail;

  @override
  State<OfficeSetupScreen> createState() => _OfficeSetupScreenState();
}

class _OfficeSetupScreenState extends State<OfficeSetupScreen> {
  static const _navy = Color(0xFF991B1B);
  int _tab = 0;

  static const _modules = <_OfficeModule>[
    _OfficeModule(
      icon: Icons.person_add_alt_1_rounded,
      title: 'Student registration',
      subtitle: 'Admissions and pupil records',
      detail: 'Capture admission details, review them with the school office and submit an official record only through an authorised staff account.',
      steps: ['Enter the approved admission details', 'Review the information before submission', 'Submit securely when staff access is active'],
      emptyTitle: 'No student records loaded',
      emptyMessage: 'The student list will remain empty until the school connects its approved records. No example pupil names are shown.',
    ),
    _OfficeModule(
      icon: Icons.class_outlined,
      title: 'Classes and subjects',
      subtitle: 'Classes, streams, terms and subjects',
      detail: 'Set up the school year, terms, classes, streams and subjects before staff begin recording attendance or results.',
      steps: ['Set the academic year and terms', 'Create the school’s actual classes and streams', 'Assign subjects and responsible teachers'],
      emptyTitle: 'No classes configured',
      emptyMessage: 'The class and subject lists will be loaded from the school’s approved setup. Nothing has been invented.',
    ),
    _OfficeModule(
      icon: Icons.fact_check_outlined,
      title: 'Attendance',
      subtitle: 'Daily class register and review',
      detail: 'Authorised staff record attendance against the correct class list. Pending work is kept for safe retry when the phone reconnects.',
      steps: ['Choose an authorised class', 'Mark the real class register', 'Review and sync when connected'],
      emptyTitle: 'No attendance records',
      emptyMessage: 'Attendance needs the school’s verified classes and pupil lists. No sample attendance has been added.',
    ),
    _OfficeModule(
      icon: Icons.assessment_outlined,
      title: 'Results',
      subtitle: 'Marks, review and reports',
      detail: 'Teachers enter marks for their assigned subjects. School staff review results before a report is published to a verified parent.',
      steps: ['Choose the approved term and subject', 'Enter and check the marks', 'Review and publish with permission'],
      emptyTitle: 'No results published',
      emptyMessage: 'Parents will only see a child’s real results after an authorised teacher enters and publishes them.',
    ),
    _OfficeModule(
      icon: Icons.account_balance_wallet_outlined,
      title: 'School fees',
      subtitle: 'Invoices, payments and balances',
      detail: 'Create approved fee invoices, record authorised payments and show balances in Ghana cedis. An unconfirmed payment is never shown as paid.',
      steps: ['Set the school’s approved fee items', 'Create an invoice for the correct pupil', 'Record and verify payments'],
      emptyTitle: 'No fee records loaded',
      emptyMessage: 'No fee amount or payment has been made up. Real invoices appear after the school service and authorised accounts are ready.',
    ),
    _OfficeModule(
      icon: Icons.campaign_outlined,
      title: 'Parent communication',
      subtitle: 'Notices, messages and voice support',
      detail: 'Share approved school notices with verified parent accounts. English and Twi voice assistance is designed to help parents read and prepare messages.',
      steps: ['Verify the parent account and child link', 'Prepare an approved school message', 'Review and send the message'],
      emptyTitle: 'No school messages yet',
      emptyMessage: 'Official announcements and parent messages will appear after approved accounts and school communication records are connected.',
    ),
    _OfficeModule(
      icon: Icons.menu_book_outlined,
      title: 'Homework',
      subtitle: 'Class assignments and learning',
      detail: 'Teachers publish assignments for the correct class. Parents can read the work on a shared family phone.',
      steps: ['Choose the correct class', 'Add the assignment and due date', 'Publish it for the class'],
      emptyTitle: 'No homework published',
      emptyMessage: 'Homework appears here only after an authorised teacher publishes a real assignment.',
    ),
    _OfficeModule(
      icon: Icons.badge_outlined,
      title: 'Staff and duties',
      subtitle: 'Staff directory and responsibilities',
      detail: 'The school office manages approved staff accounts, roles, teaching assignments and access to school information.',
      steps: ['Create or approve a staff account', 'Assign the correct role and duties', 'Review access when responsibilities change'],
      emptyTitle: 'No staff accounts connected',
      emptyMessage: 'Staff names and access rights must come from the school. No example staff accounts are included.',
    ),
    _OfficeModule(
      icon: Icons.calendar_month_outlined,
      title: 'Timetable and events',
      subtitle: 'Class timetable and school calendar',
      detail: 'Keep approved lesson timetables, term dates, holidays and school events in one place for staff and families.',
      steps: ['Add the approved class timetable', 'Enter term dates and school events', 'Share the information with the right users'],
      emptyTitle: 'No timetable or events',
      emptyMessage: 'The calendar will fill only with dates and timetable details supplied and approved by the school.',
    ),
  ];

  void _openModule(_OfficeModule module) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ModulePreviewScreen(module: module),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('School office'),
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Setup status',
            onPressed: () => setState(() => _tab = 2),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          _OverviewTab(
            modules: _modules,
            onOpen: _openModule,
            onShowAll: () => setState(() => _tab = 1),
            message: widget.message,
          ),
          _ModulesTab(modules: _modules, onOpen: _openModule),
          _SetupTab(detail: widget.detail),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (value) => setState(() => _tab = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_rounded),
            label: 'Modules',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Setup',
          ),
        ],
      ),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({
    required this.modules,
    required this.onOpen,
    required this.onShowAll,
    required this.message,
  });

  final List<_OfficeModule> modules;
  final ValueChanged<_OfficeModule> onOpen;
  final VoidCallback onShowAll;
  final String message;

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF991B1B);
    const gold = Color(0xFFD5A83A);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [navy, Color(0xFF6F1720)],
            ),
            borderRadius: BorderRadius.circular(22),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: Color(0x33FFFFFF),
                    child: Icon(Icons.school_rounded, color: gold, size: 28),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'LION OF JUDAH INTERNATIONAL SCHOOL',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        letterSpacing: .6,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 22),
              Text(
                'Welcome to the\nschool office',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  height: 1.1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'One place for school records, learning and family communication.',
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
              SizedBox(height: 18),
              _PreviewPill(),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7E5),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEAD9A9)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.cloud_off_rounded, color: navy),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Secure school service not connected',
                      style: TextStyle(fontWeight: FontWeight.w700, color: navy),
                    ),
                    const SizedBox(height: 4),
                    Text(message, style: const TextStyle(color: Colors.black87)),
                    const SizedBox(height: 6),
                    const Text(
                      'You can explore the app sections. Live records and sign-in are not active yet.',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Text(
                'School workspace',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ),
            TextButton(onPressed: onShowAll, child: const Text('View all')),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Tap any section to see how it is organised.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Colors.black54,
              ),
        ),
        const SizedBox(height: 12),
        for (final module in modules.take(4))
          _ModuleListCard(module: module, onTap: () => onOpen(module)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onShowAll,
          icon: const Icon(Icons.apps_rounded),
          label: const Text('Explore all school features'),
        ),
      ],
    );
  }
}

class _PreviewPill extends StatelessWidget {
  const _PreviewPill();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .13),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white24),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.visibility_outlined, color: Colors.white, size: 15),
            SizedBox(width: 7),
            Text(
              'SCHOOL WORKSPACE PREVIEW',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 11,
                letterSpacing: .8,
              ),
            ),
          ],
        ),
      );
}

class _ModulesTab extends StatelessWidget {
  const _ModulesTab({required this.modules, required this.onOpen});

  final List<_OfficeModule> modules;
  final ValueChanged<_OfficeModule> onOpen;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'All school features',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 6),
          const Text(
            'These are the sections being prepared for the school. Open one to explore its workflow and current status.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: modules.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              // The old aspect ratio made these cards too short on a 360dp
              // phone. A fixed, generous height keeps wrapped text inside.
              mainAxisExtent: 204,
            ),
            itemBuilder: (context, index) {
              final module = modules[index];
              return Card(
                clipBehavior: Clip.antiAlias,
                elevation: 0,
                child: InkWell(
                  onTap: () => onOpen(module),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          backgroundColor: const Color(0xFFF5E9E8),
                          foregroundColor: const Color(0xFF991B1B),
                          child: Icon(module.icon),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          module.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          module.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Row(
                          children: [
                            Text(
                              'Explore',
                              style: TextStyle(
                                color: Color(0xFF991B1B),
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                            Spacer(),
                            Icon(Icons.arrow_forward_rounded, size: 15),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          const Text(
            'Preview mode: no real student, staff, parent, result or payment data is stored on this screen.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
            textAlign: TextAlign.center,
          ),
        ],
      );
}

class _ModuleListCard extends StatelessWidget {
  const _ModuleListCard({required this.module, required this.onTap});

  final _OfficeModule module;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          onTap: onTap,
          leading: CircleAvatar(
            backgroundColor: const Color(0xFFF5E9E8),
            foregroundColor: const Color(0xFF991B1B),
            child: Icon(module.icon),
          ),
          title: Text(
            module.title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(module.subtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
        ),
      );
}

class _SetupTab extends StatelessWidget {
  const _SetupTab({required this.detail});

  final String detail;

  static const _items = <(String, String, IconData, bool)>[
    ('App sections and workflows', 'Prepared for preview', Icons.dashboard_outlined, true),
    ('School owner approval', 'Received', Icons.verified_user_outlined, true),
    ('Shared school database', 'Not connected', Icons.storage_outlined, false),
    ('School staff accounts', 'Not created', Icons.people_outline, false),
    ('Real school records', 'Not loaded', Icons.folder_open_outlined, false),
    ('Production data encryption and recovery', 'Release blocked pending full verification', Icons.lock_outline, false),
  ];

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Setup and connection',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(detail, style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 18),
          for (final item in _items)
            Card(
              elevation: 0,
              child: ListTile(
                leading: Icon(
                  item.$3,
                  color: item.$4 ? Colors.green.shade700 : Colors.blueGrey,
                ),
                title: Text(
                  item.$1,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(item.$2),
                trailing: Icon(
                  item.$4 ? Icons.check_circle : Icons.pending_outlined,
                  color: item.$4 ? Colors.green.shade700 : Colors.blueGrey,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F4F8),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Text(
              'Important: this preview is not connected to the school database. Do not use it to enter real school records. The secure service, approved staff access, encryption and backup checks must be completed first.',
              style: TextStyle(fontSize: 12, height: 1.4),
            ),
          ),
        ],
      );
}

class _ModulePreviewScreen extends StatelessWidget {
  const _ModulePreviewScreen({required this.module});

  final _OfficeModule module;

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF991B1B);
    return Scaffold(
      appBar: AppBar(title: Text(module.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: navy,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 25,
                  backgroundColor: Colors.white.withValues(alpha: .14),
                  child: Icon(module.icon, color: const Color(0xFFD5A83A), size: 27),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        module.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        module.subtitle,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7E5),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.cloud_off_outlined, color: navy),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Waiting for secure school connection. This is an explorable preview, not a live records screen.',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'What this section does',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 7),
          Text(module.detail, style: const TextStyle(height: 1.45)),
          const SizedBox(height: 18),
          Text(
            'Typical workflow',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < module.steps.length; i++)
            Card(
              elevation: 0,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFF5E9E8),
                  foregroundColor: navy,
                  child: Text('${i + 1}'),
                ),
                title: Text(module.steps[i]),
              ),
            ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F4F8),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                Icon(module.icon, size: 42, color: Colors.blueGrey.shade400),
                const SizedBox(height: 10),
                Text(
                  module.emptyTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 7),
                Text(
                  module.emptyMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black54, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('Back to school workspace'),
          ),
        ],
      ),
    );
  }
}

class _OfficeModule {
  const _OfficeModule({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.detail,
    required this.steps,
    required this.emptyTitle,
    required this.emptyMessage,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String detail;
  final List<String> steps;
  final String emptyTitle;
  final String emptyMessage;
}
