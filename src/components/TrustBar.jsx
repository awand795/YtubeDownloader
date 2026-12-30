export default function TrustBar() {
  const items = [
    { v: '17+', l: 'Layanan didukung' },
    { v: '100%', l: 'Di perangkat' },
    { v: '0', l: 'Iklan' },
    { v: 'Gratis', l: 'Tanpa biaya' },
  ];
  return (
    <section className="border-y border-stroke bg-surf">
      <div className="mx-auto grid max-w-6xl grid-cols-2 gap-4 px-5 py-6 md:grid-cols-4">
        {items.map((i) => (
          <div key={i.l} className="text-center">
            <div className="font-sora text-2xl font-bold text-coral">{i.v}</div>
            <div className="text-xs text-ts">{i.l}</div>
          </div>
        ))}
      </div>
    </section>
  );
}