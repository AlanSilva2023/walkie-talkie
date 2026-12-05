import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform, Process, ProcessSignal;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:http/http.dart' as http;
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:web_socket_channel/io.dart';

/// URL do servidor WebSocket do backend (ajuste para o IP do VPS se rodar
/// em outro aparelho). No mesmo VPS, 127.0.0.1 funciona.
const String _defaultWsUrl = 'ws://162.35.27.25:4040/ws';

/// Versão atual do aplicativo (deve bater com o build-name do pubspec.yaml).
const String _appVersion = '1.0.0';

/// Repositório GitHub para verificar releases.
const String _githubRepo = 'AlanSilva2023/walkie-talkie';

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
  FlutterSoundRecorder? _audioRecorder;
  final AudioPlayer _beepPlayer = AudioPlayer();
  bool _isTalking = false;
  String _micStatus = 'Microfone: não iniciado';

  @override
  void initState() {
    super.initState();
    _connect();
    _initAudio();
  }

  Future<void> _initAudio() async {
    try {
      _audioRecorder = FlutterSoundRecorder();
      // Não abre o gravador ainda — abre somente ao apertar o botão
      if (!mounted) return;
      setState(() => _micStatus = 'Microfone: pronto');
    } catch (e) {
      if (!mounted) return;
      setState(() => _micStatus = 'Microfone: erro ao criar');
      debugPrint('Erro ao criar microfone: $e');
    }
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
      // Toca bip de início
      await _beepPlayer.play(AssetSource('assets/sounds/bip_start.wav'));

      final dir = await getTemporaryDirectory();
      _recordPath = '${dir.path}/walkie_${DateTime.now().millisecondsSinceEpoch}.wav';

      if (Platform.isAndroid) {
        // No Android usa o flutter_sound (grava WAV no dispositivo).
        _audioRecorder = FlutterSoundRecorder();
        await _audioRecorder!.openRecorder();
        await _audioRecorder!.setSubscriptionDuration(const Duration(milliseconds: 100));
        await _audioRecorder!.startRecorder(
          toFile: _recordPath!,
          codec: Codec.pcm16WAV,
          sampleRate: 44100,
          bitRate: 128000,
          numChannels: 1,
        );
      } else {
        // No Linux desktop usa arecord (ALSA).
        _recordingProcess = await Process.start(
          'arecord',
          ['-f', 'cd', '-t', 'wav', _recordPath!],
        );
      }

      setState(() {
        _isTalking = true;
        _status = 'Falando... solte para parar';
      });
    } catch (e) {
      setState(() => _status = 'Erro ao iniciar gravação: $e');
      _audioRecorder = null;
    }
  }

  /// Para a gravação, envia o WAV gravado para a sala e limpa.
  Future<void> _stopTalking() async {
    if (!_isTalking) return;
    _isTalking = false;

    if (Platform.isAndroid) {
      try {
        await _audioRecorder?.stopRecorder();
        await _audioRecorder?.closeRecorder();
      } catch (_) {}
      _audioRecorder = null;
    } else {
      try {
        await _recordingProcess?.kill(ProcessSignal.sigint);
        await _recordingProcess?.exitCode;
      } catch (_) {}
      _recordingProcess = null;
    }

    // Toca bip de fim
    await _beepPlayer.play(AssetSource('assets/sounds/bip_stop.wav'));

    if (_recordPath != null) {
      try {
        final file = File(_recordPath!);
        if (!await file.exists()) {
          if (!mounted) return;
          setState(() => _status = 'Arquivo de áudio não foi criado');
          _recordPath = null;
          return;
        }
        final bytes = await file.readAsBytes();
        if (bytes.length < 1000) {
          if (!mounted) return;
          setState(() => _status = 'Áudio muito curto (${bytes.length} bytes)');
          await file.delete();
          _recordPath = null;
          return;
        }
        if (_channel != null) {
          _channel!.sink.add(bytes);
          if (!mounted) return;
          setState(() => _status = 'Áudio enviado (${bytes.length} bytes)');
        }
        await file.delete();
      } catch (e) {
        if (!mounted) return;
        setState(() => _status = 'Erro ao processar áudio: $e');
      }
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
      // Especificar mimeType para o audioplayers reconhecer WAV
      await player.play(BytesSource(bytes, mimeType: 'audio/wav'));
    } catch (e) {
      debugPrint('Erro ao tocar áudio: $e');
      // Tentar sem mimeType como fallback
      try {
        await player.play(BytesSource(bytes));
      } catch (e2) {
        debugPrint('Erro ao tocar áudio (fallback): $e2');
      }
    } finally {
      await player.dispose();
    }
  }

  /// Verifica no GitHub se há uma nova release, baixa o APK e abre para instalar.
  Future<void> _checkForUpdates() async {
    try {
      setState(() => _status = 'Verificando atualização...');

      final url = Uri.parse('https://api.github.com/repos/$_githubRepo/releases/latest');
      final response = await http.get(
        url,
        headers: {'Accept': 'application/vnd.github+json'},
      );

      if (response.statusCode != 200) {
        if (!mounted) return;
        setState(() => _status = 'Erro ao verificar atualização');
        return;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final tagName = data['tag_name'] as String? ?? '';
      final assets = data['assets'] as List? ?? [];

      // Remove o prefixo 'walkie-' ou 'v' se houver para comparar versões.
      String remoteVersion = tagName.replaceAll(RegExp(r'^(walkie-|v)'), '');

      if (remoteVersion.isEmpty || remoteVersion == _appVersion) {
        if (!mounted) return;
        setState(() => _status = 'Você já está na versão mais recente');
        return;
      }

      // Procura por um APK x86_64 ou arm64 (debug) na release.
      String? apkUrl;
      String? apkName;
      for (final asset in assets) {
        final name = asset['name'] as String? ?? '';
        if (name.endsWith('.apk') && (name.contains('x86_64') || name.contains('arm64-v8a') || name.contains('arm64'))) {
          apkUrl = asset['browser_download_url'] as String?;
          apkName = name;
          break;
        }
      }
      // Fallback: pega o primeiro .apk disponível.
      if (apkUrl == null) {
        for (final asset in assets) {
          final name = asset['name'] as String? ?? '';
          if (name.endsWith('.apk')) {
            apkUrl = asset['browser_download_url'] as String?;
            apkName = name;
            break;
          }
        }
      }

      if (apkUrl == null || apkName == null) {
        if (!mounted) return;
        setState(() => _status = 'Nenhum APK encontrado na release');
        return;
      }

      if (!mounted) return;
      setState(() => _status = 'Baixando atualização...');

      // Solicita permissão de instalação de apps desconhecidos (Android 8+).
      if (Platform.isAndroid) {
        await [Permission.storage, Permission.manageExternalStorage].request();
      }

      final dir = await getTemporaryDirectory();
      final apkPath = '${dir.path}/walkie_update.apk';
      final file = File(apkPath);

      final downloadRequest = http.Request('GET', Uri.parse(apkUrl));
      final streamedResponse = await http.Client().send(downloadRequest);

      if (streamedResponse.statusCode != 200) {
        if (!mounted) return;
        setState(() => _status = 'Erro ao baixar atualização');
        return;
      }

      final outputStream = file.openWrite();
      await streamedResponse.stream.pipe(outputStream);
      await outputStream.close();

      if (!mounted) return;
      setState(() => _status = 'Pronta para instalar');

      // Abre o APK para instalação (o sistema pede confirmação ao usuário).
      await OpenFile.open(apkPath);
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = 'Erro ao atualizar: $e');
    }
  }

  @override
  void dispose() {
    // Garante que para qualquer gravação em andamento ao fechar.
    if (Platform.isAndroid) {
      try {
        _audioRecorder?.stopRecorder();
        _audioRecorder?.closeRecorder();
      } catch (_) {}
    } else {
      _recordingProcess?.kill(ProcessSignal.sigint);
    }
    _channel?.sink.close();
    _beepPlayer.dispose();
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
          IconButton(
            icon: const Icon(Icons.update),
            tooltip: 'Verificar atualização',
            onPressed: _checkForUpdates,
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
                Text(_micStatus,
                    style: TextStyle(fontSize: 12, color: Colors.grey[600])),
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
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Indicador de gravação ativa
                  if (_isTalking)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'GRAVANDO...',
                            style: TextStyle(
                              color: Colors.red,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  GestureDetector(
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
                ],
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
