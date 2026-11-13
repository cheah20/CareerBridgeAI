import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/config.dart';

class DemoAccount {
  const DemoAccount(this.role, this.email, this.password);

  final String role;
  final String email;
  final String password;
}

List<DemoAccount> parseDemoAccounts(bool enabled, String source) {
  if (!enabled) return const [];
  AppConfig.validateDemo(enabled: enabled);
  final decoded = jsonDecode(source);
  const roles = {'seeker', 'recruiter', 'admin'};
  if (decoded is! List || decoded.length != 3) {
    throw StateError('Local demo requires three fictional accounts.');
  }
  final accounts = <DemoAccount>[];
  for (final value in decoded) {
    if (value is! Map ||
        value['role'] is! String ||
        !roles.contains(value['role']) ||
        value['email'] is! String ||
        !(value['email'] as String).endsWith('@example.test') ||
        value['password'] is! String ||
        (value['password'] as String).length < 12) {
      throw StateError('Local demo account configuration is invalid.');
    }
    accounts.add(
      DemoAccount(
        value['role'] as String,
        value['email'] as String,
        value['password'] as String,
      ),
    );
  }
  if (accounts.map((account) => account.role).toSet().length != 3) {
    throw StateError('Local demo roles must be distinct.');
  }
  return List.unmodifiable(accounts);
}

final demoAccountsProvider = Provider<List<DemoAccount>>(
  (ref) => parseDemoAccounts(AppConfig.localDemo, AppConfig.demoAccountsJson),
);

class LocalDemoBanner extends ConsumerWidget {
  const LocalDemoBanner({super.key, required this.onSelect});

  final ValueChanged<DemoAccount> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(demoAccountsProvider);
    if (accounts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Local demo',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const Text('All people and companies here are fictional.'),
          const Text('Fictional accounts. Choose one, then use Log in.'),
          for (final account in accounts)
            OutlinedButton(
              key: Key('demo-${account.role}'),
              onPressed: () => onSelect(account),
              child: Text(
                '${switch (account.role) {
                  'seeker' => 'Job seeker',
                  'recruiter' => 'Recruiter',
                  _ => 'Admin',
                }}: ${account.email}',
              ),
            ),
        ],
      ),
    );
  }
}
