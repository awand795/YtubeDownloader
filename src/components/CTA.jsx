import { APK_URL, APK_NAME } from '../config';

export default function CTA() {
  return (
    <section id="download" className="mx-auto max-w-6xl px-5 py-16">
      <div className="rounded-3xl border border-stroke bg-surf p-8 text-center md:p-12">
        <h2 className="font-sora text-2xl font-bold text-tp md:text-3xl">Siap mengunduh?</h2>
        <p className="mt-2 text-ts">Unduh APK gratis dan mulai sekarang.</p>
        <a
          href={APK_URL}
          download={APK_NAME}
          className="mt-6 inline-flex items-center gap-2 rounded-full bg-coral px-8 py-3 font-semibold text-white transition hover:opacity-90"
        >
          <span className="material-symbols-outlined">download</span>
          Unduh APK
        </a>
      </div>
    </section>
  );
}