// Zentro site configuration — edit these two values for your repo.
// The download buttons resolve the latest GitHub Release automatically;
// nothing here is tied to a specific version.
window.ZENTRO_SITE = {
  // OWNER/REPO of the GitHub repository that publishes Releases.
  // While this still contains YOUR_USERNAME the site shows a
  // "release not published yet" state instead of fake links.
  repo: 'kolokolbobo-ship-it/zentro',

  // Asset matchers inside the latest release.
  assets: {
    android: /\.apk$/i,
    windowsSetup: /windows-setup\.exe$/i,
    windowsPortable: /windows-portable\.zip$/i,
  },
};
