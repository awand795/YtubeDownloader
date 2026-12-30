# Contributing to YtubeDownloader

Terima kasih sudah tertarik berkontribusi! Dokumen ini menjelaskan cara berkontribusi pada YtubeDownloader.

## Kode Etik

Proyek ini mengikuti [Contributor Covenant](CODE_OF_CONDUCT.md). Dengan berpartisipasi, Anda diharapkan menjunjung kode etik ini.

## Cara Berkontribusi

### Melaporkan Bug

Sebelum membuat issue, cek dulu [issue yang sudah ada](https://github.com/awand795/YtubeDownloader/issues) untuk menghindari duplikat.

Saat melaporkan bug, sertakan:

- Versi aplikasi (lihat di Pengaturan).
- Model perangkat dan versi Android.
- Langkah untuk mereproduksi bug.
- Perilaku yang diharapkan vs. yang terjadi.
- Screenshot atau log jika relevan.

Gunakan template [Bug Report](.github/ISSUE_TEMPLATE/bug_report.md).

### Mengusulkan Fitur

Buat issue dengan label `enhancement`. Jelaskan:

- Masalah yang ingin diselesaikan.
- Solusi yang diusulkan.
- Alternatif yang sudah dipertimbangkan.

Gunakan template [Feature Request](.github/ISSUE_TEMPLATE/feature_request.md).

### Kontribusi Kode

1. Fork repositori ini.
2. Buat branch dari `main`: `git checkout -b feat/nama-fitur` atau `fix/nama-bug`.
3. Lakukan perubahan.
4. Pastikan kode lolos analisis: `flutter analyze`.
5. Tambahkan atau perbarui tes jika relevan.
6. Commit dengan pesan yang jelas (lihat konvensi di bawah).
7. Push ke fork Anda.
8. Buka Pull Request ke `main`.

## Setup Pengembangan

### Prasyarat

- Flutter SDK (stable channel) — lihat versi di `pubspec.yaml`.
- Android SDK + platform tools.
- JDK 17.
- (Opsional) Android Studio / VS Code dengan ekstensi Flutter.

### Langkah

```bash
git clone https://github.com/<username>/YtubeDownloader.git
cd YtubeDownloader
flutter pub get
flutter run
```

### Menjalankan Tes

```bash
flutter test
flutter analyze
```

## Konvensi Commit

Gunakan format [Conventional Commits](https://www.conventionalcommits.org/):

- `feat:` fitur baru
- `fix:` perbaikan bug
- `docs:` dokumentasi
- `refactor:` refactor tanpa perubahan perilaku
- `test:` tambah/ubah tes
- `chore:` maintenance

Contoh: `feat(terabox): tambah dukungan folder berbagi`

## Gaya Kode

- Ikuti `flutter_lints` (sudah dikonfigurasi di `analysis_options.yaml`).
- Format dengan `dart format .`.
- Nama file: `snake_case.dart`.
- Nama kelas: `PascalCase`. Nama variabel/fungsi: `camelCase`.

## Proses Pull Request

- Isi deskripsi PR: apa yang berubah dan mengapa.
- Hubungkan ke issue terkait (`Closes #123`).
- Pastikan CI (jika ada) hijau.
- Satu PR fokus pada satu perubahan.
- Maintainer akan mereview dan mungkin meminta perubahan.

## Struktur Proyek

- `lib/` — kode Flutter (UI, model, core).
- `android/` — kode native Android (Kotlin).
- `test/` — tes unit/widget.
- `web-ytubedownloader/` (branch `web-landing`) — situs promosi.

## Lisensi

Dengan berkontribusi, Anda menyetujui bahwa kontribusi Anda akan dilisensikan di bawah lisensi proyek (lihat [LICENSE](LICENSE)).

## Pertanyaan

Buka [Discussion](https://github.com/awand795/YtubeDownloader/discussions) atau issue dengan label `question`.