import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/config.dart';
import '../auth/session.dart';

const brainPath = '/admin/brain';

// The one gate for the system brain page and its nav entry.
bool canViewBrain(Session session) => session.isSuperAdmin;

// The live map is its own backend site and takes the whole window.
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
