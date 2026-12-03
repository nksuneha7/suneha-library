class FeatureFlagModel {
  final String key;
  final String title;
  final bool enabled;

  const FeatureFlagModel({
    required this.key,
    required this.title,
    required this.enabled,
  });
}
