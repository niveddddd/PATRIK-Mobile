import 'dart:convert';
import 'dart:io';
import 'package:patrik_mobile/link.dart';
Future<void> main()async{
  final data=jsonDecode(stdin.readLineSync()!);
  final l=Link('127.0.0.1',data['pin'],'',0)..device='';
  await l.enroll(data['code'],null);
  await l.call('disconnect');
  final saved=Link('127.0.0.1',l.pin,'',0)..device=l.device;
  if((await saved.call('status'))['ram'] is! num){throw StateError('No telemetry');}
  stdout.writeln('Trusted resume succeeded');
  final watch=Stopwatch()..start();
  final response=await saved.call('open',{'app':'chrome'});
  stdout.writeln('${response["text"]} in ${watch.elapsedMilliseconds} ms');
  if(response['text']!='Launch requested for chrome'){exitCode=1;}
  await saved.call('disconnect');
}
