import 'dart:convert';
import 'dart:io';

import 'package:patrik_mobile/link.dart';

Future<void> main() async {
  final data = jsonDecode(stdin.readLineSync()!);
  final l = Link('127.0.0.1', data['pin'], data['code'], 0);
  final bad = Link(l.host, 'bad-pin', l.key, 0);
  try {
    await bad.call('pair', {'version': 2});
    throw StateError('Pin failure');
  } on HandshakeException {
    stdout.writeln('Wrong pin rejected');
  }
  l.key = (await l.call('pair', {'version': 2}))['key'];
  final metrics = await l.call('status');
  if (metrics['ram'] is! num) throw StateError('Missing metrics');
  await l.call('disconnect');
  stdout.writeln('Paired, received metrics, disconnected');
}
