// Error types for specification loading, bundling, and evaluation.
// Port of `lib/bombadil/src/specification/result.rs`.

/// Category of specification failure.
enum SpecificationErrorKind {
    JS,
    IO,
    TranspilationError,
    SystemTimeError,
    OtherError,
}

/// Error raised while bundling, loading, or stepping a Bombadil specification.
class SpecificationError {
    kind: SpecificationErrorKind,
    message: string,
    diagnostics: string[],

    function js(message: string) -> SpecificationError throws never {
        SpecificationError {
            kind: SpecificationErrorKind.JS,
            message: message,
            diagnostics: [],
        }
    }

    function io(message: string) -> SpecificationError throws never {
        SpecificationError {
            kind: SpecificationErrorKind.IO,
            message: message,
            diagnostics: [],
        }
    }

    function transpilation(diagnostics: string[]) -> SpecificationError throws never {
        SpecificationError {
            kind: SpecificationErrorKind.TranspilationError,
            message: diagnostics.join("\n"),
            diagnostics: [...diagnostics],
        }
    }

    function system_time(message: string) -> SpecificationError throws never {
        SpecificationError {
            kind: SpecificationErrorKind.SystemTimeError,
            message: message,
            diagnostics: [],
        }
    }

    function other(message: string) -> SpecificationError throws never {
        SpecificationError {
            kind: SpecificationErrorKind.OtherError,
            message: message,
            diagnostics: [],
        }
    }

    function from_js_error(error: boa_js.JsError) -> SpecificationError throws never {
        let kind = match (error.kind) {
            boa_js.JsErrorKind.Specification => SpecificationErrorKind.OtherError,
            _ => SpecificationErrorKind.JS,
        };
        let message = match (error.kind) {
            boa_js.JsErrorKind.Specification => error.message,
            _ => error.to_string(),
        };
        SpecificationError {
            kind: kind,
            message: message,
            diagnostics: [],
        }
    }

    function from_bundle_error(error: oxc_bundler.BundleError) -> SpecificationError throws never {
        match (error.kind) {
            oxc_bundler.BundleErrorKind.ParseError | oxc_bundler.BundleErrorKind.SemanticError =>
                SpecificationError.transpilation([error.message]),
            oxc_bundler.BundleErrorKind.IoError => SpecificationError.io(error.message),
            _ => SpecificationError.other(error.message),
        }
    }

    function from_io_error(error: baml.errors.Io) -> SpecificationError throws never {
        SpecificationError.io(error.to_string())
    }

    function to_driver_error(self) -> root.driver.DriverError throws never {
        root.driver.DriverError.new(self.to_string())
    }

    implements baml.ToString {
        function to_string(self) -> string {
            match (self.kind) {
                SpecificationErrorKind.TranspilationError => {
                    if (self.diagnostics.length() > 0) {
                        self.diagnostics.map((d) -> { `${d}\n` }).join("")
                    } else {
                        self.message
                    }
                },
                _ => self.message,
            }
        }
    }
}

testset "result" {
    test "error_display_and_conversions" {
        assert.equal(
            SpecificationError.js("ReferenceError: x").to_string(),
            "ReferenceError: x",
        );
        assert.equal(SpecificationError.io("not found").to_string(), "not found");
        assert.equal(
            SpecificationError.system_time("clock skew").to_string(),
            "clock skew",
        );
        assert.equal(
            SpecificationError.other("bad export").to_string(),
            "bad export",
        );
        assert.equal(
            SpecificationError.transpilation(["line 1", "line 2"]).to_string(),
            "line 1\nline 2\n",
        );

        let js_spec = boa_js.JsError {
            kind: boa_js.JsErrorKind.Specification,
            name: "SpecificationError",
            message: "unknown export",
            stack: "",
        };
        let conv_spec = SpecificationError.from_js_error(js_spec);
        assert.equal(conv_spec.kind, SpecificationErrorKind.OtherError);
        assert.equal(conv_spec.to_string(), "unknown export");

        let js_rt = boa_js.JsError {
            kind: boa_js.JsErrorKind.Runtime,
            name: "RangeError",
            message: "invalid",
            stack: "",
        };
        let conv_rt = SpecificationError.from_js_error(js_rt);
        assert.equal(conv_rt.kind, SpecificationErrorKind.JS);
        assert.equal(conv_rt.to_string(), "RangeError: invalid");

        let driver_err = conv_rt.to_driver_error();
        assert.equal(driver_err.to_string(), "RangeError: invalid")
    }
}
