// Streaming `--action-templates` JSONL writer backed by a background task.
// Port of `lib/bombadil-cli/src/action_templates.rs`.

/// Error raised when creating or writing the `--action-templates` file fails.
class ActionTemplatesError {
    message: string,

    function new(message: string) -> ActionTemplatesError throws never {
        ActionTemplatesError { message: message }
    }

    implements baml.ToString {
        function to_string(self) -> string throws never {
            self.message
        }
    }
}

/// CLI options for `--action-templates`.
class ActionTemplatesOptions {
    action_templates_path: string?,
}

/// Clap argument definition for `--action-templates <FILE>`.
function action_templates_arg() -> clap.Arg throws never {
    clap.Arg.new("action_templates_path")
        .long("action-templates")
        .value_name("FILE")
        .help(
            "Write the table of action templates that trace `actions_available` keys refer to (key, template as JSON) to this file, as JSON lines. A template is appended when it is first available. Without it no table is written.",
        )
}

/// Extracts `ActionTemplatesOptions` from parsed `clap.ArgMatches`.
function options_from_matches(matches: clap.ArgMatches) -> ActionTemplatesOptions throws never {
    ActionTemplatesOptions {
        action_templates_path: matches.get_one("action_templates_path"),
    }
}

/// The `--action-templates` file. It is created before the run, so an
/// unwritable path fails the command right away. A spawned task appends each
/// template when it is first seen, so a killed run still leaves its table.
class ActionTemplates {
    _registry: bombadil.model.TemplateRegistry,
    _writer: baml.future.Future<void, baml.errors.Io>,
    path: string,

    function create(options: ActionTemplatesOptions) -> ActionTemplates?
        throws ActionTemplatesError
    {
        let path = options.action_templates_path ?? return null;
        let file = _create_file(path) catch (e) {
            let io: baml.errors.Io => throw ActionTemplatesError.new(
                `creating action templates file ${path}: ${io.message}`,
            ),
            let ia: baml.errors.InvalidArgument => throw ActionTemplatesError.new(
                `creating action templates file ${path}: ${ia.message}`,
            ),
        };
        let (let registry, let rows_new) = bombadil.model.TemplateRegistry.with_channel();
        let writer = spawn {
            defer {
                file.close() catch (_) {
                    baml.errors.Io => {},
                };
            }
            bombadil.model.write_template_rows(rows_new, file);
        };
        ActionTemplates {
            _registry: registry,
            _writer: writer,
            path: path,
        }
    }

    function registry(self) -> bombadil.model.TemplateRegistry throws never {
        self._registry
    }

    /// Waits for the table to be written and closes the file.
    function finish(self) -> void throws ActionTemplatesError {
        self._registry.close();
        (await self._writer) catch (e) {
            let io: baml.errors.Io => throw ActionTemplatesError.new(
                `writing action templates to ${self.path}: ${io.message}`,
            ),
            let p: baml.panics.Panic => throw ActionTemplatesError.new(
                `action templates writer panicked: ${p.to_string()}`,
            ),
        };
    }
}

function _create_file(path: string) -> baml.fs.File
    throws baml.errors.Io | baml.errors.InvalidArgument
{
    if let parent: string = baml.path.parent(path) {
        if (parent) {
            baml.fs.mkdir(parent, baml.fs.MkdirOptions { recursive: true });
        }
    }
    baml.fs.open(path, "w")
}

// ============================================================================
// Tests (port of lib/bombadil-cli/src/action_templates.rs)
// ============================================================================

testset "action_templates" {
    test "rows_are_in_the_file_before_the_run_ends" {
        let directory = baml.fs.make_temp_dir("bombadil-at-");
        defer {
            baml.fs.remove_dir_all(directory) catch (_) {
                baml.errors.Io => {},
            };
        }
        let path = baml.path.join([directory, "new/templates.jsonl"]);
        let templates = ActionTemplates.create(ActionTemplatesOptions {
            action_templates_path: path,
        }) ?? baml.sys.panic("expected ActionTemplates");
        assert.is_true(baml.fs.exists(path));

        let tree = bombadil.tree.Tree.leaf(
            bombadil_browser.browser.actions.BrowserActionTemplate.back(),
        );
        templates
            .registry()
            .record<
                bombadil_browser.browser.actions.BrowserAction,
                bombadil_browser.browser.actions.BrowserActionTemplate,
            >(tree.leaves());
        let row = `{"key":"60e839e3a8241847","template":"Back"}\n`;

        let started = baml.time.Instant.now();
        while (baml.fs.read(path) != row) {
            assert.is_true(started.elapsed().to_seconds() < 10n);
            baml.sys.sleep(baml.time.Duration.from_milliseconds(5n));
        }

        templates.finish();
        assert.equal(baml.fs.read(path), row)
    }
}
