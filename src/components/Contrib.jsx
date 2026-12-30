const ways = [
  { icon: 'bug_report', title: 'Laporkan Bug', desc: 'Temukan masalah? Buka issue dengan langkah reproduksi.' },
  { icon: 'lightbulb', title: 'Usulkan Fitur', desc: 'Punya ide? Diskusikan di issue enhancement.' },
  { icon: 'merge', title: 'Pull Request', desc: 'Fork, buat branch, kirim PR ke main.' },
];

export default function Contrib() {
  return (
    <section id="kontribusi" className="mx-auto max-w-6xl px-5 py-16">
      <div className="rounded-2xl border border-stroke bg-surf p-6 md:p-10">
        <h2 className="font-sora text-2xl font-bold text-tp md:text-3xl">Kontribusi</h2>
        <p className="mt-3 max-w-2xl text-ts">
          YtubeDownloader open source. Anda bisa membantu: laporkan bug, usulkan fitur, atau kirim pull request.
          Baca panduan kontribusi sebelum mulai.
        </p>
        <div className="mt-6 flex flex-wrap gap-3">
          <a
            href="https://github.com/awand795/YtubeDownloader"
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-2 rounded-full bg-coral px-6 py-3 font-semibold text-white transition hover:opacity-90"
          >
            <span className="material-symbols-outlined">code</span>
            Kontribusi di GitHub
          </a>
          <a
            href="https://github.com/awand795/YtubeDownloader/blob/main/CONTRIBUTING.md"
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-2 rounded-full border border-stroke px-6 py-3 font-semibold text-tp transition hover:border-ts"
          >
            Baca Panduan Kontribusi
          </a>
        </div>

        <div className="mt-8 grid gap-4 md:grid-cols-3">
          {ways.map((w) => (
            <div key={w.title} className="rounded-xl border border-stroke bg-bg p-4">
              <span className="material-symbols-outlined text-coral">{w.icon}</span>
              <h3 className="mt-2 font-sora text-base font-semibold text-tp">{w.title}</h3>
              <p className="mt-1 text-sm text-ts">{w.desc}</p>
            </div>
          ))}
        </div>
      </div>
    </section>
  );
}