//! Entri desktop, dipakai untuk mengembangkan UI tanpa perangkat Android.

fn main() {
    if let Err(err) = ytube_downloader::run() {
        eprintln!("YtubeDownloader: {err}");
        std::process::exit(1);
    }
}
