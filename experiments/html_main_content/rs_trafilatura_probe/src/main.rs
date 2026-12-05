use rs_trafilatura::{extract_with_options, Options};
use serde_json::json;
use std::{env, fs, panic};

fn main() {
    // Only local files supplied as arguments; no URL context or network feature.
    panic::set_hook(Box::new(|_| eprintln!("rs-trafilatura extraction panic")));
    for path in env::args_os().skip(1) {
        let row = match fs::read_to_string(&path) {
            Ok(html) => match panic::catch_unwind(|| extract_with_options(&html, &Options::default())) {
                Ok(Ok(r)) => json!({
                    "status": if r.content_text.is_empty() {"abstained"} else {"selected"},
                    "text": r.content_text,
                    "page_type": r.metadata.page_type,
                    "classification_confidence": r.classification_confidence,
                    "confidence": r.extraction_quality,
                }),
                Ok(Err(_)) => json!({"status":"abstained","text":""}),
                Err(_) => json!({"status":"panic","text":""}),
            },
            Err(_) => json!({"status":"parse_failed","text":""}),
        };
        println!("{row}");
    }
}
