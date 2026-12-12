/// What the admin has locked (Admin > Service Switches). The server sends it with the user's details;
/// a locked service is hidden from the app, and the server refuses it anyway.
class ServiceFlags {
  static final Map<String, bool> _on = {};

  static void update(dynamic me) {
    if (me is! Map) return;
    final f = me['service_flags'];
    if (f is Map && f['services'] is Map) {
      _on.clear();
      (f['services'] as Map).forEach((k, v) => _on['$k'] = v != false);
    }
  }

  /// true unless the admin locked it
  static bool on(String key) => _on[key] != false;
}
