use baml_pty_ghostty::{
    BamlBytes, BamlStr, Throws, impls, root::TerminalError,
};

baml_pty_ghostty::link!(pub struct Package);

// <baml> Written by baml. Edits in here are replaced.
pub mod ghostty_terminal;
pub mod grid;
pub mod raw_pty;
// </baml>

impl impls::root::Namespace for Package {
    type RawPty = raw_pty::RawPty;
    type GhosttyTerminal = ghostty_terminal::GhosttyTerminal;
    type GridSnapshot = grid::GridSnapshot;

    fn render_snapshot_screen(
        snapshot: BamlBytes,
        scroll_offset: Option<i64>,
        color: bool,
    ) -> Result<Vec<BamlStr>, Throws<TerminalError>> {
        let lines = ghostty_terminal::render_snapshot_screen_impl(
            snapshot.as_slice(),
            scroll_offset,
            color,
        )?;
        Ok(lines.into_iter().map(BamlStr::from).collect())
    }
}
