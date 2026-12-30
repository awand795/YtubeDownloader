export default function Footer() {
  return (
    <footer className="border-t border-stroke bg-bg">
      <div className="mx-auto max-w-6xl px-5 py-10">
        <div className="grid gap-8 md:grid-cols-4">
          <div>
            <div className="flex items-center gap-2 font-sora text-lg font-bold text-tp">
              <span className="material-symbols-outlined text-coral">download</span>
              YtubeDownloader
            </div>
            <p className="mt-2 text-sm text-ts">Unduh video &amp; audio dari 17+ layanan.</p>
          </div>
          <div>
            <h4 className="font-sora text-sm font-semibold text-tp">Produk</h4>
            <ul className="mt-3 space-y-2 text-sm text-ts">
              <li><a href="#fitur" className="hover:text-tp">Fitur</a></li>
              <li><a href="#layanan" className="hover:text-tp">Layanan</a></li>
              <li><a href="#cara" className="hover:text-tp">Cara kerja</a></li>
              <li><a href="#faq" className="hover:text-tp">FAQ</a></li>
            </ul>
          </div>
          <div>
            <h4 className="font-sora text-sm font-semibold text-tp">Kontribusi</h4>
            <ul className="mt-3 space-y-2 text-sm text-ts">
              <li><a href="https://github.com/awand795/YtubeDownloader" target="_blank" rel="noopener noreferrer" className="hover:text-tp">GitHub</a></li>
              <li><a href="https://github.com/awand795/YtubeDownloader/blob/main/CONTRIBUTING.md" target="_blank" rel="noopener noreferrer" className="hover:text-tp">CONTRIBUTING.md</a></li>
              <li><a href="https://github.com/awand795/YtubeDownloader/blob/main/CODE_OF_CONDUCT.md" target="_blank" rel="noopener noreferrer" className="hover:text-tp">Code of Conduct</a></li>
              <li><a href="https://github.com/awand795/YtubeDownloader/blob/main/LICENSE" target="_blank" rel="noopener noreferrer" className="hover:text-tp">License</a></li>
            </ul>
          </div>
          <div>
            <h4 className="font-sora text-sm font-semibold text-tp">Legal</h4>
            <ul className="mt-3 space-y-2 text-sm text-ts">
              <li><a href="#download" className="hover:text-tp">Unduh APK</a></li>
            </ul>
          </div>
        </div>
        <div className="mt-8 flex flex-col items-center justify-between gap-3 border-t border-stroke pt-6 md:flex-row">
          <span className="text-sm text-ts">© 2026 YtubeDownloader</span>
          <span className="text-xs text-td">Gunakan hanya untuk konten yang Anda miliki haknya.</span>
        </div>
      </div>
    </footer>
  );
}