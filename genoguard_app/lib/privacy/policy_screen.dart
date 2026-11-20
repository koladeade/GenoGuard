import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

void openPolicy(BuildContext context) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PolicyScreen()));
}

class _Section {
  final String title;
  final String body;
  const _Section(this.title, this.body);
}

const _sections = [
  _Section(
    'About GenoGuard',
    'GenoGuard is a student capstone project that helps people understand genotype compatibility before marriage. It gives education, not medical advice. Always confirm your genotype with a hospital, clinic or laboratory.',
  ),
  _Section(
    'What we collect',
    'Your name, email and password (the password is stored hashed, never as plain text). The genotype you report. Health logs you choose to add: pain entries, medication and reminders. Quiz answers with the date and time. If you switch it on, usage logs of the checks you complete and the learning items you open.',
  ),
  _Section(
    'Why we collect it',
    'To make the features work: your account, your reminders, your compatibility results and your QR matches. Usage logs are off by default. If you turn them on, they are used only to improve the app and for the study.',
  ),
  _Section(
    'Who can see your data',
    'Your genotype and health logs are visible to you. Another person sees your genotype only if you share a QR code or invite and you approve their request. Each code expires after 5 minutes. Admins can see a list of accounts, but not genotype or location. Research exports use participant codes instead of names or emails.',
  ),
  _Section(
    'Other services we use',
    'Brevo sends emails such as password reset codes and invites. Google Sign-In is optional. Open-Meteo provides weather tips, and your phone sends it your saved place to get them. Our server runs on Render, a cloud host that may be outside Nigeria and Rwanda.',
  ),
  _Section(
    'How we protect it',
    'Passwords are hashed. Login sessions are short-lived. The server checks your role on every request. These steps lower the risk, but no system is perfectly secure. If a breach affects your data, we will tell the people affected.',
  ),
  _Section(
    'Your choices',
    'Edit your profile at any time. Switch usage logs off in Privacy and data. Delete your usage data in Privacy and data. Delete your account in Profile: you must enter your password, all of your data is removed, and this cannot be undone.',
  ),
  _Section(
    'How long we keep it',
    'We keep your data until you delete your account. Deleting your account removes every record linked to it.',
  ),
  _Section(
    'Changes and contact',
    'If this policy changes, you will be asked to review it again. Questions or requests: CONTACT_EMAIL_HERE.',
  ),
];

class PolicyScreen extends StatelessWidget {
  const PolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Privacy Policy',
      subtitle: 'In plain English',
      backTo: '/welcome',
      onBack: () => Navigator.of(context).pop(),
      children: [
        for (final s in _sections) ...[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.title, style: AppText.body(19, FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                  s.body,
                  style: AppText.body(16, FontWeight.w500, AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}
