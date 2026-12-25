import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'link.dart';

void main() => runApp(const Patrik());
const mint = Color(0xff71f3d2);
const googleClient = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
const pages = [
  'Home',
  'AI chat',
  'Voice assistant',
  'Agent mode',
  'Remote desktop',
  'Keyboard',
  'Touchpad',
  'Applications',
  'Files',
  'System diagnostics',
  'Network diagnostics',
  'Power',
  'Audio & media',
  'Command centre',
  'Routines',
  'Personal memory',
  'Projects',
  'Notifications',
  'Task history',
  'Security & pairing',
  'Settings',
  'Phone diagnostics',
];

class Patrik extends StatelessWidget {
  const Patrik({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PATRIK',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xff091321),
      colorScheme: ColorScheme.fromSeed(
        seedColor: mint,
        brightness: Brightness.dark,
        primary: mint,
        surface: const Color(0xff142437),
      ),
    ),
    home: const Console(),
  );
}

class Console extends StatefulWidget {
  const Console({super.key});
  @override
  State<Console> createState() => _ConsoleState();
}

class _ConsoleState extends State<Console> with WidgetsBindingObserver {
  final store = const FlutterSecureStorage();
  final input = TextEditingController();
  final events = <String>[];
  Link? link;
  Json? stats;
  Uint8List? frame;
  int page = 0;
  String message = '', reply = '';
  bool busy = false,
      live = false,
      foreground = true,
      low = false,
      googleReady = false,
      checking = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      autoUnlock();
    });
    timer = Timer.periodic(const Duration(seconds: 6), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    input.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      live = false;
      frame = null;
    }
    if (state == AppLifecycleState.resumed && locked && !busy) {
      locked = false;
      autoUnlock();
    }
    if (state == AppLifecycleState.paused && link != null) {
      locked = true;
      link = null;
      stats = null;
      reply = '';
      input.clear();
    }
    if (mounted) setState(() {});
  }

  bool locked = false;
  Future<void> autoUnlock() async {
    try {
      final saved = await store.containsKey(key: 'session');
      if (mounted && foreground && !busy && link == null && saved) {
        await connect(restore: true);
      }
    } catch (_) {
      note('Use device security to unlock your saved phone session.');
    }
  }

  Future<String?> ask(String title, String help, {int? digits}) async {
    String value = '';
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(help),
            TextField(
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              maxLength: digits ?? 15,
              onChanged: (v) => value = v.trim(),
              onSubmitted: (v) => Navigator.pop(dialog, v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, value),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Future<Link?> identifyLaptop() async {
    final ip = await ask(
      'Laptop address',
      'On Windows, open Remote Control and select Pair without QR. Enter the private address shown.',
    );
    if (ip == null) return null;
    final l = await Link.identify(ip);
    if (!mounted) return null;
    final match = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Check your laptop'),
        content: Text(
          'Security number\n${l.fingerprint}\n\nContinue only if this exact number appears on your Windows dashboard.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Numbers match'),
          ),
        ],
      ),
    );
    return match == true ? l : null;
  }

  void note(String text) {
    if (mounted) setState(() => message = text);
  }

  Future<void> refresh() async {
    final l = link;
    if (!foreground || checking || l == null || live || busy) return;
    checking = true;
    try {
      final data = await l.call('status');
      if (mounted && link == l) setState(() => stats = data);
    } catch (_) {
      if (mounted && link == l) setState(() => stats = null);
    } finally {
      checking = false;
    }
  }

  Future<void> connect({
    bool google = false,
    bool restore = false,
    bool trusted = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (!await LocalAuthentication().authenticate(
        localizedReason: 'Unlock PATRIK remote controls',
        persistAcrossBackgrounding: true,
      )) {
        return;
      }
      if (restore) {
        final saved = await store.read(key: 'session');
        if (saved == null) {
          note('No saved session. Choose Pair without QR.');
          return;
        }
        final l = Link.parse(saved);
        final data = await l.call('status');
        if (mounted && foreground) {
          setState(() {
            link = l;
            stats = data;
            page = 0;
          });
        }
        return;
      }
      final newPhone = trusted || google ? await identifyLaptop() : null;
      if ((trusted || google) && newPhone == null) return;
      String? token;
      if (google) {
        final g = GoogleSignIn.instance;
        if (!googleReady) {
          await g.initialize(serverClientId: googleClient);
          googleReady = true;
        }
        token = (await g.authenticate()).authentication.idToken;
        if (token == null) {
          note('Google did not return an ID token.');
          return;
        }
      }
      if (!mounted) return;
      final Link l;
      if (newPhone != null) {
        l = newPhone;
        final code = google
            ? ''
            : await ask(
                'One-time code',
                'Enter the eight digits shown on your laptop.',
                digits: 8,
              );
        if (code == null) return;
        if (!google && !RegExp(r'^[0-9]{8}$').hasMatch(code)) {
          note('Enter all eight digits.');
          return;
        }
        await l.enroll(code, token);
      } else {
        final raw = await Navigator.push<String>(
          context,
          MaterialPageRoute(builder: (_) => const Scanner()),
        );
        if (raw == null) return;
        l = Link.parse(raw);
        note('Confirm this temporary session in PATRIK Link on Windows.');
        final response = await l.call('pair', {'version': 2});
        l.key = response['key'] as String;
      }
      await store.write(key: 'session', value: l.stored);
      if (mounted && foreground) {
        setState(() {
          link = l;
          page = 0;
          message = '';
        });
      }
    } on FormatException {
      note('Use the private address or QR shown on the laptop.');
    } on HttpException {
      note(
        'Access denied or expired. Check the laptop pairing window, code and clock.',
      );
    } catch (_) {
      note(
        'Could not unlock or connect. Check device security, Wi-Fi and the laptop session.',
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refresh();
      }
    }
  }

  Future<void> stop() async {
    final l = link;
    setState(() {
      live = false;
      frame = null;
      stats = null;
      link = null;
      reply = '';
      message = 'Disconnected';
      events.clear();
      input.clear();
    });
    if (l?.trusted != true) {
      await store.delete(key: 'session');
    }
    try {
      await l?.call('disconnect');
    } catch (_) {
      note('Phone locked. End the session in PATRIK Link on Windows.');
    }
  }

  void go(int n) {
    setState(() {
      page = n;
      live = false;
      frame = null;
      reply = '';
      input.clear();
    });
  }

  Future<void> run(String cmd, [Json args = const {}]) async {
    final l = link;
    if (l == null || busy) return;
    setState(() {
      busy = true;
      reply = 'Working…';
    });
    try {
      final result = await l.call(cmd, args);
      if (!mounted || link != l) return;
      setState(() {
        reply = result['text']?.toString() ?? result.toString();
        events.insert(0, '${TimeOfDay.now().format(context)}  ·  $cmd');
        if (events.length > 100) events.removeLast();
      });
    } catch (_) {
      if (mounted && link == l) {
        setState(
          () => reply =
              'Request unavailable, denied or expired. Check the laptop.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> preview() async {
    final l = link;
    if (l == null || live) return;
    setState(() => live = true);
    while (mounted && foreground && link == l && live) {
      try {
        final data = await l.call('frame', {'low': low});
        if (!mounted || link != l || !live) return;
        setState(() => frame = base64Decode(data['image']));
      } catch (_) {
        if (mounted) {
          setState(() {
            live = false;
            frame = null;
            reply = 'Preview paused. Check laptop access.';
          });
        }
        break;
      }
      await Future<void>.delayed(Duration(milliseconds: low ? 450 : 180));
    }
  }

  void launch() {
    final text = input.text.trim();
    final q = text.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    const apps = {
      'open chrome': 'chrome',
      'open edge': 'edge',
      'open paint': 'paint',
      'open explorer': 'explorer',
      'open vs code': 'vscode',
      'open calculator': 'calculator',
      'open notepad': 'notepad',
    };
    if (apps.containsKey(q)) {
      run('open', {'app': apps[q]});
    } else if (q.startsWith('search for ')) {
      run('search', {'text': text.substring(11)});
    } else if (q == 'check ram usage') {
      run('diagnose', {'topic': 'ram'});
    } else if (q == 'increase volume') {
      run('media', {'action': 'up'});
    } else {
      setState(
        () => reply = 'Available here: Open Chrome, VS Code, Calculator or Notepad, Search for …, Check RAM usage, Increase volume.',
      );
    }
  }

  Widget action(String label, VoidCallback? fn) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
    child: FilledButton.tonal(onPressed: fn, child: Text(label)),
  );
  Widget get orb => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 850),
    curve: Curves.easeOutCubic,
    builder: (_, v, child) => Transform.rotate(
      angle: (1 - v) * 2,
      child: Transform.scale(scale: .65 + .35 * v, child: child),
    ),
    child: Center(
      child: Container(
        width: 120,
        height: 120,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: mint),
          gradient: const RadialGradient(
            colors: [Color(0xff236e84), Color(0xff0c2034)],
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x3371f3d2), blurRadius: 45),
          ],
        ),
        child: const Icon(Icons.graphic_eq_rounded, size: 55, color: mint),
      ),
    ),
  );
  Widget get login => ListView(
    padding: const EdgeInsets.all(28),
    children: [
      const SizedBox(height: 65),
      orb,
      const SizedBox(height: 32),
      const Text(
        'PATRIK',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 33,
          fontWeight: FontWeight.w700,
          letterSpacing: 7,
        ),
      ),
      const Text('Your Windows companion', textAlign: TextAlign.center),
      const SizedBox(height: 38),
      FilledButton.icon(
        onPressed: busy ? null : () => connect(restore: true),
        icon: const Icon(Icons.fingerprint),
        label: const Text('Unlock saved session'),
      ),
      action('Pair without QR', busy ? null : () => connect(trusted: true)),
      action('Pair with laptop QR', busy ? null : () => connect()),
      action(
        'Sign in with Google',
        busy || googleClient.isEmpty ? null : () => connect(google: true),
      ),
      if (googleClient.isEmpty)
        const Text(
          'Google needs a configured Android and web client ID.',
          textAlign: TextAlign.center,
        ),
      const SizedBox(height: 18),
      Text(message),
      if (busy) const LinearProgressIndicator(),
    ],
  );
  List<Widget> content() {
    switch (page) {
      case 0:
      case 9:
      case 11:
        return [
          if (page == 0)
            Wrap(
              children: [
                for (final e in {
                  'chrome': 'Chrome',
                  'vscode': 'VS Code',
                  'notepad': 'Notepad',
                  'calculator': 'Calculator',
                }.entries)
                  action(
                    e.value,
                    busy ? null : () => run('open', {'app': e.key}),
                  ),
                action('All apps', () => go(7)),
              ],
            )
          else
            orb,
          const SizedBox(height: 25),
          if (stats == null)
            const Text('Waiting for your laptop…')
          else
            for (final e in {
              'cpu': 'CPU · %',
              'ram': 'Memory · %',
              'battery': 'Battery · %',
              'free': 'Storage free · GB',
              'uptime': 'Uptime · h',
              'plugged': 'Plugged in',
            }.entries)
              Card(
                child: ListTile(
                  title: Text(e.value),
                  trailing: Text(
                    '${stats![e.key] ?? "Unavailable"}',
                    style: const TextStyle(color: mint, fontSize: 19),
                  ),
                ),
              ),
          if (page == 11)
            const Text('Remote shutdown and restart unavailable.'),
          action('Refresh', refresh),
        ];
      case 1:
      case 3:
      case 5:
      case 13:
        return [
          TextField(
            controller: input,
            maxLength: page == 5 ? 250 : 1500,
            decoration: InputDecoration(
              labelText: page == 5
                  ? 'Text for Notepad or Word'
                  : page == 1
                  ? 'Ask local AI'
                  : 'Open Chrome or search for …',
              border: const OutlineInputBorder(),
            ),
          ),
          action(
            page == 5
                ? 'Type text'
                : page == 1
                ? 'Send'
                : 'Launch agent',
            busy
                ? null
                : () {
                    if (page == 1 || page == 5) {
                      run(page == 1 ? 'ai' : 'text', {'text': input.text});
                    } else {
                      launch();
                    }
                  },
          ),
          if (page == 3) ...[
            action('Live preview', () => go(4)),
            action('Manual control', () => go(6)),
          ],
        ];
      case 4:
        return [
          if (frame != null)
            InteractiveViewer(
              maxScale: 5,
              child: GestureDetector(
                onTapUp: (d) {
                  final box = d.localPosition;
                  final size = previewKey.currentContext?.size;
                  if (size != null) {
                    run('click', {
                      'x': box.dx / size.width,
                      'y': box.dy / size.height,
                    });
                  }
                },
                child: Image.memory(
                  frame!,
                  key: previewKey,
                  gaplessPlayback: true,
                  width: double.infinity,
                ),
              ),
            ),
          action(
            live ? 'Stop preview' : 'Start preview',
            live
                ? () {
                    setState(() {
                      live = false;
                      frame = null;
                    });
                  }
                : preview,
          ),
          SwitchListTile(
            value: low,
            title: const Text('Save bandwidth'),
            onChanged: (v) => setState(() => low = v),
          ),
          action('Touchpad', () => go(6)),
        ];
      case 6:
        return [
          GestureDetector(
            onPanUpdate: (d) {
              if (!busy) {
                run('move', {
                  'dx': (d.delta.dx * 4).round(),
                  'dy': (d.delta.dy * 4).round(),
                });
              }
            },
            child: Container(
              height: 260,
              color: const Color(0xff152d44),
              child: const Center(child: Text('Drag to move the pointer')),
            ),
          ),
          action('Scroll up', () => run('scroll', {'amount': 3})),
          action('Scroll down', () => run('scroll', {'amount': -3})),
          action('Tap in live preview', () => go(4)),
        ];
      case 7:
        return [
          for (final app in [
            'chrome',
            'vscode',
            'calculator',
            'notepad',
            'edge',
            'paint',
            'explorer',
          ])
            action('Open $app', () => run('open', {'app': app})),
          action('Top memory users', () => run('diagnose', {'topic': 'ram'})),
        ];
      case 10:
        return [
          action(
            'Run network diagnostics',
            () => run('diagnose', {'topic': 'network'}),
          ),
        ];
      case 12:
        return [
          for (final a in ['play', 'next', 'previous', 'up', 'down', 'mute'])
            action(a.toUpperCase(), () => run('media', {'action': a})),
        ];
      case 16:
        return [
          action('List laptop projects', () => run('projects')),
          for (final e in [
            'Attendance',
            'Eye care',
            'Health Analyzer',
            'Internship Finder',
            'Chatbot',
          ].asMap().entries)
            action('Check ${e.value}', () => run('check', {'index': e.key})),
        ];
      case 18:
        return [
          if (events.isEmpty)
            const Text('No completed requests in this session.'),
          for (final e in events) ListTile(title: Text(e)),
        ];
      case 19:
        return [
          const Text(
            'Pinned TLS · local device authentication\nDisconnect locks the app. Revoke persistent access on your laptop.',
          ),
          action('Disconnect', stop),
          if (link?.trusted == true)
            action('Forget this laptop', () async {
              await store.delete(key: 'session');
              await stop();
              note('Device forgotten. Revoke phone in the Windows dashboard.');
            }),
        ];
      case 20:
        return [
          SwitchListTile(
            title: const Text('Save bandwidth'),
            value: low,
            onChanged: (v) => setState(() => low = v),
          ),
        ];
      case 21:
        return [
          Text(Platform.operatingSystemVersion),
          Text('Processors: ${Platform.numberOfProcessors}'),
        ];
      default:
        return [
          Text('${pages[page]} is unavailable through this mobile bridge.'),
        ];
    }
  }

  final previewKey = GlobalKey();
  @override
  Widget build(BuildContext context) {
    if (link == null) return Scaffold(body: SafeArea(child: login));
    return Scaffold(
      appBar: AppBar(
        title: Text(stats == null ? 'PATRIK · Offline' : 'PATRIK · Connected'),
        actions: [
          IconButton(
            tooltip: 'Stop and disconnect phone',
            icon: const Icon(Icons.stop_circle, color: Colors.redAccent),
            onPressed: stop,
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              for (final e in pages.asMap().entries)
                ListTile(
                  selected: e.key == page,
                  title: Text(e.value),
                  onTap: () {
                    Navigator.pop(context);
                    go(e.key);
                  },
                ),
            ],
          ),
        ),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: ListView(
          key: ValueKey(page),
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              pages[page],
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 18),
            ...content(),
            if (busy) const LinearProgressIndicator(),
            SelectableText(reply),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: [0, 1, 3, 4].contains(page)
            ? [0, 1, 3, 4].indexOf(page)
            : 0,
        onDestinationSelected: (n) => go([0, 1, 3, 4][n]),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.chat_outlined), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.bolt), label: 'Agent'),
          NavigationDestination(
            icon: Icon(Icons.desktop_windows),
            label: 'Screen',
          ),
        ],
      ),
    );
  }
}

class Scanner extends StatefulWidget {
  const Scanner({super.key});
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  bool found = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan PATRIK Link QR')),
    body: MobileScanner(
      onDetect: (capture) {
        for (final b in capture.barcodes) {
          if (!found && b.rawValue?.startsWith('P9|') == true) {
            found = true;
            Navigator.pop(context, b.rawValue);
          }
        }
      },
    ),
  );
}
