#!/usr/bin/env bash
# Aktifkan kode iterasi tertentu lalu langsung jalankan aplikasi.
#
# Pemakaian:
#   ./tools/run_iterasi.sh 1
#   ./tools/run_iterasi.sh 2
#   ./tools/run_iterasi.sh 3
#
# Mau pakai HP Android / emulator? Sebutkan device-nya:
#   ./tools/run_iterasi.sh 1 <device-id-dari-flutter-devices>
#
# Untuk berhenti: tekan q di terminal, lalu jalankan iterasi berikutnya.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-3}"
DEVICE="${2:-chrome}"

if [[ "$MODE" != "1" && "$MODE" != "2" && "$MODE" != "3" ]]; then
  echo "Pemakaian: ./tools/run_iterasi.sh 1|2|3 [device]"
  exit 1
fi

"$ROOT/tools/pakai_iterasi.sh" "$MODE"

echo
echo "Menjalankan di: $DEVICE"
echo "Buka halaman Beranda, lalu tekan tombol 'Atur' untuk membuka Personalisasi Beranda."
echo

cd "$ROOT"
exec flutter run -d "$DEVICE" \
  --dart-define=SUPABASE_URL=https://kmhhaljzkjyxhwivnwiz.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=sb_publishable_m51nBaB38xD3RMl0XSFZPw_JKVHRAjC
