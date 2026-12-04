import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Walkie-talkie backend: relay de áudio via WebSocket (Shelf + CORS).
///
/// Protocolo (texto):
///   {"type":"join","name":"<nome>"}   -> entra na sala
///   {"type":"leave"}                  -> sai da sala
///
/// Binário: chunk de áudio (PCM/WAV) enviado pelo falante, relayado para
/// todos os outros participantes conectados.

final _clients = <String, WebSocketChannel>{}; // id -> channel
final _names = <String, String>{};             // id -> nome
int _counter = 1;

String _nextId() => 'u${_counter++}';

/// Envia texto para todos os clientes conectados.
void _broadcastText(Map<String, dynamic> data) {
  final text = jsonEncode(data);
  final dead = <String>[];
  for (final entry in _clients.entries) {
    try {
      entry.value.sink.add(text);
    } catch (_) {
      dead.add(entry.key);
    }
  }
  dead.forEach(_clients.remove);
}

/// Envia áudio binário para todos, exceto o remetente.
void _broadcastBinary(List<int> bytes, {required String exclude}) {
  final dead = <String>[];
  for (final entry in _clients.entries) {
    if (entry.key == exclude) continue;
    try {
      entry.value.sink.add(bytes);
    } catch (_) {
      dead.add(entry.key);
    }
  }
  dead.forEach(_clients.remove);
}

void _onWebSocket(WebSocketChannel webSocket, String? subprotocol) {
  final channel = webSocket;
  final id = _nextId();
  _clients[id] = channel;

  channel.stream.listen(
    (message) {
      if (message is String) {
        try {
          final data = jsonDecode(message) as Map<String, dynamic>;
          final type = data['type'] as String?;
          if (type == 'join') {
            final name = (data['name'] as String? ?? 'Anônimo').trim();
            _names[id] = name.isEmpty ? 'Anônimo' : name;
            _broadcastText({
              'type': 'joined',
              'id': id,
              'name': _names[id],
              'users': _names.entries
                  .map((e) => {'id': e.key, 'name': e.value})
                  .toList(),
            });
          } else if (type == 'leave') {
            _names.remove(id);
            _broadcastText({'type': 'left', 'id': id});
          }
        } catch (_) {
          // ignora texto malformado
        }
      } else if (message is List<int>) {
        _broadcastBinary(message, exclude: id);
      }
    },
    onDone: () {
      _clients.remove(id);
      final name = _names.remove(id);
      if (name != null) {
        _broadcastText({'type': 'left', 'id': id});
      }
    },
    onError: (_) {
      _clients.remove(id);
      _names.remove(id);
    },
    cancelOnError: false,
  );
}

/// Middleware CORS: permite conexões de qualquer origem (necessário para o
/// app web rodar em porta diferente da API).
Handler _cors(Handler handler) {
  return (Request request) async {
    // Responde preflight OPTIONS imediatamente.
    if (request.method == 'OPTIONS') {
      return Response.ok('', headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
        'Access-Control-Allow-Headers': 'origin, content-type, accept',
      });
    }

    final response = await handler(request);

    // Adiciona CORS a toda resposta.
    return response.change(headers: {
      ...response.headers,
      'Access-Control-Allow-Origin': '*',
    });
  };
}

Future<void> main() async {
  final wsHandler = webSocketHandler(_onWebSocket);

  final cascade = Cascade()
      .add(_cors(wsHandler))
      .add(_cors((Request request) async =>
          Response.notFound('Not found')));

  await shelf_io.serve(cascade.handler, InternetAddress.anyIPv4, 4040);
  print('Walkie-talkie backend rodando em ws://0.0.0.0:4040 (com CORS)');
}
