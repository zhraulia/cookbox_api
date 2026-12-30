# Tahap build menggunakan image Dart stabil
FROM dart:stable AS build

# Pasang dart_frog_cli dan tambahkan ke PATH
RUN dart pub global activate dart_frog_cli
ENV PATH="${PATH}:/root/.pub-cache/bin"

WORKDIR /app

# Ambil dependensi terlebih dahulu agar cache layer Docker optimal
COPY pubspec.* ./
RUN dart pub get

# Salin seluruh kode sumber (termasuk main.dart kustom, routes/, lib/, public/)
COPY . .

# Bangun proyek Dart Frog (otomatis menyertakan main.dart kustom)
RUN dart_frog build

# Kompilasi server hasil build menjadi executable native
WORKDIR /app/build
RUN dart pub get
RUN dart compile exe bin/server.dart -o bin/server

# Tahap runtime menggunakan image Linux minimal dengan sertifikat CA untuk TLS/HTTPS
FROM debian:bookworm-slim AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Salin executable server dan aset statis public/
COPY --from=build /app/build/bin/server /app/bin/server
COPY --from=build /app/build/public /app/public

# Port default 8080; Railway atau host Docker dapat menimpa lewat variabel PORT
ENV PORT=8080
EXPOSE 8080

CMD ["/app/bin/server"]
