import 'package:url_launcher/url_launcher.dart';

import '../../app/config.dart';
import '../auth/session.dart';

const brainPath = '/admin/brain';

// the one gate for the system brain page and its nav entry
bool canViewBrain(Session session) => session.isSuperAdmin;

// the live map is its own site on the backend, with the whole window to itself
Uri get brainSite => Uri.parse('${AppConfig.apiBaseUrl}/brain');

Future<bool> openBrain() => launchUrl(brainSite, webOnlyWindowName: '_blank');
