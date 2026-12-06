/// Feature flag: halaman Controller Health Check tampil di build produksi.
///
/// Bisa dinonaktifkan saat build eksplisit dengan
/// `--dart-define=CONTROLLER_HEALTH=false`.
const bool kControllerHealthEnabled =
    bool.fromEnvironment('CONTROLLER_HEALTH', defaultValue: true);
