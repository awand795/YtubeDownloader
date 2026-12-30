export default function HowTo() {
  const steps = [
    { n: '1', t: 'Tempel tautan', d: 'Tempel tautan dari layanan yang didukung di kolom Beranda.' },
    { n: '2', t: 'Pilih kualitas', d: 'Pilih resolusi video atau kualitas audio yang tersedia.' },
    { n: '3', t: 'Unduh', d: 'Unduhan berjalan di foreground service dan tersimpan di perangkat.' },
  ];
  return (
    <section id="cara" className="mx-auto max-w-6xl px-5 py-16">
      <h2 className="font-sora text-2xl font-bold text-tp md:text-3xl">Cara kerja</h2>
      <div className="mt-8 grid gap-4 md:grid-cols-3">
        {steps.map((s) => (
          <div key={s.n} className="rounded-2xl border border-stroke bg-surf p-6">
            <div className="flex h-10 w-10 items-center justify-center rounded-full bg-coral font-sora font-bold text-white">
              {s.n}
            </div>
            <h3 className="mt-4 font-sora text-lg font-semibold text-tp">{s.t}</h3>
            <p className="mt-1 text-sm text-ts">{s.d}</p>
          </div>
        ))}
      </div>
    </section>
  );
}