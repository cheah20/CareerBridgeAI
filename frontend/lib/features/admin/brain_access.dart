import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/config.dart';
import '../auth/session.dart';

const brainPath = '/admin/brain';

// the one gate for the system brain page and its nav entry
bool canViewBrain(Session session) => session.isSuperAdmin;

// the live map is its own site on the backend, with the whole window to itself
Uri brainSite([String base = AppConfig.apiBaseUrl]) =>
    Uri.parse(base.endsWith('/') ? base : '$base/').resolve('brain');

Future<void> openBrain(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (!await launchUrl(brainSite(), webOnlyWindowName: '_blank')) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('The System brain tab was blocked.')),
    );
  }
}
