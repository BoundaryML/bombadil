fn main() {
    cc::Build::new()
        .file("c_src/libvoidstar_shim.c")
        .opt_level(3)
        .warnings(true)
        .warnings_into_errors(true)
        .flag("-Wextra")
        .compile("libvoidstar_shim");
    println!("cargo::rerun-if-changed=c_src/libvoidstar_shim.c");
}
