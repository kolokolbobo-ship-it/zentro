import '../../core/constants.dart';
import '../../core/l10n/app_strings.dart';

/// Topic ids in the order the translations list them.
const List<String> topicIds = <String>[
  'music', 'gaming', 'news', 'movies', 'sports', 'comedy', 'science', 'tech',
];

/// Name of a topic in the interface language. [fallback] covers topics this
/// version does not know, for example from an older database.
String topicTitle(AppStrings strings, String id, [String fallback = '']) {
  final int index = topicIds.indexOf(id);
  if (index >= 0) return strings.topicNames[index];
  return fallback.isNotEmpty ? fallback : id;
}

String regionTitle(AppStrings strings, String code) {
  final int index = supportedRegions.indexOf(code);
  return index >= 0 ? strings.regionNames[index] : code;
}
