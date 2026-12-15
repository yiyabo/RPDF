//! Local, resumable translation cache. The source PDF is content-addressed.
//! The translation namespace also distinguishes endpoint, model, mode, target and glossary.
use crate::{
    library::{atomic, Library},
    tex,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeSet,
    env, fs,
    io::Write,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};
use tauri::{ipc::Response, State};

type Result<T> = std::result::Result<T, String>;
fn io(e: std::io::Error) -> String {
    format!("IO: {e}")
}
fn encode<T: Serialize>(v: &T) -> Result<Vec<u8>> {
    serde_json::to_vec(v).map_err(|_| "CACHE".into())
}
fn read<T: serde::de::DeserializeOwned>(path: &Path) -> Result<T> {
    serde_json::from_slice(&fs::read(path).map_err(io)?).map_err(|_| "CACHE".into())
}

#[derive(Deserialize, Serialize, Clone)]
pub struct Edition {
    id: String,
    model: String,
    url: String,
    language: String,
    mode: String,
    terms: String,
    pages: u32,
}
impl Edition {
    fn path(&self, db: &Library) -> Result<PathBuf> {
        if !db.file(&self.id)?.is_file()
            || self.pages == 0
            || self.pages > 100000
            || !matches!(self.mode.as_str(), "text" | "vision")
            || self.language.len() > 64
            || self.terms.len() > 6000
            || self.model.len() > 500
            || self.url.len() > 8192
        {
            return Err("INVALID_EDITION".into());
        }
        let key = format!("{:x}", Sha256::digest(encode(self)?));
        Ok(db.root.join("translations").join(&self.id).join(key))
    }
}
#[derive(Deserialize, Serialize)]
pub struct Block {
    kind: String,
    text: String,
    #[serde(default)]
    image: bool,
}
#[derive(Deserialize, Serialize)]
pub struct Page {
    number: u32,
    blocks: Vec<Block>,
    review: bool,
}
#[derive(Deserialize, Serialize, Debug)]
pub struct Map {
    starts: Vec<u32>,
    review: BTreeSet<u32>,
    figures: u32,
    equations: u32,
}
#[derive(Serialize)]
pub struct Status {
    pages: Vec<u32>,
    map: Option<Map>,
    compiler: bool,
    text: bool,
}
pub(crate) fn system_engine() -> Option<PathBuf> {
    #[cfg(feature = "smoke")]
    if env::var_os("RPDF_TEST_CLEAN_TEX").is_some() {
        return None;
    }
    let name = if cfg!(windows) {
        "xelatex.exe"
    } else {
        "xelatex"
    };
    let mut dirs: Vec<PathBuf> = env::split_paths(&env::var_os("PATH").unwrap_or_default())
        .filter(|d| d.is_absolute())
        .collect();
    #[cfg(windows)]
    {
        if let Some(d) = env::var_os("ProgramFiles") {
            dirs.push(PathBuf::from(d).join("MiKTeX/miktex/bin/x64"))
        }
        if let Some(d) = env::var_os("LOCALAPPDATA") {
            dirs.push(PathBuf::from(d).join("Programs/MiKTeX/miktex/bin/x64"))
        }
        if let Ok(it) = fs::read_dir(r"C:\texlive") {
            let mut versions: Vec<_> = it.flatten().map(|x| x.path().join("bin/windows")).collect();
            versions.sort();
            dirs.extend(versions.into_iter().rev())
        }
    }
    #[cfg(not(windows))]
    dirs.extend(["/usr/bin", "/usr/local/bin", "/Library/TeX/texbin"].map(PathBuf::from));
    dirs.into_iter()
        .map(|p| p.join(name))
        .find(|file| file.is_file())
}
fn page_file(n: u32) -> String {
    format!("page-{n}.json")
}
fn plate(n: u32, i: usize) -> String {
    format!("plate-{n}-{i}.png")
}

#[tauri::command]
pub fn edition_status(db: State<Library>, spec: Edition) -> Result<Status> {
    let root = spec.path(&db)?;
    let mut pages = Vec::new();
    if root.is_dir() {
        for f in fs::read_dir(&root).map_err(io)?.flatten() {
            if let Some(n) = f
                .file_name()
                .to_string_lossy()
                .strip_prefix("page-")
                .and_then(|x| x.strip_suffix(".json"))
                .and_then(|s| s.parse::<u32>().ok())
            {
                if n > 0
                    && n <= spec.pages
                    && read::<Page>(&f.path()).is_ok_and(|p| p.number == n && !p.blocks.is_empty())
                {
                    pages.push(n)
                }
            }
        }
    }
    let edition = root.join("edition");
    let map = if edition.join("Translation.pdf").is_file() {
        read::<Map>(&edition.join("map.json"))
            .ok()
            .filter(|m| m.starts.len() == spec.pages as usize)
    } else {
        None
    };
    Ok(Status {
        pages,
        map,
        compiler: crate::typesetter::managed(&db.root)
            .or_else(system_engine)
            .is_some(),
        text: root.join("Translation.txt").is_file(),
    })
}
#[tauri::command]
pub fn save_translation_page(
    db: State<Library>,
    spec: Edition,
    page: Page,
    images: Vec<String>,
) -> Result<()> {
    let root = spec.path(&db)?;
    if page.number == 0
        || page.number > spec.pages
        || page.blocks.is_empty()
        || page.blocks.len() > 1200
        || images.len() > 48
    {
        return Err("INVALID_PAGE".into());
    }
    fs::create_dir_all(&root).map_err(io)?;
    let mut sources = images.iter();
    for (i, block) in page.blocks.iter().enumerate() {
        if block.image {
            let png = STANDARD
                .decode(sources.next().ok_or("NO_IMAGE")?)
                .map_err(|_| "BAD_IMAGE")?;
            if block.kind != "figure"
                || !png.starts_with(b"\x89PNG\r\n\x1a\n")
                || png.len() > 40_000_000
            {
                return Err("BAD_IMAGE".into());
            }
            atomic(&root.join(plate(page.number, i)), &png)?;
        }
    }
    if sources.next().is_some() {
        return Err("INVALID_PAGE".into());
    }
    atomic(&root.join(page_file(page.number)), &encode(&page)?)
}

fn assemble(root: &Path, job: &Path, spec: &Edition, formulas: bool) -> Result<Map> {
    let mut doc = tex::preamble(&spec.language);
    let mut plain = String::new();
    let mut map = Map {
        starts: vec![],
        review: BTreeSet::new(),
        figures: 0,
        equations: 0,
    };
    fs::create_dir_all(job.join("figures")).map_err(io)?;
    for n in 1..=spec.pages {
        let p: Page = read(&root.join(page_file(n)))?;
        if n != p.number || p.blocks.is_empty() {
            return Err("CACHE".into());
        }
        if p.review {
            map.review.insert(n);
        }
        doc.push_str(&format!("\n\\Source{{{n}}}\n"));
        plain.push_str(&format!("\n[ {n} ]\n\n"));
        let fit = p.blocks.len() < 120
            && p.blocks
                .iter()
                .map(|b| b.text.chars().count())
                .sum::<usize>()
                < 6500
            && p.blocks.iter().filter(|b| b.image).count() <= 5;
        if fit {
            doc.push_str("\\BeginFit\n")
        }
        for (i, b) in p.blocks.iter().enumerate() {
            let s = b.text.trim();
            if b.image && b.kind == "figure" {
                let f = plate(n, i);
                let filename = format!("figures/{f}");
                fs::copy(root.join(f), job.join(&filename)).map_err(io)?;
                doc.push_str(&format!("\\RImage{{{filename}}}\n"));
                plain.push_str(&format!("[{filename}]\n\n"));
                map.figures += 1;
                continue;
            }
            plain.push_str(s);
            plain.push_str("\n\n");
            if b.kind == "equation" && formulas {
                if let Some(eq) = tex::equation(s) {
                    map.equations += 1;
                    doc.push_str(&eq);
                    doc.push('\n');
                    continue;
                }
            }
            if matches!(b.kind.as_str(), "equation" | "figure" | "uncertain")
                || (!formulas && s.contains('$'))
            {
                map.review.insert(n);
            }
            let cmd = match b.kind.as_str() {
                "title" => "RTitle",
                "heading" => "RHead",
                "metadata" => "RMeta",
                "caption" | "uncertain" | "figure" => "RCaption",
                "reference" => "RRef",
                _ => "RBody",
            };
            doc.push_str(&format!("\\{cmd}{{{}}}\n", tex::prose(s, formulas)));
        }
        if fit {
            doc.push_str("\\EndFit\n")
        }
    }
    doc.push_str("\\end{document}\n");
    fs::write(job.join("Translation.tex"), doc).map_err(io)?;
    atomic(&root.join("Translation.txt"), plain.as_bytes())?;
    Ok(map)
}

fn launch(job: &Path, exe: &Path, args: &[&str], managed: Option<&Path>) -> Result<()> {
    let mut cmd = Command::new(exe);
    cmd.current_dir(job)
        .args(args)
        .env_clear()
        .env("openin_any", "p")
        .env("openout_any", "p")
        .env("MIKTEX_ENABLE_INSTALLER", "0")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    for name in [
        "PATH",
        "HOME",
        "LANG",
        "SystemRoot",
        "USERPROFILE",
        "APPDATA",
        "LOCALAPPDATA",
        "PROGRAMDATA",
        "WINDIR",
        "SystemDrive",
        "TEMP",
        "TMP",
        "TMPDIR",
        "ProgramFiles",
        "ProgramFiles(x86)",
        "ComSpec",
        "PATHEXT",
    ] {
        if let Some(v) = env::var_os(name) {
            cmd.env(name, v);
        }
    }
    if let Some(root) = managed {
        let bin = exe.parent().ok_or("NO_TEX")?;
        let path = env::var_os("PATH").unwrap_or_default();
        cmd.env(
            "PATH",
            env::join_paths(std::iter::once(bin.to_owned()).chain(env::split_paths(&path)))
                .map_err(|_| "NO_TEX")?,
        );
        for (name, dir) in [
            ("TEXMFHOME", root.join("addons")),
            ("TEXMFVAR", job.join("var")),
            ("TEXMFCONFIG", job.join("config")),
        ] {
            cmd.env(name, dir.to_string_lossy().replace('\\', "/"));
        }
    }
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000);
    }
    let mut child = cmd.spawn().map_err(io)?;
    let start = Instant::now();
    loop {
        if let Some(status) = child.try_wait().map_err(io)? {
            if !status.success() {
                #[cfg(feature = "smoke")]
                if let Ok(log) = fs::read(job.join("Translation.log")) {
                    let end = log.len().saturating_sub(2000);
                    eprintln!(
                        "TeX fixture error: {}",
                        String::from_utf8_lossy(&log[end..])
                    );
                }
                return Err("TEX_FAILED".into());
            }
            break;
        }
        if start.elapsed() > Duration::from_secs(180) {
            let _ = child.kill();
            let _ = child.wait();
            return Err("TEX_TIMEOUT".into());
        }
        thread::sleep(Duration::from_millis(90));
    }
    Ok(())
}

// A separate PDF driver avoids shell parsing of machine-specific install paths.
fn compile(job: &Path, exe: &Path, map: &mut Map, total: u32, managed: bool) -> Result<()> {
    let mut args = vec![
        "-no-shell-escape",
        "-interaction=nonstopmode",
        "-halt-on-error",
        "-file-line-error",
    ];
    let tree = if managed {
        args.push("-no-pdf");
        Some(exe.ancestors().nth(3).ok_or("NO_TEX")?)
    } else {
        None
    };
    args.push("Translation.tex");
    launch(job, exe, &args, tree)?;
    if managed {
        let driver = exe.with_file_name(if cfg!(windows) {
            "xdvipdfmx.exe"
        } else {
            "xdvipdfmx"
        });
        launch(
            job,
            &driver,
            &["-q", "-E", "-o", "Translation.pdf", "Translation.xdv"],
            tree,
        )?;
    }
    let log = fs::read(job.join("Translation.log")).map_err(io)?;
    let mut n = 0;
    for line in String::from_utf8_lossy(&log).lines() {
        if let Some(s) = line.trim().strip_prefix("RPDFSTART:") {
            let (num, start) = s.split_once(':').ok_or("MAP")?;
            n += 1;
            let page = start.parse::<u32>().map_err(|_| "MAP")?;
            if num.parse::<u32>() != Ok(n)
                || (n == 1 && page != 1)
                || map.starts.last().is_some_and(|v| *v >= page)
            {
                return Err("MAP".into());
            }
            map.starts.push(page)
        }
        if n > 0
            && ["Missing character:", "Overfull \\hbox", "Overfull \\vbox"]
                .iter()
                .any(|s| line.contains(s))
        {
            map.review.insert(n);
        }
    }
    if n != total || !job.join("Translation.pdf").is_file() {
        return Err("MAP".into());
    }
    Ok(())
}

pub(crate) fn probe(exe: &Path, managed: bool) -> Result<()> {
    let tmp = tempfile::tempdir().map_err(io)?;
    let doc = tex::preamble("简体中文")
        + r"
\Source{1}
\RHead{排版测试}
\RBody{中文与 English}
\RFormula{\frac{a}{b}=x}{1}
\end{document}
";
    fs::write(tmp.path().join("Translation.tex"), doc).map_err(io)?;
    let mut map = Map {
        starts: vec![],
        review: BTreeSet::new(),
        figures: 0,
        equations: 1,
    };
    compile(tmp.path(), exe, &mut map, 1, managed)?;
    if !map.review.is_empty()
        || !fs::read(tmp.path().join("Translation.pdf"))
            .map_err(io)?
            .starts_with(b"%PDF-")
    {
        return Err("TEX_PROBE".into());
    }
    Ok(())
}

fn build(root: &Path, spec: &Edition, private: Option<PathBuf>) -> Result<Map> {
    let work = tempfile::Builder::new()
        .prefix("typeset-")
        .tempdir_in(root)
        .map_err(io)?;
    let mut map = assemble(root, work.path(), spec, true)?;
    let managed = private.is_some();
    let exe = private.or_else(system_engine).ok_or("NO_TEX")?;
    if let Err(error) = compile(work.path(), &exe, &mut map, spec.pages, managed) {
        if error != "TEX_FAILED" {
            return Err(error);
        }
        map = assemble(root, work.path(), spec, false)?;
        compile(work.path(), &exe, &mut map, spec.pages, managed)?;
    }
    fs::write(work.path().join("map.json"), encode(&map)?).map_err(io)?;
    let dest = root.join("edition");
    let backup = work.path().with_extension("prev");
    if dest.exists() {
        fs::rename(&dest, &backup).map_err(io)?
    }
    if let Err(e) = fs::rename(work.path(), &dest) {
        if backup.exists() {
            let _ = fs::rename(&backup, &dest);
        }
        return Err(io(e));
    }
    if backup.exists() {
        let _ = fs::remove_dir_all(backup);
    }
    Ok(map)
}

#[tauri::command]
pub async fn compile_edition(db: State<'_, Library>, spec: Edition) -> Result<Map> {
    let dir = spec.path(&db)?;
    let private = crate::typesetter::managed(&db.root);
    tauri::async_runtime::spawn_blocking(move || build(&dir, &spec, private))
        .await
        .map_err(|_| "TEX_FAILED")?
}
#[tauri::command]
pub fn read_edition(db: State<Library>, spec: Edition) -> Result<Response> {
    let p = spec.path(&db)?.join("edition/Translation.pdf");
    Ok(Response::new(fs::read(p).map_err(io)?))
}

fn copy_sources(src: &Path, target: &Path) -> Result<()> {
    fs::create_dir(target).map_err(io)?;
    fs::create_dir(target.join("figures")).map_err(io)?;
    fs::copy(src.join("Translation.tex"), target.join("Translation.tex")).map_err(io)?;
    for entry in fs::read_dir(src.join("figures")).map_err(io)? {
        let entry = entry.map_err(io)?;
        if entry.file_type().map_err(io)?.is_file()
            && entry.path().extension().is_some_and(|ext| ext == "png")
        {
            fs::copy(entry.path(), target.join("figures").join(entry.file_name())).map_err(io)?;
        }
    }
    Ok(())
}
#[tauri::command]
pub async fn export_edition(db: State<'_, Library>, spec: Edition, kind: String) -> Result<bool> {
    let dir = spec.path(&db)?;
    let base = db.root.canonicalize().map_err(io)?;
    let Some(folder) = rfd::AsyncFileDialog::new().pick_folder().await else {
        return Ok(false);
    };
    let target = folder.path().canonicalize().map_err(io)?;
    if target.starts_with(base) {
        return Err("PROTECTED_DESTINATION".into());
    }
    let name = match kind.as_str() {
        "text" => "RPDF-Translation.txt",
        "tex" => "RPDF-LaTeX",
        _ => return Err("INVALID_KIND".into()),
    };
    let dest = target.join(name);
    if dest.exists() {
        return Err("EXISTS".into());
    }
    if kind == "text" {
        let bytes = fs::read(dir.join("Translation.txt")).map_err(io)?;
        fs::File::create_new(dest)
            .map_err(io)?
            .write_all(&bytes)
            .map_err(io)?;
    } else {
        copy_sources(&dir.join("edition"), &dest)?
    }
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cache_is_scoped_and_rejects_invalid_paths() {
        let d = tempfile::tempdir().unwrap();
        let db = Library::new(d.path().to_owned()).unwrap();
        let mut spec = Edition {
            id: "f".repeat(64),
            url: "https://example.org".into(),
            model: "model".into(),
            terms: "/../".into(),
            language: "English".into(),
            mode: "vision".into(),
            pages: 1,
        };
        fs::write(db.file(&spec.id).unwrap(), b"%PDF-dummy").unwrap();
        let path = spec.path(&db).unwrap();
        assert!(path.starts_with(d.path()));
        spec.terms.clear();
        assert_ne!(path, spec.path(&db).unwrap());
        spec.id = "../oops".into();
        assert!(spec.path(&db).is_err());
    }
}
