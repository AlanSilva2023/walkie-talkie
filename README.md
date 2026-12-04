# 🎙️ WalkieTalkie

Aplicativo de **walkie-talkie** em tempo real: todo mundo que entra coloca seu nome, segura o botão **“aperte para falar”** e o áudio é ouvido por todos os outros que estiverem com o app aberto.

Backend em **Dart** (WebSocket) + App em **Flutter**.

---

## 📱 Como funciona

1. Abre o app e digita seu nome.
2. Conecta ao servidor WebSocket (`ws://<IP_DO_SERVIDOR>:4040/ws`).
3. Na sala, aparece quem mais está online.
4. Segura o botão central para falar — solta para ouvir os outros.

---

## 📂 Estrutura

```
walkie-talkie/
├── backend/              # API Dart — servidor WebSocket (porta 4040)
│   ├── bin/server.dart   # Relay de áudio binário + join/leave
│   └── pubspec.yaml
├── app/                  # App Flutter
│   ├── lib/main.dart     # Login, sala, gravar/reproduzir áudio
│   └── pubspec.yaml
└── README.md
```

---

## 🚀 Como rodar

### 1. Backend (Dart)

```bash
cd backend
dart pub get
dart run bin/server.dart
```

O servidor sobe na porta `4040` (WebSocket em `/ws`).

### 2. App (Flutter)

```bash
cd app
flutter pub get
flutter run
```

No login, informe:
- **Nome:** qualquer apelido
- **URL do servidor:** `ws://127.0.0.1:4040/ws` (local) ou `ws://<IP_PUBLICO>:4040/ws` (remoto)

Abra o app em dois ou mais celulares apontando para o mesmo servidor e comece a falar.

---

## 🛠 Tecnologias

| Camada | Tecnologia |
|--------|------------|
| App | Flutter + Dart |
| Áudio (gravação) | `arecord` (ALSA WAV) |
| Áudio (reprodução) | `audioplayers` |
| Permissões | `permission_handler` |
| Rede | `web_socket_channel` |
| Backend | Dart puro (`dart:io`, `dart:convert`) |

---

## 📸 Telas

```
   [  Entre na sala  ]          [  Sala — @seunome  ]
   Nome: ____________           ● Fulano
   URL: ws://...:4040/ws        ● Cicrano
                                ● Beltrano
                         [  SEGURE PARA FALAR  ]
                              (botão central)
```

---

## 📜 Licença

MIT — use, modifique e compartilhe à vontade.

Feito com ❤️ por [AlanSilva2023](https://github.com/AlanSilva2023).
