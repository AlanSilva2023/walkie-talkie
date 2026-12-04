import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, Platform, Process, ProcessSignal;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:web_socket_channel/io.dart';

/// URL do servidor WebSocket do backend (ajuste para o IP do VPS se rodar
/// em outro aparelho). No mesmo VPS, 127.0.0.1 funciona.
const String _defaultWsUrl = 'ws://162.35.27.25:4040/ws';

void main() {
  runApp(const WalkieApp());
}

class WalkieApp extends StatelessWidget {
  const WalkieApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WalkieTalkie',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0E6E6E),
      ),
      home: const LoginPage(),
    );
  }
}

/// Tela de entrada: digita nome e URL do servidor, depois entra na sala.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _nameCtrl = TextEditingController(text: 'tio patinhas');
  final _urlCtrl = TextEditingController(text: _defaultWsUrl);
  bool _connecting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    final name = _nameCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    if (name.isEmpty || url.isEmpty) return;

    setState(() => _connecting = true);

    // Solicita permissão de microfone antes de entrar.
    await Permission.microphone.request();

    if (!mounted) return;
    setState(() => _connecting = false);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TalkPage(wsUrl: url, myName: name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_calling, size: 80, color: Colors.teal),
                const SizedBox(height: 24),
                const Text(
                  'WalkieTalkie',
                  style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text('Digite seu nome e entre na sala'),
                const SizedBox(height: 24),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Seu nome',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'URL do servidor WebSocket',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.link),
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _connecting ? null : _enter,
                    icon: _connecting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.power_settings_new),
                    label: const Text('ENTRAR NA SALA',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sala de conversa: botão pressionar-para-falar, lista de usuários e áudio.
class TalkPage extends StatefulWidget {
  final String wsUrl;
  final String myName;
  const TalkPage({super.key, required this.wsUrl, required this.myName});

  @override
  State<TalkPage> createState() {
    return _TalkPageState();
  }
}

class _TalkPageState extends State<TalkPage> {
  IOWebSocketChannel? _channel;
  bool _connected = false;
  String _status = 'Conectando...';

  final Map<String, String> _users = {}; // id -> nome
  String? _myId;

  Process? _recordingProcess;
  String? _recordPath;
  bool _isTalking = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final channel = IOWebSocketChannel.connect(Uri.parse(widget.wsUrl));
      _channel = channel;

      channel.stream.listen(
        (message) {
          if (message is String) {
            _handleText(message);
          } else if (message is List<int>) {
            _playAudio(Uint8List.fromList(message));
          }
        },
        onDone: () {
          if (!mounted) return;
          setState(() {
            _connected = false;
            _status = 'Desconectado';
          });
        },
        onError: (e) {
          if (!mounted) return;
          setState(() {
            _connected = false;
            _status = 'Erro de conexão';
          });
        },
        cancelOnError: false,
      );

      // Aguarda um pouco para o canal estar pronto, então entra na sala.
      await Future.delayed(const Duration(milliseconds: 400));
      if (!mounted || _channel == null) return;
      _channel!.sink.add(jsonEncode({
        'type': 'join',
        'name': widget.myName,
      }));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _status = 'Erro ao conectar';
      });
    }
  }

  void _handleText(String text) {
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      final type = data['type'] as String?;
      if (!mounted) return;

      if (type == 'joined') {
        _myId = data['id'] as String?;
        _connected = true;
        final users = (data['users'] as List? ?? [])
            .map((e) => e as Map)
            .where((e) => e['id'] != _myId)
            .map((e) => MapEntry(e['id'] as String, e['name'] as String))
            .toList();
        setState(() {
          _users.addAll(Map.fromEntries(users));
          _status = 'Conectado — ${_users.length} outro(s) na sala';
        });
      } else if (type == 'left') {
        setState(() {
          _users.remove(data['id']);
          _status = 'Conectado — ${_users.length} outro(s) na sala';
        });
      }
    } catch (_) {
      // ignora
    }
  }

  /// Começa a gravar áudio (WAV) enquanto o botão está pressionado.
  Future<void> _startTalking() async {
    if (_connected == false || _channel == null || _isTalking) return;

    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      setState(() => _status = 'Microfone não autorizado');
      return;
    }

    try {
      final dir = await getTemporaryDirectory();
      _recordPath = '${dir.path}/walkie_${DateTime.now().millisecondsSinceEpoch}.wav';

      // arecord grava WAV estéreo 16-bit 44.1kHz. Ao receber SIGINT finaliza
      // o cabeçalho corretamente, gerando um arquivo WAV válido.
      _recordingProcess = await Process.start(
        'arecord',
        ['-f', 'cd', '-t', 'wav', _recordPath!],
      );

      setState(() {
        _isTalking = true;
        _status = 'Falando... solte para parar';
      });
    } catch (e) {
      setState(() => _status = 'Erro ao iniciar gravação');
    }
  }

  /// Para a gravação, envia o WAV gravado para a sala e limpa.
  Future<void> _stopTalking() async {
    if (!_isTalking) return;
    _isTalking = false;

    try {
      await _recordingProcess?.kill(ProcessSignal.sigint);
      await _recordingProcess?.exitCode;
    } catch (_) {}
    _recordingProcess = null;

    if (_recordPath != null) {
      try {
        final bytes = File(_recordPath!).readAsBytesSync();
        if (_channel != null && bytes.length > 100) {
          _channel!.sink.add(bytes);
        }
        await File(_recordPath!).delete();
      } catch (_) {}
      _recordPath = null;
    }

    if (!mounted) return;
    setState(() => _status = 'Conectado — ${_users.length} outro(s) na sala');
  }

  /// Toca um WAV recebido de outro usuário.
  void _playAudio(Uint8List bytes) {
    // Cada mensagem é reproduzida em um player próprio para não cortar
    // falas que chegam sobrepostas.
    (_playOne(bytes));
  }

  Future<void> _playOne(Uint8List bytes) async {
    final player = AudioPlayer();
    try {
      await player.play(BytesSource(bytes));
    } catch (e) {
      debugPrint('Erro ao tocar áudio: $e');
    } finally {
      await player.dispose();
    }
  }

  @override
  void dispose() {
    // Garante que para qualquer gravação em andamento ao fechar.
    _recordingProcess?.kill(ProcessSignal.sigint);
    _channel?.sink.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Sala — ${widget.myName}'),
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.logout),
          onPressed: () {
            _stopTalking();
            _channel?.sink.add(jsonEncode({'type': 'leave'}));
            Navigator.pop(context);
          },
        ),
        actions: [
          Icon(
            _connected ? Icons.wifi : Icons.wifi_off,
            color: _connected ? Colors.green : Colors.red,
          ),
        ],
      ),
      body: Column(
        children: [
          // Status e lista de usuários.
          Container(
            padding: const EdgeInsets.all(12),
            color: Colors.teal.shade50,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_status,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                if (_users.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: _users.entries
                        .map((e) => Chip(
                              label: Text(e.value),
                              avatar: const CircleAvatar(
                                  child: Icon(Icons.person, size: 16)),
                            ))
                        .toList(),
                  )
                else
                  const Text('Ninguém mais na sala ainda.',
                      style: TextStyle(fontStyle: FontStyle.italic)),
              ],
            ),
          ),
          const Divider(height: 1),

          // Botão central de pressionar-para-falar.
          Expanded(
            child: Center(
              child: GestureDetector(
                onTapDown: (_) => _startTalking(),
                onTapUp: (_) => _stopTalking(),
                onTapCancel: () => _stopTalking(),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 210,
                  height: 210,
                  decoration: BoxDecoration(
                    color: _isTalking ? Colors.red : Colors.teal,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: (_isTalking ? Colors.red : Colors.teal)
                            .withValues(alpha: 0.5),
                        blurRadius: 24,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: Icon(
                    _isTalking ? Icons.mic : Icons.mic_none,
                    size: 70,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            _isTalking ? 'APERTANDO PARA FALAR' : 'SEGURE PARA FALAR',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _isTalking ? Colors.red : Colors.teal,
            ),
          ),
          const SizedBox(height: 8),
          const Text('Solte para ouvir os outros',
              style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
