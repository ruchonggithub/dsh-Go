import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dsh_app/remote/relay/relay_server_trust.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the pinned certificate is the self-hosted server certificate', () {
    final der = pinnedRelayServerCertificateDer;
    expect(
      sha256.convert(der).toString(),
      '16cb23c6856694c4a2c894286e64bcf249eb1a28cff58702e1693cdfeda48ca8',
    );
    expect(isTrustedRelayServerCertificateDer(der), isTrue);
  });

  test('a different certificate is not trusted', () {
    final der = Uint8List.fromList(pinnedRelayServerCertificateDer)..[0] ^= 1;
    expect(isTrustedRelayServerCertificateDer(der), isFalse);
    expect(isTrustedRelayServerCertificateDer(Uint8List(0)), isFalse);
  });

  test('the pinned PEM loads as a trust anchor', () {
    final context = SecurityContext()
      ..setTrustedCertificatesBytes(utf8.encode(relayServerCertificatePem));
    expect(context, isNotNull);
  });
}
