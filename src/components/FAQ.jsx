import { useState } from 'react';
import { faqs } from '../data';

export default function FAQ() {
  const [open, setOpen] = useState(null);
  return (
    <section id="faq" className="mx-auto max-w-6xl px-5 py-16">
      <h2 className="font-sora text-2xl font-bold text-tp md:text-3xl">Pertanyaan umum</h2>
      <div className="mt-8 space-y-3">
        {faqs.map((f, i) => (
          <div key={f.q} className="rounded-2xl border border-stroke bg-surf">
            <button
              onClick={() => setOpen(open === i ? null : i)}
              className="flex w-full items-center justify-between px-5 py-4 text-left"
            >
              <span className="font-sora text-sm font-semibold text-tp">{f.q}</span>
              <span className="material-symbols-outlined text-ts">{open === i ? 'expand_less' : 'expand_more'}</span>
            </button>
            {open === i && <p className="px-5 pb-4 text-sm text-ts">{f.a}</p>}
          </div>
        ))}
      </div>
    </section>
  );
}