// Entry point for `baml pack --native -p bombadil_cli main`.
// Port of `lib/bombadil-cli/src/main.rs`.

function main() -> void throws never {
    antithesis_fuzzer.antithesis_init();
    let code = run_cli(baml.sys.argv());
    if (code != 0) {
        baml.sys.exit(code);
    }
}
