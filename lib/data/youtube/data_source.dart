import '../../core/cancellation.dart';
import 'models.dart';

/// The catalog boundary consumed by repositories and features. It can be
/// replaced with another compliant data provider without touching UI code.
abstract interface class YouTubeDataSource {
  Future<Page<Video>> searchVideos(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  });

  Future<Page<Channel>> searchChannels(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  });

  Future<Page<Playlist>> searchPlaylists(
    SearchQuery query, {
    required String regionCode,
    required String language,
    String? pageToken,
    RequestCanceller? canceller,
  });

  Future<Video> video(String id, {RequestCanceller? canceller});

  Future<List<Video>> videosByIds(List<String> ids, {RequestCanceller? canceller});

  Future<Channel> channel(String id, {RequestCanceller? canceller});

  Future<Page<Video>> channelUploads({
    required String channelId,
    String? uploadsPlaylistId,
    String? pageToken,
    RequestCanceller? canceller,
  });

  Future<Page<Video>> channelPopular(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  });

  Future<Page<Playlist>> channelPlaylists(
    String channelId, {
    String? pageToken,
    RequestCanceller? canceller,
  });

  Future<Page<Video>> popular({
    String? categoryId,
    String regionCode = 'US',
    String? pageToken,
    RequestCanceller? canceller,
  });

  Future<List<VideoCategory>> categories({
    String regionCode = 'US',
    RequestCanceller? canceller,
  });

  Future<Playlist> playlist(String id, {RequestCanceller? canceller});

  Future<Page<Video>> playlistVideos(
    String playlistId, {
    String? pageToken,
    RequestCanceller? canceller,
  });
}
