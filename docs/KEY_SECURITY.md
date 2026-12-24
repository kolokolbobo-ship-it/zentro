> Historical: the app no longer uses an API key of its own. Secrets of the
> optional account server (Google client secret, SMTP password, master key)
> exist only in that server's environment. See [ACCOUNT.md](ACCOUNT.md).

# API key model (client-only, no backend)

Windows and Android call the YouTube Data API directly.

## Where the key lives

| Stage | Location | Committed? |
| --- | --- | --- |
| Developer machine | `YOUTUBE_API_KEY` environment variable | No |
| CI | GitHub Actions repository secret `YOUTUBE_API_KEY` | No |
| Build | `--dart-define=ZENTRO_YOUTUBE_API_KEY=...` | No |
| Runtime | Compiled constant in the app binary | — |
| Backups / SQLite / logs | Never written | No |

`lib/data/security/builtin_key.dart` contains only
`String.fromEnvironment('ZENTRO_YOUTUBE_API_KEY')`. There is no literal key in
the repository. `grep` for `AIza` returns nothing.

## Rotation

1. Restrict the new key to **YouTube Data API v3** in Google Cloud.
2. Update the GitHub secret.
3. Run the build workflow and publish the new binaries.
4. The old key can be deleted after the update is adopted.

No Dart, Gradle, or CMake change is needed. This is why the key is injected at
compile time rather than embedded as an editable setting.

## What protection is realistic

A client-only app cannot hide a secret. The key is recoverable from the EXE or
APK. Do not describe this as secure storage of the key; the secure stores in the
app are used for a user override, not for the shipped key (which is compiled in).

Mitigations that actually help:

- API restriction to YouTube Data API v3 only
- quota monitoring and alerting in Google Cloud
- fast rotation when abuse appears
- the local quota guard (a UX guard, not a security boundary)

The app does not ask people to create their own key. A build without the define
shows a build-configuration page with instructions for developers.

## Request path

```
UI -> CatalogRepository/SearchController -> YouTubeDataSource
   -> YouTubeApiClient (retry, error mapping, quota reservation)
   -> https://www.googleapis.com/youtube/v3
```

Only metadata goes through the Data API. Video bytes never do: playback uses the
custom MediaKit/libmpv player, with stream URLs resolved by the playback source layer.
