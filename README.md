# YtubeDownloader — Website Promosi

Website promosi (React + Vite) untuk aplikasi Android YtubeDownloader.

## Menjalankan lokal

```bash
npm install
npm run dev
```

## Build untuk produksi

```bash
npm run build
```

Hasil build ada di folder `dist/`. Upload isi folder `dist/` ke `htdocs` InfinityFree (File Manager atau FTP).

## Catatan InfinityFree

- InfinityFree tidak bisa menyimpan file APK > 10 MB. APK YtubeDownloader berukuran ~63 MB, jadi file APK harus di-host di tempat lain (GitHub Releases, Google Drive, dsb.).
- Setelah upload APK, salin URL-nya ke `src/config.js` (`APK_URL`) atau set variabel lingkungan `VITE_APK_URL` saat build, lalu build ulang.
- Contoh build dengan URL APK:

```bash
VITE_APK_URL="https://github.com/user/repo/releases/download/v1/YtubeDownloader.apk" npm run build
```

## APK rilis

APK rilis ada di proyek Flutter: `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (disarankan). Upload file ini ke GitHub Releases, lalu pakai URL-nya di website.