import { platforms } from '../data';

const colorMap = { coral: 'text-coral', mint: 'text-mint', amber: 'text-amber' };

export default function Services() {
  return (
    <section id="layanan" className="mx-auto max-w-6xl px-5 py-16">
      <h2 className="font-sora text-2xl font-bold text-tp md:text-3xl">17 layanan didukung</h2>
      <p className="mt-2 max-w-2xl text-ts">Deteksi otomatis dari tautan atau teks yang ditempel.</p>
      <div className="mt-8 grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-6">
        {platforms.map((p) => (
          <div key={p.name} className="flex items-center gap-2 rounded-xl border border-stroke bg-surf px-3 py-2">
            <span className={`material-symbols-outlined text-lg ${colorMap[p.color]}`}>{p.icon}</span>
            <span className="text-sm text-tp">{p.name}</span>
          </div>
        ))}
      </div>
    </section>
  );
}