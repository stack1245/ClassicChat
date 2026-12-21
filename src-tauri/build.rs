fn main() {
    #[cfg(target_os = "macos")]
    {
        println!("cargo:rerun-if-changed=src/offline_mac.m");
        println!("cargo:rerun-if-changed=src/capture_mac.m");
        cc::Build::new()
            .file("src/offline_mac.m")
            .file("src/capture_mac.m")
            .flag("-fobjc-arc")
            .compile("classicchat_recovery");
        println!("cargo:rustc-link-lib=framework=WebKit");
        println!("cargo:rustc-link-lib=framework=Foundation");
    }
    tauri_build::build()
}
