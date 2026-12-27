use sha2::{Digest, Sha256};
use std::{
    collections::VecDeque,
    fs,
    io::Write,
    path::{Path, PathBuf},
    sync::Mutex,
};
use tauri::{
    ipc::{InvokeBody, Request, Response},
    State,
};
use tempfile::NamedTempFile;

pub struct Library {
    pub root: PathBuf,
    pub pending: Mutex<VecDeque<PathBuf>>,
}
impl Library {
    pub fn new(root: PathBuf) -> std::io::Result<Self> {
        fs::create_dir_all(root.join("documents"))?;
        Ok(Self {
            root,
            pending: Mutex::default(),
        })
    }
    pub fn file(&self, id: &str) -> Result<PathBuf, String> {
        if id.len() != 64 || !id.bytes().all(|c| c.is_ascii_hexdigit()) {
            return Err("INVALID_ID".into());
        }
        Ok(self.root.join("documents").join(format!("{id}.pdf")))
    }
    pub fn enqueue(&self, paths: impl Iterator<Item = PathBuf>) {
        if let Ok(mut q) = self.pending.lock() {
            q.extend(paths.filter(|p| {
                p.extension().is_some_and(|s| s.eq_ignore_ascii_case("pdf")) && p.is_file()
            }));
        }
    }
}
fn err(e: std::io::Error) -> String {
    format!("IO: {e}")
}
pub(crate) fn atomic(path: &Path, data: &[u8]) -> Result<(), String> {
    let mut temp = NamedTempFile::new_in(path.parent().ok_or("BAD_PATH")?).map_err(err)?;
    temp.write_all(data).map_err(err)?;
    temp.as_file().sync_all().map_err(err)?;
    temp.persist(path).map_err(|e| err(e.error))?;
    Ok(())
}
fn is_pdf(bytes: &[u8]) -> bool {
    bytes
        .iter()
        .take(1024)
        .copied()
        .collect::<Vec<_>>()
        .windows(5)
        .any(|s| s == b"%PDF-")
}
fn pdf_body<'a>(request: &'a Request<'_>) -> Result<&'a [u8], String> {
    match request.body() {
        InvokeBody::Raw(bytes) if is_pdf(bytes) => Ok(bytes),
        _ => Err("INVALID_PDF".into()),
    }
}
#[tauri::command]
pub fn read_library(db: State<Library>) -> Result<Option<String>, String> {
    match fs::read_to_string(db.root.join("library.json")) {
        Ok(s) => Ok(Some(s)),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(err(e)),
    }
}
#[tauri::command]
pub fn save_library(db: State<Library>, data: String) -> Result<(), String> {
    let value: serde_json::Value = serde_json::from_str(&data).map_err(|_| "INVALID_LIBRARY")?;
    if !value["books"].is_array() || !value["groups"].is_array() {
        return Err("INVALID_LIBRARY".into());
    }
    atomic(&db.root.join("library.json"), data.as_bytes())
}
#[tauri::command]
pub fn store_pdf(db: State<Library>, request: Request<'_>) -> Result<String, String> {
    save_pdf(&db, pdf_body(&request)?)
}

// Resolve only bundled assets. The WebView receives the small cover manifest,
// not the documents themselves. Preserve the content-addressed file layout.
#[tauri::command]
pub fn seed_samples(app: tauri::AppHandle, db: State<Library>) -> Result<(), String> {
    let assets = app.asset_resolver();
    for name in ["Hills.pdf", "Space.pdf", "Sea.pdf"] {
        let asset = assets.get(name.to_owned()).ok_or("MISSING_SAMPLE")?;
        if !is_pdf(asset.bytes()) {
            return Err("INVALID_PDF".into());
        }
        save_pdf(&db, asset.bytes())?;
    }
    Ok(())
}

fn save_pdf(db: &Library, data: &[u8]) -> Result<String, String> {
    let id = format!("{:x}", Sha256::digest(data));
    let target = db.file(&id)?;
    if !target.exists() {
        atomic(&target, data)?
    }
    Ok(id)
}
#[tauri::command]
pub fn read_pdf(db: State<Library>, id: String) -> Result<Response, String> {
    Ok(Response::new(fs::read(db.file(&id)?).map_err(err)?))
}
#[tauri::command]
pub fn forget_pdf(db: State<Library>, id: String) -> Result<(), String> {
    // Only remove an unreferenced copy after committing the new index.
    let index = fs::read_to_string(db.root.join("library.json")).map_err(err)?;
    if index.contains(&id) {
        return Err("IN_USE".into());
    }
    let file = db.file(&id)?;
    let cache = db.root.join("translations").join(&id);
    if cache.exists() {
        fs::remove_dir_all(cache).map_err(err)?;
    }
    fs::remove_file(file).map_err(err)
}
#[tauri::command]
pub fn pending_name(db: State<Library>) -> Option<String> {
    db.pending
        .lock()
        .ok()?
        .front()?
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
}
#[tauri::command]
pub fn pending_pdf(db: State<Library>) -> Result<Response, String> {
    let path = db
        .pending
        .lock()
        .map_err(|_| "BUSY")?
        .pop_front()
        .ok_or("NO_FILE")?;
    let bytes = fs::read(path).map_err(err)?;
    if !is_pdf(&bytes) {
        return Err("INVALID_PDF".into());
    }
    Ok(Response::new(bytes))
}
#[tauri::command]
pub async fn export_pdf(db: State<'_, Library>, request: Request<'_>) -> Result<bool, String> {
    let bytes = pdf_body(&request)?.to_owned();
    let Some(file) = rfd::AsyncFileDialog::new()
        .add_filter("PDF", &["pdf"])
        .set_file_name(
            match request
                .headers()
                .get("x-rpdf-kind")
                .and_then(|h| h.to_str().ok())
            {
                Some("translation") => "RPDF-Translation.pdf",
                Some("parallel") => "RPDF-Bilingual.pdf",
                _ => "RPDF-annotated.pdf",
            },
        )
        .save_file()
        .await
    else {
        return Ok(false);
    };
    let mut p = file.path().to_owned();
    if p.extension().is_none() {
        p.set_extension("pdf");
        if p.exists() {
            return Err("CHOOSE_PDF".into());
        }
    }
    let parent = p
        .parent()
        .ok_or("CHOOSE_PDF")?
        .canonicalize()
        .map_err(err)?;
    if !p.extension().is_some_and(|s| s.eq_ignore_ascii_case("pdf"))
        || parent.starts_with(db.root.canonicalize().map_err(err)?)
    {
        return Err("CHOOSE_PDF".into());
    }
    atomic(&p, &bytes)?;
    Ok(true)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn library_paths_and_copies() {
        let temp = tempfile::tempdir().unwrap();
        let lib = Library::new(temp.path().to_owned()).unwrap();
        assert!(lib.file("../bad").is_err());
        let p = lib.file(&"f".repeat(64)).unwrap();
        atomic(&p, b"%PDF-old").unwrap();
        atomic(&p, b"%PDF-new").unwrap();
        assert_eq!(fs::read(&p).unwrap(), b"%PDF-new");
        assert!(!is_pdf(b"not pdf"));
        lib.enqueue([p.clone(), temp.path().join("missing.pdf")].into_iter());
        assert_eq!(lib.pending.lock().unwrap().len(), 1);
    }
}
