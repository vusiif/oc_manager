/// Fixed settings of the update check. Everything here is compiled into
/// published builds, so old versions keep using it for as long as they run.
library;

/// Identifies this app inside the signed update information.
const String kUpdateAppId = 'io.github.vusiif.ocmanager';

/// Official host used until signed update information names another one.
const String kDefaultUpdateHost = 'icelolly.org';

const String kUpdateInfoPath = '/ocmanager/v1/latest.json';

/// Installers may also come from this subdomain of the official host.
String downloadMirrorHost(String officialHost) => 'dl.$officialHost';

/// Fallback copy of the same signed file, on a branch of its own so that it can
/// change without a release.
final Uri kGithubUpdateInfoUri = Uri.parse(
  'https://raw.githubusercontent.com/vusiif/oc_manager/update-info/latest.json',
);

const String kGithubReleasesPath = '/vusiif/oc_manager/releases/';

/// Ed25519 public keys (base64) whose signatures are accepted: the primary key
/// and the spare one. The private keys never leave the maintainer's hands.
///
/// Published versions only accept the keys they were built with, so replacing
/// one takes a release. With an empty list the update check is switched off.
/// Never put a test key here.
const List<String> kUpdatePublicKeys = [
  'c0AtS+J02L4UCFjYrkcU3VeNNu1jAy1aeUR9WgqRTGo=', // primary
  'DAbE/yzhCFnASMDMOWh+WdLsXKRofo2rroGc5EYZ7jQ=', // spare
];

Uri officialUpdateInfoUri(String host) => Uri.https(host, kUpdateInfoPath);
