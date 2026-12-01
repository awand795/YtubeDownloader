# YtubeDownloader — YouTube Downloader (Flutter, Android)

Aplikasi Android untuk mengunduh video YouTube dengan pilihan format:

- **Video + Audio** — video HD/4K, audio otomatis digabung dengan FFmpeg menjadi satu berkas (MP4/MKV).
- **Video saja** — berkas gambar tanpa trek suara, untuk diedit ulang.
- **Audio saja** — M4A kualitas asli atau MP3 128/192/320 kbps.

Unduhan disimpan ke folder **Download/YtubeDownloader**, lengkap dengan riwayat, progres, ETA, dan tombol buka/bagikan/hapus.

Unduhan berjalan di **foreground service** sehingga tetap lanjut saat aplikasi ditinggalkan atau layar dimatikan. Service berhenti sendiri begitu tidak ada unduhan aktif, jadi aplikasi tidak memakai baterai saat menganggur.

Fitur pendukung:

- **Cari berdasarkan judul** — satu kolom untuk kata kunci maupun tautan; pencarian memakai `ytsearch` di dalam perangkat.
- **Tema terang, gelap, atau ikut sistem** — pilihan disimpan di preferensi.
- **Tiga tab**: Beranda (cari/analisa), Unduhan, dan Pengaturan.
- **Riwayat terpisah per jenis** — filter Semua / Video / Video saja / Audio beserta jumlah dan total ukurannya.
- **Antrean** — banyak unduhan sekaligus (dijalankan berurutan), bisa **jeda** dan **lanjut** tanpa mengulang dari awal karena memakai berkas `.part`.
- **Tombol notifikasi** — jeda atau batal langsung dari notifikasi.
- **Bagikan ke YtubeDownloader** — tautan YouTube dari aplikasi lain otomatis masuk ke kolom pencarian; tautan di clipboard juga terdeteksi.
- **Playlist** — pilih beberapa video dalam playlist lalu unduh sekaligus (HD atau audio).
- **Subtitle & thumbnail** — opsional, disimpan bersama video sebagai `.srt` dan `.jpg`.
- **Pemutar internal** dan **kelola penyimpanan** (total ukuran, hapus massal).
- **Hanya lewat Wi-Fi** dan **retry otomatis** untuk gangguan jaringan sesaat.
- **Laporan crash lokal** yang bisa dibagikan dari Pengaturan.

## Cara kerja

Aplikasi menjalankan **yt-dlp** asli di dalam perangkat (bukan API server pihak ketiga):

| Lapisan | Peran |
| --- | --- |
| `android/app/src/main/kotlin/.../MainActivity.kt` | Bridge `MethodChannel`: inisialisasi yt-dlp + FFmpeg, `analyze` (`--dump-single-json`), `search` (`ytsearch`), `playlist` (`--flat-playlist`), penerima tautan `ACTION_SEND`, tipe jaringan, simpan berkas pendamping (subtitle/thumbnail), delegasi unduhan ke service, progres via `EventChannel`, simpan ke MediaStore, buka/bagikan/hapus. |
| `android/app/src/main/kotlin/.../DownloadService.kt` | Foreground service untuk unduhan latar belakang/layar mati. Notifikasi punya aksi Jeda & Batal, dan service menghentikan dirinya sendiri saat tidak ada unduhan sehingga tidak ada proses menganggur. |
| `android/app/src/main/kotlin/.../YtDlpUpdater.kt` | Memasang yt-dlp bawaan APK (2026.11.23) saat start dan memperbaruinya dari GitHub dengan timeout panjang bila jaringan memungkinkan. |
| `lib/models/video_info.dart` | Parsing JSON yt-dlp (format, codec, resolusi, ukuran). |
| `lib/models/download_options.dart` | Menyusun pilihan kualitas: mengelompokkan per resolusi, memilih H.264/MP4 bila tersedia, menyusun selector `video+audio`, dan opsi MP3/M4A. |
| `lib/services/download_manager.dart` | Antrean berurutan, jeda/lanjut, retry otomatis, penundaan "hanya Wi-Fi", progres dua fase (video lalu audio), publikasi ke folder Download, riwayat persisten. |
| `lib/core/crash_log.dart` | Menulis error tak tertangkap ke berkas lokal yang bisa dibagikan dari Pengaturan. |
| `lib/core/theme.dart` | Palet `AppPalette` (terang & gelap) sebagai `ThemeExtension`; semua widget membaca warna dari tema aktif. |
| `lib/screens/` | Shell tab Beranda / Unduhan / Pengaturan, layar hasil pencarian judul, dan layar pemilih mode + kualitas. |

APK membawa yt-dlp 2026.11.23 sendiri, jadi analisa dan unduhan tetap berjalan tanpa perlu mengunduh mesin saat pertama dipakai. Pembaruan online (maksimal sekali per 12 jam) bersifat opsional dan memakai timeout panjang + retry. Ekstraksi memakai klien bawaan yt-dlp (tanpa memaksa `player_client=tv`, yang kini selalu dijawab "The page needs to be reloaded").

## Menjalankan

```bash
flutter pub get
flutter run -d <device-id>
```

Persyaratan: Flutter 3.47+, Android SDK 36, `minSdk 24`.

## Build APK

```bash
flutter build apk --release --split-per-abi
```

Hasil di `build/app/outputs/flutter-apk/`:

- `app-arm64-v8a-release.apk` — untuk hampir semua HP modern (disarankan)
- `app-armeabi-v7a-release.apk` — perangkat 32-bit lama
- `app-x86_64-release.apk` — emulator

APK berukuran besar (±52–66 MB) karena membawa Python + yt-dlp + FFmpeg di dalamnya.

Catatan build:

- Release ditandatangani dengan keystore rilis bila `android/key.properties` ada (isinya `storeFile`, `storePassword`, `keyAlias`, `keyPassword`; keystore `android/app/tubegrab-release.jks`). Keduanya **di-gitignore** — jangan pernah commit. Tanpa berkas itu build kembali memakai debug key.
- Minifikasi R8 dimatikan (`isMinifyEnabled = false`) karena `youtubedl-android` memuat kelas via reflection; obfuscation membuat mesin gagal start.
- `kotlin.incremental=false` di `android/gradle.properties` untuk menghindari bug cache Kotlin ketika cache pub dan proyek berada di drive berbeda.

## Pengujian

```bash
flutter test                                                    # unit + widget (tanpa perangkat)
flutter test integration_test/download_flow_test.dart -d <dev>  # butuh jaringan + perangkat/emulator
```

Integration test mengunduh audio, pasangan video+audio hasil merge, dan video tanpa audio dari video uji nyata, lalu memastikan berkas tersimpan.

## Batasan yang diketahui

- YouTube kadang memunculkan verifikasi "Sign in to confirm you're not a bot" bila terlalu banyak unduhan datang dari IP yang sama. Pesan asli yt-dlp ditampilkan di kartu unduhan; pengguna dapat mengimpor berkas `cookies.txt` (format Netscape) lewat tab Pengaturan untuk melanjutkan.
- Kualitas di atas 1080p (4K/8K) butuh perangkat yang sanggup memutar codec-nya (VP9/AV1) karena hasil merge memakai wadah MP4.
- Satu unduhan berjalan pada satu waktu; unduhan berikutnya menunggu yang aktif selesai.
- Pencarian judul mengandalkan halaman hasil YouTube, jadi bisa memakan 5–15 detik tergantung jaringan.
- Playlist diambil maksimal 25 video teratas per pemuatan.
- Pemutar internal memakai ExoPlayer; subtitle `.srt` dibuka dengan aplikasi lain, belum ditampilkan di atas video.
- "Jeda" pada dasarnya menghentikan proses yt-dlp dan menyimpan berkas `.part`; melanjutkan memakai sisa berkas itu.

## Catatan hukum

Gunakan hanya untuk konten yang Anda miliki haknya atau yang lisensinya mengizinkan unduhan. Mengunduh video YouTube pihak ketiga melanggar Ketentuan Layanan YouTube. Proyek ini tidak berafiliasi dengan YouTube.
