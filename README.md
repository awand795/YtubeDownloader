# YtubeDownloader — Unduh dari YouTube, Instagram, Facebook, TikTok & banyak layanan lain

Aplikasi Android (Flutter) untuk mengunduh video dan audio dari **tautan** YouTube, Instagram (Reels/Story/carousel video), Facebook (video/Reels), TikTok, X, Pinterest (video), Reddit, LinkedIn, Snapchat, Vimeo, Dailymotion, Twitch, SoundCloud, Likee, Bilibili, Weibo, dan file berbagi **TeraBox**. Pencarian berdasarkan judul tetap khusus **YouTube**.

## Fitur

- **Satu kolom di Beranda** — tempel tautan dari layanan yang didukung untuk membuka pemilih kualitas; tulis judul untuk mencari di YouTube (`ytsearch` di dalam perangkat).
- **Video + Audio / Video saja / Audio saja** — kualitas dikelompokkan per resolusi. Untuk layanan yang hanya menyediakan berkas gabungan (TikTok, Instagram, Facebook), berkas gabungan itu yang ditawarkan. Format tanpa metadata resolusi (LinkedIn, sebagian Pinterest/Facebook) tampil sebagai satu pilihan **Terbaik**. Audio: M4A asli atau MP3 320/192/128 kbps.
- **Platform tambahan lewat yt-dlp** — X/Twitter (video & GIF), Pinterest (video), Reddit, LinkedIn, Snapchat Spotlight, Vimeo, Dailymotion, Twitch (klip/VOD), SoundCloud (track/playlist), Likee, Bilibili, Weibo, plus YouTube, Instagram, Facebook, TikTok, TeraBox. Untuk SoundCloud/thread playlist, hasil playlist dibuka sebagai daftar item yang bisa dipilih.
- **Carousel & Story Instagram** — carousel yang berisi video dan Story/Highlight (dengan cookies) dibuka sebagai daftar slide; pilih slide lalu unduh sekaligus (mode Video atau Audio). **Caption/deskripsi** postingan (Instagram, TikTok, X, dll.) tampil di layar hasil/daftar item dengan tombol **Salin** dan **Simpan .txt** ke `Download/YtubeDownloader`.
- **TikTok** — salinan ber-watermark disaring; yang ditawarkan adalah format tanpa watermark dengan resolusi tertinggi. Postingan slideshow yang hanya punya trek audio tetap bisa diunduh lewat tab **Audio saja**.
- **TeraBox** — tautan berbagi `/s/...` dibaca langsung di perangkat:
  - daftar file dan folder (folder ditelusuri otomatis),
  - pilih beberapa file lalu unduh sekaligus ("Pilih semua" tersedia),
  - pratinjau video di pemutar internal (HLS 30 detik tanpa login; penuh bila cookie TeraBox aktif),
  - unduh file asli dengan nama dan ekstensi asli.
- **Perbaikan pencarian berputar terus** — setiap panggilan `search` / `analyze` / `playlist` punya batas waktu keras di Kotlin (proses yt-dlp dimatikan bila lewat batas) dan batas waktu di Dart. Pencarian yang gagal karena mesin yt-dlp kedaluwarsa otomatis memperbarui mesin sekali lalu mengulang.
- **Unduhan berjalan di foreground service** — lanjut saat aplikasi ditinggalkan/layar mati. Antrean berurutan, jeda/lanjut memakai `.part`, tombol notifikasi, retry otomatis untuk gangguan jaringan.
- **Lanjut kapan saja seperti IDM** — task yang dijeda, gagal, atau belum selesai disimpan ke perangkat. Setelah aplikasi ditutup atau HP restart beberapa hari, task muncul lagi di Antrean dengan status "Dijeda" dan tombol **Lanjut / Coba lagi**. File `.part` tetap di folder kerja aplikasi. Saat dilanjut dan tautan sudah kedaluwarsa (403/404/410/expired), aplikasi otomatis memperbarui tautan lalu melanjutkan dari byte terakhir:
  - **TeraBox**: tautan berbagi dibaca ulang → file dicocokkan lewat `fsId`/nama → dapat `dlink` + header baru → lanjut. Bila cookies `ndus` belum ada/kedaluwarsa, task tetap tersimpan dan memberi pesan; atur cookies lalu tekan **Coba lagi**.
  - **YouTube/Instagram/Facebook/TikTok**: halaman dianalisis ulang → opsi kualitas yang sama dipilih ulang dengan selector segar → lanjut dengan template nama file yang sama. Bila mesin yt-dlp kedaluwarsa, mesin diperbarui otomatis sekali.
- **Riwayat & penyimpanan** — filter Semua / Video / Video saja / Audio / Berkas, total ukuran, hapus massal, pemutar internal, bagikan/buka file.
- **Bagikan ke YtubeDownloader** — dari share sheet YouTube, Instagram, Facebook, TikTok, TeraBox, atau aplikasi apa pun yang membagikan tautan sebagai teks: tautan diambil dari caption (termasuk bila ada beberapa tautan/tanda baca), otomatis masuk ke kolom Beranda, lalu langsung dianalisa/dibuka (TeraBox, playlist, atau pemilih kualitas). Tab Beranda juga otomatis dibuka bila share masuk saat aplikasi sedang di tab lain. Tautan di clipboard tetap terdeteksi otomatis saat kolom kosong. Tautan dari layanan yang didukung juga bisa dibuka lewat "Buka dengan" (ACTION_VIEW).
- **Playlist YouTube** — pilih beberapa video sekaligus.
- **Daftar item untuk postingan multi-media** — carousel/story Instagram, set SoundCloud, dan playlist yt-dlp lain: pilih item, mode Video/Audio, lalu masukkan semuanya ke antrean. Saat tautan kedaluwarsa, tiap slide diperbarui dengan indeks playlist yang sama sehingga `.part` tetap tersambung.
- **Tampilan baru** — palet arang + koral/mint/amber (terang & gelap), tipografi Sora + Plus Jakarta Sans + JetBrains Mono, kartu datar bergaris tipis tanpa gradien/glass.
- **Pengaturan** — tema, hemat data (Wi-Fi saja), subtitle & thumbnail, perbarui mesin yt-dlp, cookies layanan (`cookies.txt` Netscape untuk YouTube, Instagram Story/Highlight & postingan privat, Facebook privat/umur terbatas, TikTok, Reddit), **cookies TeraBox (`ndus`)**, laporan crash lokal.
- **Hanya lewat Wi-Fi** dan retry otomatis untuk gangguan jaringan sesaat.

## TeraBox: pratinjau vs unduhan penuh

TeraBox hanya memberikan tautan unduh file asli (`dlink`) ke sesi yang membawa cookie akun gratis (`ndus`).

- **Tanpa cookies** — daftar file, ukuran, thumbnail, dan pratinjau video 30 detik (stream HLS bertanda tangan) berjalan normal.
- **Dengan cookies** — buka **Pengaturan → Cookies TeraBox**, tempel nilai cookie `ndus` (boleh `ndus=...` atau nilainya saja) dari terabox.com di browser. Setelah itu file bisa diunduh penuh dan dipratinjau penuh.

Cookie disimpan di `SharedPreferences` perangkat dan tidak pernah dikirim ke server selain TeraBox.

## Cara kerja

Aplikasi menjalankan **yt-dlp** asli di dalam perangkat (bukan API server pihak ketiga):

| Lapisan | Peran |
| --- | --- |
| `android/app/src/main/kotlin/.../MainActivity.kt` | Bridge `MethodChannel`: inisialisasi yt-dlp + FFmpeg, `analyze`, `search`, `playlist` (dengan `executeWithTimeout`), tautan `ACTION_SEND`, jaringan, simpan berkas pendamping, delegasi unduhan ke service, progres via `EventChannel`, MediaStore, buka/bagikan/hapus, status/simpan/hapus cookie TeraBox. |
| `android/app/src/main/kotlin/.../TeraboxResolver.kt` | Pembaca tautan TeraBox: ambil `__INITIAL_STATE__`, panggil `share/list` (rekursif untuk folder), buat URL pratinjau HLS bertanda tangan HMAC-SHA1, ambil `dlink` bila cookie `ndus` ada. |
| `android/app/src/main/kotlin/.../DownloadService.kt` | Foreground service unduhan; tidak menambahkan `cookies.txt` YouTube bila job membawa header `Cookie` sendiri (TeraBox). |
| `android/app/src/main/kotlin/.../YtDlpUpdater.kt` | Memasang yt-dlp bawaan APK (2026.11.23) dan memperbaruinya dari GitHub. |
| `lib/core/link_parser.dart` | Deteksi layanan dari tautan/teks: YouTube, Instagram, Facebook, TikTok, X, Pinterest (termasuk domain negara & pin.it), Reddit, LinkedIn, Snapchat, Vimeo, Dailymotion, Twitch, SoundCloud, Likee, Bilibili, Weibo, TeraBox (termasuk host mirror TeraBox). |
| `lib/models/post_media.dart` | Model postingan multi-item (carousel/story/playlist): indeks slide, slide foto yang dilewati, template nama file per slide. |
| `lib/core/theme.dart` | Palet `AppPalette` terang & gelap sebagai `ThemeExtension` + tema tipografi Sora / Plus Jakarta Sans / JetBrains Mono. |
| `lib/models/video_info.dart` | Parsing JSON yt-dlp: format, codec, resolusi, platform. |
| `lib/models/download_options.dart` | Pilihan kualitas: stream terpisah video+audio, berkas gabungan (progresif), dan audio M4A/MP3. |
| `lib/services/engine.dart` | Pembungkus MethodChannel dengan timeout; metode TeraBox. |
| `lib/services/terabox_service.dart` | Model `TeraboxShare` / `TeraboxFile`. |
| `lib/services/download_manager.dart` | Antrean, jeda/lanjut, retry, "hanya Wi-Fi", progres dua fase, publikasi ke Download, riwayat persisten; antrean pending persisten + refresh tautan otomatis saat lanjut; template nama file kustom. |
| `lib/screens/` | Beranda, Cari, Hasil/kualitas, Daftar item postingan (`post_screen.dart`), **TeraBox**, Playlist, Pemutar (file & stream jaringan), Unduhan, Penyimpanan, Pengaturan. |

APK membawa yt-dlp 2026.11.23 sendiri. Pembaruan online (maksimal sekali per 12 jam) bersifat opsional, dan pencarian/analisa yang gagal karena mesin kedaluwarsa otomatis mencoba memperbarui sekali.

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

Hasil di `build/app/outputs/flutter-apk/`: `app-arm64-v8a-release.apk` (disarankan), `app-armeabi-v7a-release.apk`, `app-x86_64-release.apk` (emulator).

Catatan build:

- Release ditandatangani dengan keystore rilis bila `android/key.properties` ada (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`). Keduanya **di-gitignore** — jangan commit.
- Minifikasi R8 dimatikan (`isMinifyEnabled = false`) karena `youtubedl-android` memuat kelas via reflection.
- `kotlin.incremental=false` di `android/gradle.properties` untuk menghindari bug cache Kotlin.

## Pengujian

```bash
flutter analyze
flutter test
```

## Batasan yang diketahui

- **Instagram/Facebook/TikTok** — hanya konten publik. Konten privat/umur terbatas butuh login; yt-dlp memakai `cookies.txt` yang diimpor di Pengaturan. Beberapa tautan Story/Reels bisa gagal bila layanan mengubah halaman; coba perbarui mesin yt-dlp lalu ulangi.
- **Foto Instagram, slideshow foto TikTok, dan pin gambar Pinterest** — yt-dlp 2026.11.23 hanya mengekstrak video (dan audio TikTok), jadi slide foto dilewati dan pin gambar belum bisa diunduh. Carousel campuran tetap menampilkan slide videonya beserta jumlah slide foto yang dilewati.
- **Threads & Kwai** — belum ada extractor di yt-dlp 2026.11.23 dan belum ditambahkan sebagai layanan yang didukung. Reddit dan Snapchat sering meminta login/cookies atau menolak IP pusat data; gunakan `cookies.txt` di Pengaturan bila gagal. Dailymotion membutuhkan dukungan impersonasi browser yang tidak selalu tersedia di mesin perangkat.
- **Profil Instagram** — foto profil belum didukung karena tidak ada extractor yt-dlp untuk itu.
- **TeraBox** — tanpa cookie `ndus`, pratinjau dibatasi ±30 detik dan unduhan file penuh ditolak (aplikasi menampilkan panduan mengatur cookies). Kualitas pratinjau mengikuti stream 480p dari TeraBox.
- **YouTube** — kadang meminta verifikasi "Sign in to confirm you're not a bot"; impor `cookies.txt` di Pengaturan.
- Kualitas di atas 1080p butuh perangkat yang sanggup memutar VP9/AV1.
- Satu unduhan berjalan pada satu waktu; sisanya masuk antrean.
- Pencarian judul bisa memakan 5–20 detik; bila lewat 25 detik proses dihentikan dan pengguna diberi tombol coba lagi/perbarui mesin (tidak berputar tanpa akhir).
- Playlist diambil maksimal 25 video teratas per pemuatan.
- Pemutar internal memakai ExoPlayer; subtitle `.srt` dibuka dengan aplikasi lain.
- "Jeda" menghentikan proses yt-dlp dan menyimpan `.part`; melanjutkan memakai sisa berkas itu. Untuk unduhan gabungan (video+audio), bila layanan mengganti ID format stream di antara sesi, bagian stream yang sedang berjalan bisa dimulai ulang; bagian yang sudah selesai tidak diunduh ulang bila nama file sama. Menghapus data aplikasi (clear data/uninstall) ikut menghapus antrean dan `.part`, jadi lanjut-kapan-saja tidak berlaku setelah itu.

## Catatan hukum

Gunakan hanya untuk konten yang Anda miliki haknya atau yang lisensinya mengizinkan unduhan. Proyek ini tidak berafiliasi dengan YouTube, Instagram, Facebook, TikTok, atau TeraBox.
