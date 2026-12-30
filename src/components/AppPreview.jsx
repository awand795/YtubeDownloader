const screens = [
  { label: 'Beranda', file: 'beranda.png' },
  { label: 'Unduhan', file: 'unduhan.png' },
  { label: 'Hasil kualitas', file: 'hasil.png' },
  { label: 'TeraBox', file: 'terabox.png' },
  { label: 'Pengaturan', file: 'pengaturan.png' },
];

export default function AppPreview() {
  return (
    <section className="mx-auto max-w-6xl px-5 py-16">
      <h2 className="font-sora text-2xl font-bold text-tp md:text-3xl">Cuplikan aplikasi</h2>
      <p className="mt-2 max-w-2xl text-ts">
        Tampilan arang + koral, kartu datar bergaris tipis, tanpa gradien.
      </p>

      <div className="mt-8 flex gap-5 overflow-x-auto pb-4 md:grid md:grid-cols-5 md:overflow-visible md:pb-0">
        {screens.map((s) => (
          <div key={s.label} className="flex w-44 shrink-0 flex-col items-center md:w-auto">
            <div className="relative w-full rounded-[34px] border-[8px] border-stroke bg-surf p-1.5 shadow-xl">
              <div className="absolute left-1/2 top-2 h-4 w-16 -translate-x-1/2 rounded-full bg-bg" />
              <div className="aspect-[9/16] overflow-hidden rounded-[24px] bg-bg">
                <img
                  src={`/screens/${s.file}`}
                  alt={`Cuplikan layar ${s.label}`}
                  loading="lazy"
                  className="h-full w-full object-cover object-top"
                />
              </div>
            </div>
            <p className="mt-3 text-center text-xs text-ts">{s.label}</p>
          </div>
        ))}
      </div>
    </section>
  );
}