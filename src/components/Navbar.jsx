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
        <a
          href="#download"
          className="rounded-full bg-coral px-4 py-2 text-sm font-semibold text-white transition hover:opacity-90"
        >
          Unduh APK
        </a>
      </div>
    </nav>
  );
}