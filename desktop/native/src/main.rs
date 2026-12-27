#![cfg_attr(
    all(not(debug_assertions), target_os = "windows"),
    windows_subsystem = "windows"
)]
mod edition;
mod library;
mod model;
mod tex;
mod typesetter;
#[cfg(not(test))]
use library::*;
#[cfg(not(test))]
use model::*;
#[cfg(not(test))]
use tauri::Manager;

#[cfg(not(test))]
#[tauri::command]
fn smoke_url() -> Option<String> {
    if !cfg!(feature = "smoke") {
        return None;
    }
    let port = std::env::var("RPDF_PORT").ok()?.parse::<u16>().ok()?;
    Some(format!("http://127.0.0.1:{}/v1/chat/completions", port))
}
#[cfg(not(test))]
#[tauri::command]
fn smoke_status(app: tauri::AppHandle, report: String) {
    if cfg!(feature = "smoke") {
        let pass = report.starts_with("PASS ");
        if let Some(path) = std::env::var_os("RPDF_CHECK") {
            let _ = std::fs::write(std::path::PathBuf::from(path).join("result.txt"), report);
        }
        app.exit(if pass { 0 } else { 1 });
    }
}
#[cfg(not(test))]
fn main() {
    let builder = tauri::Builder::default();
    #[cfg(not(feature = "smoke"))]
    let builder = builder.plugin(tauri_plugin_single_instance::init(|app, args, dir| {
        if let Some(db) = app.try_state::<Library>() {
            db.enqueue(
                args.into_iter()
                    .skip(1)
                    .map(|s| std::path::Path::new(&dir).join(s)),
            );
        }
        if let Some(w) = app.get_webview_window("main") {
            let _ = w.unminimize();
            let _ = w.set_focus();
            let _ = w.eval("window.receivePDFs?.()");
        }
    }));
    builder
        .manage(typesetter::Installer::default())
        .manage(Sessions::default())
        .setup(|app| {
            #[cfg(feature = "smoke")]
            let root =
                std::path::PathBuf::from(std::env::var_os("RPDF_CHECK").expect("set RPDF_CHECK"));
            #[cfg(not(feature = "smoke"))]
            let root = app.path().app_local_data_dir()?;
            let library = Library::new(root)?;
            library.enqueue(std::env::args_os().skip(1).map(std::path::PathBuf::from));
            app.manage(library);
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            typesetter::typesetter_status,
            typesetter::install_typesetter,
            typesetter::cancel_typesetter,
            edition::edition_status,
            edition::save_translation_page,
            edition::compile_edition,
            edition::read_edition,
            edition::export_edition,
            read_library,
            save_library,
            store_pdf,
            seed_samples,
            read_pdf,
            pending_name,
            pending_pdf,
            forget_pdf,
            export_pdf,
            set_key,
            complete,
            stop_ai,
            smoke_status,
            smoke_url
        ])
        .run(tauri::generate_context!())
        .expect("RPDF could not start");
}
