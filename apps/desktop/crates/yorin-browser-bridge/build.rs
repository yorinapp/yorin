//! Generates the `allow-result` permission of the plugin's only command.
const COMMANDS: &[&str] = &["result"];

fn main() {
    tauri_plugin::Builder::new(COMMANDS).build();
}
