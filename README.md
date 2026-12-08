# YtubeDownloader-rust

Port penuh **Rust** dari aplikasi `yt-downloader-app` (versi Flutter/Kotlin).
Tidak ada Dart, tidak ada Kotlin, tidak ada Python di dalam APK.

| Lapisan | Isi |
| --- | --- |
| `ui/app.slint` | Seluruh antarmuka (3 tab: Cari, Unduhan, Pengaturan) ditulis dalam bahasa desain Slint. |
| `src/app.rs` | Perekat UI ↔ mesin: model Slint, callback, pump pesan lewat channel. |
| `src/engine.rs` | Mesin unduh: `rusty_ytdl` (ekstraksi YouTube pure-Rust) + `reqwest` untuk thumbnail. |
| `src/downloader.rs` | Antrean berurutan (satu unduhan aktif), progres, pembatalan. |
| `src/model.rs` | Normalisasi format: pengelompokan kualitas, label codec, perkiraan ukuran. |
| `src/store.rs`, `src/paths.rs` | Riwayat & lokasi penyimpanan (JSON di direktori data aplikasi). |
| `src/lib.rs` | `android_main` (cdylib) untuk Android, `run()` untuk desktop. |

## Kenapa tanpa yt-dlp?

Versi Flutter membawa Python + yt-dlp lewat `youtubedl-android`. Di Rust tidak
ada cara wajar untuk membawa interpreter Python ke APK, jadi ekstraksi
dilakukan langsung di Rust oleh `rusty_ytdl`. Konsekuensinya, fitur yang butuh
FFmpeg (menggabungkan video+audio terpisah, konversi MP3) tidak tersedia di
versi ini — lihat bagian Batasan.

## Menjalankan di desktop (untuk mengembangkan UI)

```bash
cargo run
```

Butuh Rust 1.79+ dan linker C di host. Di mesin Windows ini toolchain sudah
disiapkan di `D:\my-project\toolchains` (MinGW + rustup host
`x86_64-pc-windows-gnu`); muat dulu environment-nya:

```bash
source /d/my-project/toolchains/env.sh
```

## Build APK

```bash
source /d/my-project/toolchains/env.sh      # PATH Rust, MinGW, NDK, JDK
cd /d/my-project/YtubeDownloader-rust
# sekali saja: buat keystore penandatangan (file release.keystore di-gitignore)
keytool -genkeypair -v -keystore release.keystore -alias ytube -keyalg RSA \
  -keysize 2048 -validity 10000 -storepass ytube123 -keypass ytube123 \
  -dname "CN=YtubeDownloader, OU=Dev, O=YtubeDownloader, L=Jakarta, ST=DKI, C=ID"
# sekali saja: salin libc++_shared.so dari NDK (agar simbol C++ tersedia di perangkat lama)
mkdir -p native-libs/arm64-v8a
cp "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/"*/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so \
  native-libs/arm64-v8a/
# build (hanya library/cdylib yang dikemas untuk Android)
cargo apk build --lib --target aarch64-linux-android --release
```

Hasil: `target/release/apk/YtubeDownloader.apk` (arm64-v8a, `minSdk 24`).

Metadata APK (package `com.ytube.downloader`, label, izin `INTERNET`, ikon)
diatur di bagian `[package.metadata.android]` pada `Cargo.toml`; ikon berada di
`android-res/mipmap-*/ic_launcher.png`.

Pasang ke perangkat:

```bash
adb install -r target/release/apk/YtubeDownloader.apk
```

## Cara pakai

1. Tab **Cari**: tempel tautan YouTube (`watch?v=`, `youtu.be`) ke kolom, lalu
   tekan **Cari / Analisa**. Kata kunci biasa akan mencari judul dan
   menampilkan hasil; ketuk salah satu untuk menganalisa videonya.
2. Pilih jenis: **Video + Audio**, **Video saja**, atau **Audio saja**, lalu
   tekan **Unduh** pada kualitas yang diinginkan.
3. Tab **Unduhan** menampilkan antrean, persentase, kecepatan, tombol Batal,
   dan riwayat berkas yang sudah selesai.

Berkas disimpan di `Android/data/com.ytube.downloader/files/Download/`
(direktori data eksternal aplikasi, bisa dibuka lewat pengelola berkas).

## Batasan yang diketahui

- **Tanpa FFmpeg.** "Video + Audio" memakai format progresif YouTube (video dan
  audio sudah menyatu, umumnya sampai 720p). Kualitas 1080p+ dari YouTube hanya
  tersedia terpisah sebagai "Video saja" atau "Audio saja" dan tidak digabung.
- Tidak ada konversi MP3 (butuh FFmpeg). Audio disimpan sesuai kontainer aslinya
  (umumnya `m4a`/`webm`).
- Berkas disimpan di folder data aplikasi, bukan lewat MediaStore, jadi tidak
  muncul otomatis di galeri.
- Ekstraksi bergantung pada `rusty_ytdl`. Bila YouTube mengubah halaman player,
  crate perlu diperbarui (`cargo update -p rusty_ytdl`).
- Video yang butuh login/usia dibatasi akan gagal tanpa cookies.
- Satu unduhan berjalan pada satu waktu; sisanya menunggu di antrean.

## Catatan hukum

Gunakan hanya untuk konten yang Anda miliki haknya. Mengunduh video YouTube
pihak ketiga melanggar Ketentuan Layanan YouTube. Proyek ini tidak berafiliasi
dengan YouTube.
