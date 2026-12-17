/// Returns whether server-backed destinations can safely be shown in More.
///
/// A saved API client may exist even when its first connection check failed.
/// Both a client and a confirmed connection are required.
bool shouldShowMoreServerModules({
  required bool hasApiClient,
  required bool connectionReady,
}) {
  return hasApiClient && connectionReady;
}

/// Whether a navigation destination is implemented by the embedded Android
/// service slice. Other destinations remain available to the full RHM server.
bool isModuleAvailableInRuntime(
  String module, {
  required bool embeddedAndroidRuntime,
}) {
  if (!embeddedAndroidRuntime) return true;
  const embeddedModules = <String>{
    'projects',
    'tasks',
    'memories',
    'voice',
    'audio-library',
    'settings',
    'android-runtime',
    'data-backup',
    'activity',
    'agents',
    'files',
  };
  return embeddedModules.contains(module);
}
