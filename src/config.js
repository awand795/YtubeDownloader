// Ganti dengan URL APK yang Anda host (GitHub Releases, Google Drive, dsb.).
// InfinityFree tidak bisa menampung file > 10 MB, jadi APK di-host terpisah.
export const APK_URL =
  import.meta.env.VITE_APK_URL || 'https://github.com/your-username/ytubedownloader/releases/latest/download/YtubeDownloader.apk';

export const APK_NAME = 'YtubeDownloader.apk';
export const APK_SIZE = '~63 MB (arm64-v8a)';