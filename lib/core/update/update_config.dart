/// Fixed settings of the update check. Everything here is compiled into
/// published builds, so old versions keep using it for as long as they run.
library;

/// Identifies this app inside the signed update information.
const String kUpdateAppId = 'io.github.vusiif.ocmanager';

/// Official host used until signed update information names another one.
const String kDefaultUpdateHost = 'ocmanager.07211011.xyz';

const String kUpdateInfoPath = '/oc-manager/v1/latest.json';

/// Fallback copy of the same signed file, on a branch of its own so that it can
/// change without a release.
final Uri kGithubUpdateInfoUri = Uri.parse(
  'https://raw.githubusercontent.com/vusiif/oc_manager/update-info/latest.json',
);

const String kGithubReleasesPath = '/vusiif/oc_manager/releases/';

/// Ed25519 public keys (base64) whose signatures are accepted: the primary key
/// and the spare one. The private keys never leave the maintainer's hands.
///
/// While this list is empty the update check is switched off. Never put a test
/// key here.
const List<String> kUpdatePublicKeys = [];

Uri officialUpdateInfoUri(String host) => Uri.https(host, kUpdateInfoPath);
