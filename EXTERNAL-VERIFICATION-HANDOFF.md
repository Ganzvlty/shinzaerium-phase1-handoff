SHINZÆRIUM · Phase 1 · Dokumen serah-terima verifikasi eksternal

# External Verification Handoff
 **Status: Phase 1 IN PROGRESS / NOT VERIFIED**
Dokumen ini bukan bukti keberhasilan build, APK, instalasi, atau peluncuran perangkat. Phase 1 tidak ditandai CLOSED atau VERIFIED sampai pengujian eksternal selesai dan buktinya ditinjau project owner.
## 1. Tujuan dan batasan

Verifier eksternal menjalankan helper yang sudah ada di komputer Windows dan/atau Linux miliknya, tanpa mengubah source code atau konfigurasi aplikasi, lalu mengembalikan seluruh evidence agar dapat diaudit owner. Helper tidak menginstal atau meng-upgrade toolchain, tidak menghapus file pengguna, dan menolak direktori output/ekstraksi yang tidak kosong.

- Jangan mengubah konfigurasi project, applicationId, signing, backend, database, autentikasi, atau fitur.

- Jangan membuat `pubspec.lock` secara manual; file itu hanya boleh dihasilkan `flutter pub get`.

- Jangan membuat APK palsu dan jangan mengisi hasil dengan data contoh.

- Jika langkah tidak dijalankan, catat apa adanya sebagai NOT RUN. Kegagalan dicatat FAIL beserta log-nya; jangan diulang diam-diam sampai terlihat lulus tanpa menyimpan bukti kegagalan pertama.

## 2. Invarian yang sudah diperiksa ulang pada file aktual

| Item | Nilai wajib |
| --- | --- |
| Official archive SHA-256 | 67bf3a53a0c4cf3f35f9a82be03dbd53c64f8ba80edc70b6796bee19673453de |
| Package ID / applicationId | com.ganzvlty.shinzaerium |
| Flutter | 3.50.4, channel stable (bukan hanya nomor versi) |
| JDK | 17 (JDK yang dipakai Flutter/Gradle menurut flutter doctor -v) |
| Android SDK | command-line tools + platform-tools + platform API 36, lisensi diterima |
| VERIFIED gate | Semua langkah wajib PASS, termasuk instalasi dan peluncuran di perangkat fisik |
| Phase 1 closure gate | Selalu NOT CLOSED dari helper; hanya owner yang menutup setelah meninjau evidence |
Tidak ada override hash paket: paket dengan SHA-256 berbeda tidak dapat diperlakukan sebagai paket resmi dan ekstraksi tidak boleh dilanjutkan.
## 3. File aktual yang diperiksa

Ukuran dan SHA-256 berikut dihitung dari file aktual di workspace pada saat handoff ini dibuat. Verifier wajib menghitung ulang file yang diterimanya; bila berbeda, berhenti dan laporkan ke owner sebelum menjalankan apa pun.

| File | Byte | SHA-256 |
| --- | ---: | --- |
| verify-phase1-linux.sh | 26.400 | eca279fa936077a9d8af984d83e11a6032ee7ce7ed3d55ce8a63a9d4e353c9c8 |
| verify-phase1-windows.ps1 | 28.679 | 9273593817b6aa99e8895fce2907793675d96ddf591839d4a0ea10fb69fc43db |
| tests/Test-ManifestSymlink.ps1 | 3.091 | 0f18eef029eade79214ee2425eaf86e930e1b4e00b888ab1ad45cf43636a20f6 |
| README.md | 4.537 | 54204c13641f8d44b02449da55ffcdb8e032c81060ac22bb09fab28f8afd3732 |

**Status pemeriksaan sebelum handoff:** kedua helper telah diperiksa secara statis. Windows symlink regression test berstatus **runtime NOT RUN** karena PowerShell tidak tersedia di lingkungan sebelumnya. Itu bukan PASS. Build, APK, instalasi, dan device launch juga belum terbukti.
## 4. Prasyarat

### Windows

- Windows dengan PowerShell (`powershell` atau `pwsh`); helper dijalankan dengan `-ExecutionPolicy Bypass` hanya untuk proses tersebut.

- Flutter 3.50.4 stable dan Dart bawaan Flutter tersebut, dapat dipanggil dari PATH.

- JDK 17 yang dikenali Flutter/Gradle; Android SDK command-line tools, platform-tools, dan platform API 36 dengan lisensi sudah diterima.

- Paket resmi `shinzaerium-app-phase1-external-verification-2026-12-30.tar.gz`, atau project yang sudah diekstrak dari paket itu.

- Direktori ekstraksi dan evidence yang baru/kosong; ruang disk cukup untuk dependensi dan build; koneksi internet untuk `flutter pub get` dan unduhan distribusi Gradle yang dipin project pada build pertama.

- Untuk bukti perangkat: perangkat Android fisik, USB debugging aktif, `adb` dari platform-tools di PATH, dan aplikasi dengan applicationId yang sama belum terinstal (helper memakai `adb install` tanpa `-r`, jadi instalasi lama tidak ditimpa).

- Untuk symlink regression test: izin membuat symbolic link, misalnya Developer Mode aktif atau PowerShell elevated. Tanpa izin itu hasil yang benar adalah NOT RUN.

### Linux

- Bash dan utilitas standar (`tar`, `sha256sum` atau `shasum`).

- Toolchain yang sama persis: Flutter 3.50.4 stable, JDK 17, Android SDK command-line tools + platform-tools + platform API 36, lisensi diterima.

- Paket resmi yang sama, direktori ekstraksi/evidence baru atau kosong, internet untuk resolusi dependensi, dan perangkat fisik + `adb` bila bukti perangkat akan diambil.

Helper tidak menginstal apa pun secara otomatis. Bila prasyarat belum terpenuhi, siapkan dulu di luar helper atau catat FAIL/NOT RUN apa adanya; jangan mengubah konfigurasi project agar terlihat lulus.

## 5. Menjalankan helper Windows

Dari folder berisi `verify-phase1-windows.ps1`, mode paket resmi (disarankan, karena hash paket ikut diverifikasi):

```powershell
powershell -ExecutionPolicy Bypass -File .\verify-phase1-windows.ps1 `
  -PackagePath `
    C:\verify\shinzaerium-app-phase1-external-verification-2026-12-30.tar.gz `
  -ExtractDir C:\verify\extracted `
  -OutputDir C:\verify\evidence
```

Mode project yang sudah diekstrak (langkah hash dan ekstraksi paket tercatat NOT_RUN):

```powershell
powershell -ExecutionPolicy Bypass -File .\verify-phase1-windows.ps1 `
  -ProjectDir C:\verify\extracted\shinzaerium-app `
  -OutputDir C:\verify\evidence
```

Tambahkan `-InstallDevice` untuk instalasi + peluncuran perangkat setelah build berhasil, dan `-DeviceSerial <serial>` bila lebih dari satu perangkat terhubung. Catat exit code proses persis seperti keluar: `0` hanya untuk VERIFIED, `1` belum terverifikasi (termasuk build lulus tanpa bukti perangkat), `2` penolakan penggunaan/keamanan.

## 6. Menjalankan helper Linux

```bash
chmod +x verify-phase1-linux.sh
./verify-phase1-linux.sh \
  --package /path/to/shinzaerium-app-phase1-external-verification-2026-12-30.tar.gz \
  --extract-dir /path/to/extracted \
  --output-dir /path/to/evidence
```

```bash
./verify-phase1-linux.sh \
  --project-dir /path/to/extracted/shinzaerium-app \
  --output-dir /path/to/evidence
```

Tambahkan `--install-device` dan bila perlu `--device-serial <serial>`. Arti exit code sama dengan Windows: 0 VERIFIED, 1 belum terverifikasi, 2 penolakan penggunaan/keamanan.

## 7. Apa yang dilakukan helper, berurutan

- Memverifikasi SHA-256 paket terhadap nilai resmi sebelum ekstraksi; tidak cocok berarti berhenti, tanpa ekstraksi.

- Mengekstrak ke direktori baru/kosong (path arsip tidak aman ditolak), lalu memvalidasi setiap entri `MANIFEST.sha256`: manifest kosong, hash tidak valid, file hilang/mismatch, path absolut, traversal `..`, dan path yang keluar root project ditolak. Di Windows termasuk yang keluar lewat symlink/reparse point.

- Mencatat ketersediaan Flutter/Dart/JDK/Android SDK, menjalankan `flutter --version` dan `flutter doctor -v`, lalu menegakkan toolchain gate: Flutter 3.50.4 stable, JDK 17, platform API 36, platform-tools. Tidak terpenuhi = FAIL tercatat dan run berhenti.

- Menjalankan `flutter pub get`, `flutter analyze`, `flutter test`, `flutter build apk --debug`. Versi Flutter lain menghentikan run; `pub get` gagal menghentikan langkah berikutnya.

- Mencatat ukuran + SHA-256 `pubspec.lock` hasil `pub get` dan menyalinnya ke evidence sebagai `pubspec.lock.evidence`; mencatat ukuran + SHA-256 APK debug.

- Bila diminta dan build berhasil: `adb install` (tanpa `-r`) lalu peluncuran sekali. Tanpa itu, `device-install` dan `device-launch` tercatat NOT_RUN.

## 8. Windows symlink regression test

Test ini membuktikan entri manifest yang menembus keluar root project lewat symlink ditolak sebagai `ESCAPES-ROOT`. Hash manifest sengaja cocok dengan file di luar root, jadi penolakan hanya bisa datang dari validasi reparse point. Fixture dibuat di folder temp sistem dengan nama GUID unik dan hanya fixture itu yang dibersihkan.

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\Test-ManifestSymlink.ps1
```

| Exit | Arti |
| ---: | --- |
| 0 | PASS — verifier exit 1 dan log manifest berisi ESCAPES-ROOT |
| 1 | FAIL — entri symlink tidak ditolak sebagaimana mestinya; simpan output lengkapnya |
| 3 | NOT RUN — mesin tidak mengizinkan pembuatan symlink (mis. Developer Mode mati / tidak elevated). Aktifkan izinnya lalu jalankan ulang; jangan laporkan sebagai PASS |
Cakupan: symlink file menuju luar root. Junction direktori dan rantai reparse point belum punya kasus runtime tersendiri, jadi jangan mengklaim cakupan lebih luas dari itu.

## 9. Membaca summary.tsv dan summary.txt

Keduanya ada di direktori evidence (`-OutputDir` / `--output-dir`). `summary.tsv` adalah tabel tab-separated dengan kolom `step, status, exit_code, log_file, note`; status per langkah hanya `PASS`, `FAIL`, atau `NOT_RUN`. `summary.txt` memuat kepala ringkasan lalu isi tabel yang sama:

- **Build verification** — hasil pemeriksaan build, terpisah dari penutupan Phase 1.

- **Device install / Device launch** — status bukti perangkat.

- **Conclusion** — `VERIFIED - READY FOR OWNER REVIEW`, atau `NOT VERIFIED` / `NOT VERIFIED (device install/launch evidence missing)`.

- **Phase 1 closure** — selalu `NOT CLOSED ... IN PROGRESS until the owner reviews this evidence`.

Baca setiap baris FAIL/NOT_RUN beserta log yang dirujuk kolom `log_file`. Langkah yang tidak dijalankan tidak pernah boleh dibaca sebagai lulus, dan build yang lulus tanpa bukti perangkat tetap NOT VERIFIED.

## 10. Lokasi seluruh evidence

Semua evidence run ada di satu direktori output yang dipilih verifier. Isinya, sesuai langkah yang benar-benar berjalan:

| File | Isi |
| --- | --- |
| summary.tsv, summary.txt | Ringkasan per langkah dan kesimpulan |
| 00-package-sha256.log, 00-package-contents.log, 00-package-extract.log | Hash paket, isi arsip, ekstraksi (mode paket) |
| 00-manifest-sha256.log | Validasi MANIFEST.sha256, termasuk penolakan ESCAPES-ROOT |
| 00-toolchain.log, 01-flutter-version.log, 02-flutter-doctor.log, 02-toolchain-requirements.log | Toolchain dan gate-nya |
| 03-flutter-pub-get.log, 03-pubspec-lock.log, pubspec.lock.evidence | pub get dan lockfile hasil generate |
| 04-flutter-analyze.log, 05-flutter-test.log | Analyze dan test |
| 06-flutter-build-apk-debug.log, 06-apk-evidence.log | Build dan ukuran + SHA-256 APK |
| 07-device-install.log, 08-device-launch.log | Instalasi dan peluncuran perangkat, bila dijalankan |
APK hasil build tetap di `apps/mobile/build/app/outputs/flutter-apk/app-debug.apk` di dalam project terekstrak, dan `pubspec.lock` asli tetap di `apps/mobile/pubspec.lock`. Kembalikan keduanya apa adanya bila owner memintanya; jangan membangun ulang untuk mengganti file yang gagal.

## 11. Memeriksa SHA-256 APK dan pubspec.lock

Hitung ulang secara mandiri dan cocokkan dengan `06-apk-evidence.log` / `03-pubspec-lock.log` serta catatan di summary. Ketidakcocokan berarti file berubah setelah run; laporkan, jangan perbaiki diam-diam.

**Windows (PowerShell):**

```powershell
(Get-FileHash -LiteralPath .\apps\mobile\build\app\outputs\flutter-apk\app-debug.apk -Algorithm SHA256).Hash.ToLowerInvariant()
(Get-FileHash -LiteralPath .\apps\mobile\pubspec.lock -Algorithm SHA256).Hash.ToLowerInvariant()
(Get-Item -LiteralPath .\apps\mobile\build\app\outputs\flutter-apk\app-debug.apk).Length
```

**Linux:**

```bash
sha256sum apps/mobile/build/app/outputs/flutter-apk/app-debug.apk
sha256sum apps/mobile/pubspec.lock
wc -c apps/mobile/build/app/outputs/flutter-apk/app-debug.apk apps/mobile/pubspec.lock
```

Paket resmi juga dapat dicek dengan cara yang sama sebelum run; hasilnya wajib persis 67bf3a53a0c4cf3f35f9a82be03dbd53c64f8ba80edc70b6796bee19673453de.

## 12. Kriteria PASS, FAIL, NOT RUN, VERIFIED

| Status | Kriteria |
| --- | --- |
| PASS (per langkah) | Langkah benar-benar dijalankan dan memenuhi syaratnya, dengan exit code dan log sebagai bukti. |
| FAIL (per langkah) | Langkah dijalankan tetapi gagal, atau syarat wajib tidak terpenuhi (hash paket beda, manifest tidak valid, toolchain gate tidak terpenuhi, build gagal, instalasi gagal). Satu FAIL membuat kesimpulan NOT VERIFIED. |
| NOT_RUN | Langkah tidak dijalankan, misalnya mode project-dir untuk hash paket, langkah setelah kegagalan yang menghentikan run, instalasi/peluncuran perangkat yang tidak dilakukan, atau symlink test tanpa izin membuat symlink. NOT_RUN bukan PASS dan bukan FAIL. |
| VERIFIED | Hanya bila tidak ada FAIL dan device-install serta device-launch keduanya PASS di perangkat fisik; helper keluar dengan exit 0 dan kesimpulan VERIFIED - READY FOR OWNER REVIEW. Build lulus saja tidak cukup. |
| Phase 1 CLOSED | Tidak pernah dinyatakan helper atau verifier. Tetap IN PROGRESS sampai owner meninjau evidence dan menutupnya sendiri. |

Peluncuran perangkat yang tercatat PASS berarti perintah launch diterima tanpa error. Verifier tetap wajib memastikan secara visual di layar perangkat bahwa aplikasi benar-benar terbuka, dan mencatat pengamatan itu dalam laporan kembaliannya.
## 13. Bukti yang wajib dikembalikan ke owner

- Seluruh direktori evidence apa adanya (summary.tsv, summary.txt, semua log, pubspec.lock.evidence), tanpa mengedit isinya.

- Exit code helper dan, di Windows, exit code + output lengkap symlink regression test.

- Ukuran byte dan SHA-256 APK serta pubspec.lock hasil hitung mandiri, dan file APK + pubspec.lock asli bila diminta.

- Identitas lingkungan: OS dan versinya, output `flutter --version`, versi JDK, lokasi/versi Android SDK, model perangkat dan versi Android bila bukti perangkat diambil.

- Konfirmasi visual peluncuran aplikasi di perangkat, atau pernyataan eksplisit bahwa instalasi/peluncuran tidak dilakukan.

- Setiap penyimpangan dari prosedur ini, termasuk run yang gagal sebelum run yang berhasil; evidence kegagalan tidak boleh dibuang.

- Pernyataan bahwa konfigurasi project tidak diubah selama verifikasi.

## 14. Checklist pelaksanaan eksternal

Ikuti berurutan. Checklist ini tidak memerlukan perubahan konfigurasi project apa pun.

### Persiapan

- [ ] Terima paket resmi, kedua helper, tests/Test-ManifestSymlink.ps1, README, dan dokumen ini.

- [ ] Hitung SHA-256 paket; wajib cocok dengan nilai resmi di Bab 2. Tidak cocok: berhenti, laporkan.

- [ ] Hitung ukuran + SHA-256 ketiga file helper/test dan README; cocokkan dengan Bab 3.

- [ ] Siapkan Flutter 3.50.4 stable, JDK 17, Android SDK command-line tools + platform-tools + platform API 36, lisensi diterima.

- [ ] Siapkan direktori ekstraksi dan evidence yang baru/kosong.

- [ ] (Bukti perangkat) Siapkan perangkat fisik, USB debugging, adb di PATH, aplikasi belum terinstal.

### Pelaksanaan

- [ ] Windows: jalankan symlink regression test; catat exit code-nya (0 PASS / 1 FAIL / 3 NOT RUN).

- [ ] Jalankan helper platform Anda dalam mode paket; tambahkan opsi install-device bila bukti perangkat diambil.

- [ ] Catat exit code helper persis seperti keluar; jangan mengedit evidence.

- [ ] Bila ada FAIL, simpan evidence run itu; perbaiki hanya prasyarat di luar project, lalu ulangi dengan direktori evidence baru.

- [ ] Pastikan visual di perangkat bahwa aplikasi terbuka, bila instalasi/peluncuran dijalankan.

### Pemeriksaan hasil

- [ ] Baca summary.txt dan setiap baris summary.tsv; cocokkan log yang dirujuk.

- [ ] Hitung ulang SHA-256 + ukuran APK dan pubspec.lock; cocokkan dengan log evidence.

- [ ] Pastikan kesimpulan dibaca apa adanya: tanpa bukti perangkat berarti NOT VERIFIED, dan Phase 1 tetap NOT CLOSED.

### Pengembalian bukti

- [ ] Kirim seluruh evidence, exit code, hash mandiri, identitas lingkungan, konfirmasi visual perangkat, dan daftar penyimpangan (Bab 13).

- [ ] Sertakan evidence run yang gagal, bukan hanya run terakhir.

- [ ] Nyatakan eksplisit langkah apa pun yang NOT RUN.

## 15. Batasan yang diketahui

- Helper dan symlink test baru diperiksa secara statis; runtime Windows belum pernah dijalankan di lingkungan penyusun handoff karena PowerShell tidak tersedia di sana. Run eksternal pertama adalah bukti runtime pertamanya.

- Symlink regression test mencakup symlink file menuju luar root; junction direktori dan rantai reparse point belum punya kasus runtime tersendiri.

- Resolusi reparse point bergantung pada properti target yang disediakan PowerShell; yang tidak dapat diresolusi ditolak.

- Helper memverifikasi build debug dan peluncuran sekali; ia tidak menilai fitur, signing rilis, atau kesiapan distribusi.
 **Penutup:** sampai evidence eksternal kembali dan ditinjau owner, status resmi tetap **Phase 1 IN PROGRESS / NOT VERIFIED**.
