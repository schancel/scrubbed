use std::env;
use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-env-changed=SCRUBBED_LIB_DIR");
    println!("cargo:rerun-if-env-changed=PKG_CONFIG_PATH");

    let is_unix = env::var_os("CARGO_CFG_UNIX").is_some();

    if let Ok(lib_dir) = env::var("SCRUBBED_LIB_DIR") {
        let lib_dir = lib_dir.trim();
        if !lib_dir.is_empty() {
            let resolved = PathBuf::from(lib_dir)
                .canonicalize()
                .unwrap_or_else(|_| PathBuf::from(lib_dir));
            let dir_str = resolved.display();
            println!("cargo:rustc-link-search=native={dir_str}");
            println!("cargo:rustc-link-lib=dylib=scrubbed");
            if is_unix {
                println!("cargo:rustc-link-arg=-Wl,-rpath,{dir_str}");
            }
            // Forward library directory to direct dependents (e.g. the `scrubbed`
            // crate) via Cargo's `DEP_SCRUBBED_LIB_DIR` metadata mechanism.
            println!("cargo:lib_dir={dir_str}");
            return;
        }
    }

    if try_pkg_config(is_unix) {
        return;
    }

    // Fall back to standard system library search paths.
    println!("cargo:rustc-link-lib=dylib=scrubbed");
}

fn try_pkg_config(is_unix: bool) -> bool {
    let output = match Command::new("pkg-config").args(["--libs", "scrubbed"]).output() {
        Ok(out) if out.status.success() => out,
        _ => return false,
    };

    let stdout = match String::from_utf8(output.stdout) {
        Ok(s) => s,
        Err(_) => return false,
    };

    let mut found_lib = false;
    let mut first_lib_dir: Option<String> = None;

    for token in stdout.split_whitespace() {
        if let Some(dir) = token.strip_prefix("-L") {
            if !dir.is_empty() {
                println!("cargo:rustc-link-search=native={dir}");
                if is_unix {
                    println!("cargo:rustc-link-arg=-Wl,-rpath,{dir}");
                }
                if first_lib_dir.is_none() {
                    first_lib_dir = Some(dir.to_owned());
                }
            }
        } else if let Some(lib) = token.strip_prefix("-l") {
            if !lib.is_empty() {
                if lib == "scrubbed" {
                    println!("cargo:rustc-link-lib=dylib={lib}");
                    found_lib = true;
                } else {
                    println!("cargo:rustc-link-lib={lib}");
                }
            }
        }
    }

    if let Some(dir) = first_lib_dir {
        println!("cargo:lib_dir={dir}");
    }

    if !found_lib {
        println!("cargo:rustc-link-lib=dylib=scrubbed");
    }

    true
}
