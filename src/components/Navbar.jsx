export default function Navbar() {
  return (
    <nav className="sticky top-0 z-50 border-b border-stroke bg-bg/80 backdrop-blur">
      <div className="mx-auto flex max-w-6xl items-center justify-between px-5 py-3">
        <a href="#top" className="flex items-center gap-2 font-sora text-lg font-bold text-tp">
          <span className="material-symbols-outlined text-coral">download</span>
          YtubeDownloader
        </a>
        <div className="hidden items-center gap-6 text-sm text-ts md:flex">
          <a href="#fitur" className="hover:text-tp">Fitur</a>
          <a href="#layanan" className="hover:text-tp">Layanan</a>
          <a href="#cara" className="hover:text-tp">Cara kerja</a>
          <a href="#faq" className="hover:text-tp">FAQ</a>
        </div>
        <div className="flex items-center gap-2">
          <a
            href="https://github.com/awand795/YtubeDownloader"
            target="_blank"
            rel="noopener noreferrer"
            className="hidden items-center gap-1 rounded-full border border-stroke px-3 py-2 text-sm text-ts transition hover:border-ts hover:text-tp md:inline-flex"
          >
            <svg className="h-4 w-4" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
              <path d="M12 .5C5.73.5.5 5.73.5 12c0 5.08 3.29 9.39 7.86 10.91.58.11.79-.25.79-.56 0-.28-.01-1.02-.02-2-3.2.7-3.88-1.54-3.88-1.54-.52-1.33-1.28-1.69-1.28-1.69-1.05-.72.08-.7.08-.7 1.16.08 1.77 1.19 1.77 1.19 1.03 1.77 2.7 1.26 3.36.96.1-.75.4-1.26.73-1.55-2.55-.29-5.24-1.28-5.24-5.69 0-1.26.45-2.28 1.19-3.09-.12-.29-.52-1.46.11-3.05 0 0 .97-.31 3.18 1.18a11.0 11.0 0 0 1 5.8 0c2.2-1.49 3.17-1.18 3.17-1.18.63 1.59.23 2.76.11 3.05.74.81 1.19 1.83 1.19 3.09 0 4.42-2.69 5.39-5.25 5.68.41.36.78 1.06.78 2.13 0 1.54-.01 2.78-.01 3.16 0 .31.21.68.8.56A11.5 11.5 0 0 0 23.5 12C23.5 5.73 18.27.5 12 .5z" />
            </svg>
            GitHub
          </a>
          <a
            href="#download"
            className="rounded-full bg-coral px-4 py-2 text-sm font-semibold text-white transition hover:opacity-90"
          >
            Unduh APK
          </a>
        </div>
      </div>
    </nav>
  );
}