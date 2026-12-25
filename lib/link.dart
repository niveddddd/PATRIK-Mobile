import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

typedef Json = Map<String, dynamic>;

class Link {
  final String host, pin;
  String key;
  int seq;
  Link(this.host, this.pin, this.key, this.seq);
  String? device;
  int expires = 0;
  Future<void>? refreshing;
  bool get trusted => device != null;
  String get fingerprint =>
      base64Decode(pin)
          .take(6)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join()
          .toUpperCase();

  static Future<Link> identify(String host) async {
    // Only learn the presented certificate. No secret is sent before the
    // user verifies its fingerprint against the local desktop dashboard.
    parse('P9|$host|${base64Encode(List.filled(32, 0))}|${"A" * 32}');
    final socket = await SecureSocket.connect(
      host,
      8780,
      context: SecurityContext(withTrustedRoots: false),
      onBadCertificate: (_) => true,
      timeout: const Duration(seconds: 5),
    );
    try {
      final cert = socket.peerCertificate;
      if (cert == null) {
        throw const HandshakeException();
      }
      return Link(host, base64Encode(sha256.convert(cert.der).bytes), '', 0)
        ..device = '';
    } finally {
      socket.destroy();
    }
  }

  Future<void> enroll(String code, String? google) async {
    key = code;
    final response = await _send('enroll', {'idToken': ?google});
    device = response['device'] as String;
    key = response['key'] as String;
    expires = response['expires'] as int;
  }

  Future<void> resume() async {
    final result = await _send('resume', {}, authorization: device);
    key = result['key'] as String;
    expires = result['expires'] as int;
  }

  static Link parse(String value) {
    final fields = value.split('|');
    if (fields.length != 4 || !const ['P9', 'P10'].contains(fields.first)) {
      throw const FormatException();
    }
    final ip = InternetAddress.tryParse(fields[1]);
    if (ip == null || ip.type != InternetAddressType.IPv4) {
      throw const FormatException();
    }
    final b = ip.rawAddress;
    if (!(b[0] == 10 ||
        b[0] == 192 && b[1] == 168 ||
        b[0] == 172 && b[1] >= 16 && b[1] < 32 ||
        b[0] == 100 && b[1] >= 64 && b[1] <= 127)) {
      throw const FormatException();
    }
    if (base64Decode(fields[2]).length != 32 ||
        !RegExp(r'^[A-Za-z0-9_-]{32,64}$').hasMatch(fields[3])) {
      throw const FormatException();
    }
    final l = Link(ip.address, fields[2], fields[3], 0);
    if (fields.first == 'P10') {
      l.device = fields[3];
      l.key = '';
    }
    return l;
  }

  String get stored =>
      trusted ? 'P10|$host|$pin|$device' : 'P9|$host|$pin|$key';
  Future<Json> call(String command, [Json args = const {}]) async {
    if (trusted &&
        expires < DateTime.now().millisecondsSinceEpoch ~/ 1000 + 20) {
      await (refreshing ??= resume().whenComplete(() {
        refreshing = null;
      }));
    }
    try {
      return await _send(command, args);
    } on HttpException {
      if (trusted && command == 'status') {
        await (refreshing ??= resume().whenComplete(() {
          refreshing = null;
        }));
        return _send(command, args);
      }
      rethrow;
    }
  }

  Future<Json> _send(String command, Json args, {String? authorization}) async {
    final now = DateTime.now();
    final serial = now.microsecondsSinceEpoch;
    seq = serial > seq ? serial : seq + 1;
    final body = utf8.encode(
      jsonEncode({
        ...args,
        'cmd': command,
        'seq': seq,
        'ts': now.millisecondsSinceEpoch ~/ 1000,
      }),
    );
    bool valid(X509Certificate c) =>
        base64Encode(sha256.convert(c.der).bytes) == pin;
    final socket = await SecureSocket.connect(
      host,
      trusted ? 8780 : 8779,
      context: SecurityContext(withTrustedRoots: false),
      onBadCertificate: valid,
      timeout: const Duration(seconds: 5),
    );
    try {
      if (socket.peerCertificate == null || !valid(socket.peerCertificate!)) {
        throw const HandshakeException();
      }
      socket.add(
        ascii.encode(
          'POST /link HTTP/1.0\r\nHost: $host:${trusted ? 8780 : 8779}\r\nAuthorization: ${authorization ?? key}\r\nContent-Type: application/json\r\nContent-Length: ${body.length}\r\nConnection: close\r\n\r\n',
        ),
      );
      socket.add(body);
      await socket.flush();
      final response = await utf8.decoder
          .bind(socket)
          .join()
          .timeout(
            Duration(
              seconds: command == 'ai'
                  ? 100
                  : command == 'pair'
                  ? 90
                  : 12,
            ),
          );
      final result = jsonDecode(response.split('\r\n\r\n').last) as Json;
      if (result.containsKey('error')) {
        throw HttpException(result['error'].toString());
      }
      return result;
    } finally {
      socket.destroy();
    }
  }
}
