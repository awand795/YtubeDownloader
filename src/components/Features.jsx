import { features } from '../data';

export default function Features() {
  return (
    <section id="fitur" className="mx-auto max-w-6xl px-5 py-16">
      <h2 className="font-sora text-2xl font-bold text-tp md:text-3xl">Fitur utama</h2>
      <p className="mt-2 max-w-2xl text-ts">Semua berjalan di perangkat Anda, tanpa server pihak ketiga.</p>
      <div className="mt-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {features.map((f) => (
          <div key={f.title} className="rounded-2xl border border-stroke bg-surf p-5">
            <span className="material-symbols-outlined text-coral">{f.icon}</span>
            <h3 className="mt-3 font-sora text-base font-semibold text-tp">{f.title}</h3>
            <p className="mt-1 text-sm text-ts">{f.desc}</p>
          </div>
        ))}
      </div>
    </section>
  );
}