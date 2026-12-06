use std::env;

fn main() {
    println!("cargo:rerun-if-env-changed=DEP_SCRUBBED_LIB_DIR");

    if env::var_os("CARGO_CFG_UNIX").is_some() {
        if let Ok(lib_dir) = env::var("DEP_SCRUBBED_LIB_DIR") {
            let lib_dir = lib_dir.trim();
            if !lib_dir.is_empty() {
                println!("cargo:rustc-link-arg=-Wl,-rpath,{lib_dir}");
            }
        }
    }
}
