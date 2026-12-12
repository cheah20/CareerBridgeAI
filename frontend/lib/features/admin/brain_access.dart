import '../auth/session.dart';

const brainPath = '/admin/brain';

// the one gate for the system brain page and its nav entry
bool canViewBrain(Session session) => session.isSuperAdmin;
