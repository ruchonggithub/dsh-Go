import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The self-hosted DSH Remote server's certificate, copied from the
/// ds-harness-remote fork (apps/android/assets/dsh-local-ca.crt). The server at
/// https://app.home.ruchong.icu:13080 presents this self-signed certificate
/// (SAN: app.home.ruchong.icu, home.ruchong.icu, 10.0.0.213; valid to
/// 2036-11-12). That client trusts it only for those hosts.
///
/// DSH Remote speaks HTTPS/WebSocket through dart:io, where Android's
/// network_security_config does not apply, so the trust is pinned here: only
/// this exact certificate is accepted when normal validation fails. Every
/// other certificate keeps the normal system validation.
///
/// Rotating the server certificate means updating this PEM and rebuilding the
/// APK.
const String relayServerCertificatePem = '''
-----BEGIN CERTIFICATE-----
MIIDWjCCAkKgAwIBAgIUWwCt6wwPwQ/81G6BW17dJdr/E+UwDQYJKoZIhvcNAQEL
BQAwHzEdMBsGA1UEAwwUYXBwLmhvbWUucnVjaG9uZy5pY3UwHhcNMjYxMTE1MTM1
NDQyWhcNMzYxMTEyMTM1NDQyWjAfMR0wGwYDVQQDDBRhcHAuaG9tZS5ydWNob25n
LmljdTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBALBlPOg7bh9aBZhk
BHoOviR749zgr84GUEmZfK2HV5BhgGLg4j3uJMXYFgc32EQLqG2BZ1WSRKj0G8qR
9Ug5fDuUgzGZUS5OQguDde5XjShfTfVkZpOIjKBljrJq93aA0WqvJEUlV8LcoNwj
7TgMflqY94o20rUgyCkXuxzagQdOY63MZx3AsOL7o/AB6Nr4idVU5KhalYBn+p1r
u2vcMio9/H6aVb+bOrBnL2Z9sOJViOVl6n5C/lTKvd2DK+WDLSAmEViizGiG4i0P
GE4r8j6PxQg6Z9P1TPlVYc4819TBcCJELt1UzRmiuXqR6Z1TIyUFECyYkAm70ooT
9Cgo0ksCAwEAAaOBjTCBijAdBgNVHQ4EFgQUeXwY+JC41R5VMemNdAQelDapsaow
HwYDVR0jBBgwFoAUeXwY+JC41R5VMemNdAQelDapsaowDwYDVR0TAQH/BAUwAwEB
/zA3BgNVHREEMDAughRhcHAuaG9tZS5ydWNob25nLmljdYIQaG9tZS5ydWNob25n
LmljdYcECgAA1TANBgkqhkiG9w0BAQsFAAOCAQEAMM2Ewoq+V044txArCVGzolMf
ig1ZGKWAQ6lwahtLKogBYds0r9mwsh1isTIzEEerB28kXlcE3YQg/X0tbQec1FM1
PgNIn/eT4cXMv5a2Q0rGVwUo3VpZ/B+YecUuqIyErioHtUHwRZ2bA0ZDucqH8zKf
ZyxTa6uM36F6ndwRabubFKLqG2fe1/t4Qg2j3XnRkrUdo4U/eIK/EdQnLt/cv1Gf
cKsQLdJyWmmTIENwEc7uVIYr/X0XXndZve4mi9qEzg1NHsphN5G/oS9WZt+qspHz
kGRaBJr8NB9NtrDNERNhxV431NaQpkahCYwFW91YFGIRCQBMt2Hzl984Q4X4SA==
-----END CERTIFICATE-----
''';

final Uint8List _pinnedDer = _decodeCertificatePem(relayServerCertificatePem);

Uint8List _decodeCertificatePem(String pem) => base64Decode(
  pem
      .replaceAll(RegExp(r'-----[^-]+-----'), '')
      .replaceAll(RegExp(r'\s+'), ''),
);

/// The pinned certificate's DER encoding (also used by tests).
Uint8List get pinnedRelayServerCertificateDer => _pinnedDer;

/// Whether [der] is exactly the pinned server certificate.
bool isTrustedRelayServerCertificateDer(Uint8List der) {
  if (der.length != _pinnedDer.length) return false;
  for (var i = 0; i < der.length; i++) {
    if (der[i] != _pinnedDer[i]) return false;
  }
  return true;
}

bool _acceptPinnedRelayCertificate(X509Certificate certificate, String host, int port) =>
    isTrustedRelayServerCertificateDer(certificate.der);

final HttpClient _trustedRelayClient = HttpClient()
  ..connectionTimeout = const Duration(seconds: 10)
  ..badCertificateCallback = _acceptPinnedRelayCertificate;

/// The shared client for DSH Remote login/health calls and its WebSockets. It
/// trusts the pinned self-hosted server certificate above and nothing else.
HttpClient get trustedRelayHttpClient => _trustedRelayClient;

/// Opens a DSH Remote WebSocket (`wss://...`) with the pinned trust. The
/// timeout handling mirrors dsh_remote's private default connector: a socket
/// that arrives after the timeout is closed rather than leaked.
Future<WebSocket> connectTrustedRelaySocket(Uri url, Duration timeout) {
  var expired = false;
  final opening = WebSocket.connect(
    url.toString(),
    customClient: _trustedRelayClient,
  ).then((socket) {
    if (expired) {
      unawaited(socket.close(WebSocketStatus.normalClosure).catchError((Object _) {}));
    }
    return socket;
  });
  return opening.timeout(
    timeout,
    onTimeout: () {
      expired = true;
      throw TimeoutException('Future not completed', timeout);
    },
  );
}
