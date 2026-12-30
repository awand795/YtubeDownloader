import Navbar from './components/Navbar.jsx';
import Hero from './components/Hero.jsx';
import TrustBar from './components/TrustBar.jsx';
import AppPreview from './components/AppPreview.jsx';
import Features from './components/Features.jsx';
import Services from './components/Services.jsx';
import HowTo from './components/HowTo.jsx';
import FAQ from './components/FAQ.jsx';
import Contrib from './components/Contrib.jsx';
import CTA from './components/CTA.jsx';
import Footer from './components/Footer.jsx';

export default function App() {
  return (
    <div id="top" className="min-h-screen bg-bg">
      <Navbar />
      <Hero />
      <TrustBar />
      <AppPreview />
      <Features />
      <Services />
      <HowTo />
      <FAQ />
      <Contrib />
      <CTA />
      <Footer />
    </div>
  );
}