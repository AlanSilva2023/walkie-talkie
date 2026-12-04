FROM dart:stable AS build

WORKDIR /app

# Copia apenas os arquivos de dependência primeiro para cache de camada
COPY pubspec.yaml ./
RUN dart pub get

# Copia o restante do código
COPY . ./

# Compila o executável nativo (release)
RUN dart compile exe bin/server.dart -o bin/server

FROM dart:stable AS runtime

WORKDIR /app

# Copia o binário compilado
COPY --from=build /app/bin/server /app/bin/server

EXPOSE 4040

ENTRYPOINT ["/app/bin/server"]
