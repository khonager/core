import 'package:basic_utils/basic_utils.dart' show CryptoUtils, X509Utils;

/// New local TLS identity. No external binary, files, or external trust roots.
/// Only the legacy receiver may persist this pair, via its secure vault.
({String certificate, String privateKey}) newLocalCertificate() {
  final pair = CryptoUtils.generateEcKeyPair();
  final csr = X509Utils.generateEccCsrPem(
    {'CN': 'Core LAN'},
    pair.privateKey as dynamic,
    pair.publicKey as dynamic,
  );
  return (
    certificate: X509Utils.generateSelfSignedCertificate(
      pair.privateKey,
      csr,
      365,
    ),
    privateKey: CryptoUtils.encodeEcPrivateKeyToPem(pair.privateKey as dynamic),
  );
}
