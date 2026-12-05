#!/usr/bin/env bash
# Ganti kode fitur Personalisasi Beranda ke versi iterasi tertentu.
#
# Pemakaian:
#   ./tools/pakai_iterasi.sh 1     # aktifkan kode Iterasi 1
#   flutter run
#   ./tools/pakai_iterasi.sh 2     # aktifkan kode Iterasi 2
#   flutter run
#   ./tools/pakai_iterasi.sh 3     # kembali ke kode final
#   flutter run
#
# Snapshot sengaja disimpan DI LUAR folder project (../lumair_iterasi_snapshots)
# supaya analyzer tidak membaca file salinan dan menampilkan error palsu.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-}"

if [[ "$MODE" != "1" && "$MODE" != "2" && "$MODE" != "3" ]]; then
  echo "Pemakaian: ./tools/pakai_iterasi.sh 1|2|3"
  exit 1
fi

PARENT="$(cd "$ROOT/.." && pwd)"
SNAPSHOT="${LUMAIR_SNAPSHOT_DIR:-$PARENT/lumair_iterasi_snapshots}/iterasi_$MODE/lib"

if [[ ! -d "$SNAPSHOT" ]]; then
  echo "Snapshot tidak ditemukan: $SNAPSHOT"
  echo "Pastikan folder lumair_iterasi_snapshots ada di sebelah folder project."
  exit 1
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$PARENT/lumair_iterasi_snapshots/_backup/$STAMP"
mkdir -p "$BACKUP"

FILES=(
  "main.dart"
  "core/app_router.dart"
  "domain/models/home_preferences.dart"
  "presentation/screens/home_screen.dart"
  "presentation/screens/home_preferences_screen.dart"
)

for file in "${FILES[@]}"; do
  if [[ -f "$ROOT/lib/$file" ]]; then
    mkdir -p "$BACKUP/$(dirname "$file")"
    cp "$ROOT/lib/$file" "$BACKUP/$file"
  fi
  mkdir -p "$ROOT/lib/$(dirname "$file")"
  cp "$SNAPSHOT/$file" "$ROOT/lib/$file"
done

if [[ "$MODE" == "3" ]]; then
  echo "✅ Kode final (Iterasi 3) aktif."
else
  echo "✅ Kode Iterasi $MODE aktif."
fi
cat <<EOF
   Backup kode sebelumnya: $BACKUP

Jalankan aplikasi:
   flutter run

Ambil screenshot, lalu lanjut ke iterasi berikutnya.
Setelah selesai semua screenshot, kembalikan kode final:
   ./tools/pakai_iterasi.sh 3
EOF
