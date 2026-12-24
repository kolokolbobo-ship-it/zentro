import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../data/profile/local_profiles.dart';
import 'providers.dart';

@immutable
class ProfileState {
  const ProfileState({this.profile = const LocalProfile(), this.welcome = false});

  final LocalProfile profile;

  /// The first launch: the welcome is shown instead of the app.
  final bool welcome;
}

/// The nickname and picture of whoever uses Zentro on this device.
class ProfileController extends StateNotifier<ProfileState> {
  ProfileController(this._profiles, super.initial);

  final LocalProfiles _profiles;

  /// Runs before the first screen, so that no page sees a library that is
  /// still being put together.
  static Future<ProfileState> load(Database database) async {
    final LocalProfiles profiles = LocalProfiles(database);
    try {
      await profiles.retireAccounts();
      await LocalProfiles.forgetSession();
    } catch (error) {
      // Nothing has changed, and the next launch tries again.
      debugPrint('Accounts were not retired: $error');
    }
    try {
      return ProfileState(profile: await profiles.load(), welcome: !await profiles.welcomed());
    } catch (_) {
      // Whatever is wrong with the profile, the app itself must open.
      return const ProfileState();
    }
  }

  Future<void> edit({required String name, required String avatar, Uint8List? photo}) async {
    final LocalProfile next = LocalProfile(
      name: name.trim(),
      avatar: avatar,
      photo: avatar.startsWith('photo:') ? photo : null,
    );
    await _profiles.save(next);
    state = ProfileState(profile: next, welcome: state.welcome);
  }

  Future<void> leaveWelcome() async {
    await _profiles.setWelcomed();
    state = ProfileState(profile: state.profile);
  }
}

final Provider<ProfileState> initialProfileProvider = Provider<ProfileState>((Ref ref) => const ProfileState());

final StateNotifierProvider<ProfileController, ProfileState> profileProvider =
    StateNotifierProvider<ProfileController, ProfileState>(
      (Ref ref) => ProfileController(LocalProfiles(ref.watch(databaseProvider).db), ref.watch(initialProfileProvider)),
    );
