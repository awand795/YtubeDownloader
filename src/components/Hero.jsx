import { APK_URL, APK_NAME, APK_SIZE } from '../config';

export default function Hero() {
  return (
    <section id="top" className="relative overflow-hidden">
      <div className="mx-auto grid max-w-6xl gap-10 px-5 py-16 md:grid-cols-2 md:py-24">
        <div className="flex flex-col justify-center">
          <span className="mb-4 inline-flex w-fit items-center gap-2 rounded-full border border-stroke bg-surf px-3 py-1 text-xs text-ts">
            <span className="h-2 w-2 rounded-full bg-mint" />
            Aplikasi Android gratis
          </span>
          <h1 className="font-sora text-4xl font-extrabold leading-tight text-tp md:text-5xl">
            Unduh video &amp; audio dari{' '}
            <span className="text-coral">17+ layanan</span>
          </h1>
          <p className="mt-4 max-w-lg text-base text-ts md:text-lg">
            Tempel tautan dari YouTube, Instagram, Facebook, TikTok, X, Pinterest, Reddit, LinkedIn,
            Snapchat, Vimeo, Dailymotion, Twitch, SoundCloud, Likee, Bilibili, Weibo, dan TeraBox.
            Pilih kualitas, lalu unduh.
          </p>
          <div className="mt-7 flex flex-wrap items-center gap-3">
            <a
              href={APK_URL}
              download={APK_NAME}
              className="inline-flex items-center gap-2 rounded-full bg-coral px-6 py-3 font-semibold text-white transition hover:opacity-90"
            >
              <span className="material-symbols-outlined">download</span>
              Unduh APK
            </a>
            <a
              href="#cara"
              className="inline-flex items-center gap-2 rounded-full border border-stroke px-6 py-3 font-semibold text-tp transition hover:border-ts"
            >
              Cara kerja
            </a>
          </div>
          <p className="mt-3 text-xs text-td">{APK_SIZE} • Android 7.0+</p>
        </div>

        {/* Phone mockup */}
        <div className="flex items-center justify-center">
          <div className="relative h-[520px] w-[260px] rounded-[40px] border-[10px] border-stroke bg-surf p-2 shadow-2xl">
            <div className="absolute left-1/2 top-3 h-5 w-24 -translate-x-1/2 rounded-full bg-bg" />
            <div className="h-full w-full overflow-hidden rounded-[28px] bg-bg">
              <div className="flex items-center justify-between bg-surf px-4 py-3">
                <span className="font-sora text-sm font-bold text-tp">YtubeDownloader</span>
                <span className="material-symbols-outlined text-ts">settings</span>
              </div>
              <div className="p-4">
                <div className="rounded-xl border border-stroke bg-surf p-3">
                  <p className="text-xs text-td">Tempel tautan</p>
                  <p className="mt-1 truncate text-sm text-tp">https://youtube.com/watch?v=...</p>
                </div>
                <button className="mt-3 w-full rounded-xl bg-coral py-2 text-sm font-semibold text-white">
                  Analisa
                </button>
                <div className="mt-4 space-y-2">
                  {['1080p • Video+Audio', '720p • Video+Audio', 'Audio • M4A', 'Audio • MP3 320'].map((q) => (
                    <div key={q} className="flex items-center justify-between rounded-lg border border-stroke bg-surf px-3 py-2 text-xs text-tp">
                      <span>{q}</span>
                      <span className="material-symbols-outlined text-mint">download</span>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}