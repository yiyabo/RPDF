//! Install a private TeX tree. The webview supplies no URLs, paths or commands.
//! Check each digest *before* extracting, then exercise RPDF's actual template.
use crate::{edition, library::Library};
use reqwest::{redirect, Client};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs,
    io::{Cursor, Read, Write},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, LazyLock, Mutex,
    },
    time::Duration,
};
use tauri::{ipc::Channel, State};
type Result<T> = std::result::Result<T, String>;
#[derive(Deserialize)]
struct Part {
    file: String,
    size: u64,
    sha256: String,
    offset: Option<usize>,
}
#[derive(Deserialize)]
struct Manifest {
    version: String,
    release: String,
    mirrors: Vec<String>,
    platforms: BTreeMap<String, Part>,
    packages: Vec<Part>,
}
static MANIFEST: LazyLock<Manifest> = LazyLock::new(|| {
    serde_json::from_str(include_str!("../../../Resources/Typesetter.json"))
        .expect("bundled TeX manifest")
});
fn platform() -> &'static str {
    if cfg!(target_os = "macos") {
        "macos"
    } else if cfg!(all(target_os = "windows", target_arch = "x86_64")) {
        "windows"
    } else if cfg!(all(
        target_os = "linux",
        target_arch = "x86_64",
        target_env = "gnu"
    )) {
        "linux"
    } else {
        "unsupported"
    }
}
fn exe(root: &Path, os: &str) -> PathBuf {
    root.join(match os {
        "macos" => "bin/universal-darwin/xelatex",
        "windows" => "bin/windows/xelatex.exe",
        _ => "bin/x86_64-linux/xelatex",
    })
}
fn tree(root: &Path) -> PathBuf {
    root.join("typesetting").join(&MANIFEST.version)
}
pub fn managed(root: &Path) -> Option<PathBuf> {
    let path = tree(root);
    let binary = exe(&path, platform());
    (binary.is_file() && path.join(".ready").is_file()).then_some(binary)
}
#[derive(Clone, Serialize)]
pub struct Update {
    stage: &'static str,
    done: u64,
    total: u64,
}
#[derive(Serialize)]
pub struct Health {
    ready: bool,
    detected: bool,
    bytes: u64,
    managed: bool,
}
#[derive(Default)]
pub struct Installer {
    running: Mutex<Option<Arc<AtomicBool>>>,
    checked: Mutex<Option<(PathBuf, bool)>>,
}

#[tauri::command]
pub async fn typesetter_status(
    db: State<'_, Library>,
    installer: State<'_, Installer>,
) -> Result<Health> {
    let private = managed(&db.root);
    let engine = private.clone().or_else(edition::system_engine);
    let bytes = MANIFEST.platforms.get(platform()).map_or(0, |core| {
        core.size + MANIFEST.packages.iter().map(|p| p.size).sum::<u64>()
    });
    let mut status = Health {
        ready: false,
        detected: engine.is_some(),
        bytes,
        managed: private.is_some(),
    };
    if let Some(bin) = engine {
        let cached = installer.checked.lock().map_err(|_| "BUSY")?.clone();
        if let Some((old, ready)) = cached {
            if old == bin && ready {
                status.ready = true;
                return Ok(status);
            }
        }
        let probe = bin.clone();
        status.ready =
            tauri::async_runtime::spawn_blocking(move || edition::probe(&probe, private.is_some()))
                .await
                .map_err(|_| "TEX_FAILED")?
                .is_ok();
        *installer.checked.lock().map_err(|_| "BUSY")? = Some((bin, status.ready));
    }
    Ok(status)
}

fn disk(e: std::io::Error) -> String {
    format!("TEX_DISK: {e}")
}
fn stopped(cancel: &AtomicBool) -> Result<()> {
    if cancel.load(Ordering::Relaxed) {
        Err("INSTALL_CANCELLED".into())
    } else {
        Ok(())
    }
}
fn verify(file: &Path, part: &Part) -> Result<()> {
    let mut input = fs::File::open(file).map_err(disk)?;
    if input.metadata().map_err(disk)?.len() != part.size {
        return Err("TEX_DIGEST".into());
    }
    let mut hash = Sha256::new();
    let mut buf = vec![0; 256 * 1024];
    loop {
        let n = input.read(&mut buf).map_err(disk)?;
        if n == 0 {
            break;
        }
        hash.update(&buf[..n]);
    }
    if format!("{:x}", hash.finalize()) != part.sha256 {
        return Err("TEX_DIGEST".into());
    }
    Ok(())
}
async fn download(
    client: &Client,
    url: &str,
    dest: &Path,
    part: &Part,
    before: u64,
    total: u64,
    events: &Channel<Update>,
) -> Result<()> {
    let mut r = client.get(url).send().await.map_err(|_| "TEX_NETWORK")?;
    if r.status() != 200 {
        return Err(format!("TEX_HTTP_{}", r.status().as_u16()));
    }
    let mut tmp =
        tempfile::NamedTempFile::new_in(dest.parent().ok_or("TEX_DISK")?).map_err(disk)?;
    let mut received = 0;
    let mut last = 0;
    let mut hash = Sha256::new();
    while let Some(data) = r.chunk().await.map_err(|_| "TEX_NETWORK")? {
        received += data.len() as u64;
        if received > part.size {
            return Err("TEX_DIGEST".into());
        }
        tmp.write_all(&data).map_err(disk)?;
        hash.update(&data);
        if received - last >= 256 * 1024 {
            last = received;
            let _ = events.send(Update {
                stage: "download",
                done: before + received,
                total,
            });
        }
    }
    let _ = events.send(Update {
        stage: "verify",
        done: before + received,
        total,
    });
    if received != part.size || format!("{:x}", hash.finalize()) != part.sha256 {
        return Err("TEX_DIGEST".into());
    }
    tmp.persist(dest).map_err(|e| disk(e.error))?;
    Ok(())
}
async fn obtain(
    client: &Client,
    part: &Part,
    dir: &Path,
    core: bool,
    before: u64,
    total: u64,
    ev: &Channel<Update>,
) -> Result<PathBuf> {
    let dest = dir.join(&part.file);
    if dest.exists() {
        if verify(&dest, part).is_ok() {
            return Ok(dest);
        }
        fs::remove_file(&dest).map_err(disk)?;
    }
    let hosts = if core {
        std::slice::from_ref(&MANIFEST.release)
    } else {
        &MANIFEST.mirrors
    };
    let mut error = String::from("TEX_NETWORK");
    for host in hosts {
        let _ = ev.send(Update {
            stage: "download",
            done: before,
            total,
        });
        match download(
            client,
            &format!("{}{}", host, part.file),
            &dest,
            part,
            before,
            total,
            ev,
        )
        .await
        {
            Ok(()) => return Ok(dest),
            Err(e) => error = e,
        }
    }
    Err(error)
}
fn extract(part: &Part, file: &Path, to: &Path) -> Result<()> {
    fs::create_dir_all(to).map_err(disk)?;
    if let Some(offset) = part.offset {
        // The Windows release is a self-extracting 7z archive. Decode just its
        // verified archive payload without starting the executable.
        let buf = fs::read(file).map_err(disk)?;
        let archive = buf
            .get(offset..)
            .filter(|b| b.starts_with(b"7z\xbc\xaf\x27\x1c"))
            .ok_or("TEX_ARCHIVE")?;
        sevenz_rust2::decompress(Cursor::new(archive), to)
            .map_err(|_| "TEX_ARCHIVE".to_string())?;
    } else {
        let xz = lzma_rust2::XzReader::new(
            std::io::BufReader::new(fs::File::open(file).map_err(disk)?),
            false,
        );
        tar::Archive::new(xz).unpack(to).map_err(disk)?;
    }
    Ok(())
}

async fn setup(base: PathBuf, events: Channel<Update>, cancel: Arc<AtomicBool>) -> Result<PathBuf> {
    let manifest = &*MANIFEST;
    let core = manifest.platforms.get(platform()).ok_or("UNSUPPORTED_OS")?;
    let total = core.size + manifest.packages.iter().map(|p| p.size).sum::<u64>();
    let target = tree(&base);
    let parent = target.parent().ok_or("TEX_DISK")?;
    let cache = parent.join(format!("downloads-{}", manifest.version));
    fs::create_dir_all(&cache).map_err(disk)?;
    let stage = tempfile::Builder::new()
        .prefix("setup-")
        .tempdir_in(parent)
        .map_err(disk)?;
    let root = stage.path().join(if platform() == "linux" {
        ".TinyTeX"
    } else {
        "TinyTeX"
    });
    let client = Client::builder()
        .connect_timeout(Duration::from_secs(18))
        .read_timeout(Duration::from_secs(75))
        .timeout(Duration::from_secs(1200))
        .user_agent("RPDF-Typesetter")
        .redirect(redirect::Policy::custom(|attempt| {
            if attempt.url().scheme() == "https" && attempt.previous().len() < 8 {
                attempt.follow()
            } else {
                attempt.stop()
            }
        }))
        .build()
        .map_err(|_| "TEX_NETWORK")?;
    let mut done = 0;
    for (i, part) in std::iter::once(core)
        .chain(manifest.packages.iter())
        .enumerate()
    {
        stopped(&cancel)?;
        let file = tokio::select! {
            result=obtain(&client,part,&cache,i==0,done,total,&events)=>result?,
            _=async {while !cancel.load(Ordering::Relaxed){tokio::time::sleep(Duration::from_millis(150)).await}}=>return Err("INSTALL_CANCELLED".into())
        };
        done += part.size;
        stopped(&cancel)?;
        let _ = events.send(Update {
            stage: "extract",
            done,
            total,
        });
        let dest = if i == 0 {
            stage.path().to_owned()
        } else {
            root.join("addons")
        };
        tauri::async_runtime::spawn_blocking(move || extract(part, &file, &dest))
            .await
            .map_err(|_| "TEX_ARCHIVE")??;
    }
    stopped(&cancel)?;
    let _ = events.send(Update {
        stage: "probe",
        done,
        total,
    });
    let bin = exe(&root, platform());
    tauri::async_runtime::spawn_blocking(move || edition::probe(&bin, true))
        .await
        .map_err(|_| "TEX_PROBE")?
        .map_err(|_| "TEX_PROBE")?;
    stopped(&cancel)?;
    fs::write(root.join(".ready"), manifest.version.as_bytes()).map_err(disk)?;
    let backup = stage.path().join("previous");
    if target.exists() {
        fs::rename(&target, &backup).map_err(disk)?
    }
    if let Err(e) = fs::rename(&root, &target) {
        if backup.exists() {
            let _ = fs::rename(&backup, &target);
        }
        return Err(disk(e));
    }
    let _ = fs::remove_dir_all(&cache);
    Ok(exe(&target, platform()))
}

#[tauri::command]
pub async fn install_typesetter(
    db: State<'_, Library>,
    installer: State<'_, Installer>,
    events: Channel<Update>,
) -> Result<()> {
    let cancel = Arc::new(AtomicBool::new(false));
    {
        let mut slot = installer.running.lock().map_err(|_| "BUSY")?;
        if slot.is_some() {
            return Err("BUSY".into());
        }
        *slot = Some(cancel.clone());
    }
    let result = setup(db.root.clone(), events, cancel).await;
    *installer.running.lock().map_err(|_| "BUSY")? = None;
    *installer.checked.lock().map_err(|_| "BUSY")? = None;
    result.map(|_| ())
}

#[tauri::command]
pub fn cancel_typesetter(installer: State<Installer>) {
    if let Ok(slot) = installer.running.lock() {
        if let Some(flag) = slot.as_ref() {
            flag.store(true, Ordering::Relaxed)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn pinned_install_manifest_and_checksum() {
        assert_eq!(MANIFEST.platforms.len(), 3);
        assert_eq!(MANIFEST.packages.len(), 6);
        for p in MANIFEST.platforms.values().chain(&MANIFEST.packages) {
            assert_eq!(p.sha256.len(), 64);
            assert!(!p.file.contains('/'));
            assert!(p.size > 0)
        }
        let tmp = tempfile::tempdir().unwrap();
        let file = tmp.path().join("test");
        fs::write(&file, b"not a valid archive").unwrap();
        assert_eq!(
            verify(&file, &MANIFEST.packages[0]).unwrap_err(),
            "TEX_DIGEST"
        );
        let c = AtomicBool::new(true);
        assert!(stopped(&c).is_err());
    }
    #[test]
    #[ignore = "Requires the pinned archives in RPDF_TEST_ARCHIVES"]
    fn extract_distributions() {
        let source = PathBuf::from(std::env::var_os("RPDF_TEST_ARCHIVES").unwrap());
        for (os, part) in &MANIFEST.platforms {
            let tmp = tempfile::tempdir().unwrap();
            let f = source.join(&part.file);
            verify(&f, part).unwrap();
            extract(part, &f, tmp.path()).unwrap();
            let root = tmp
                .path()
                .join(if os == "linux" { ".TinyTeX" } else { "TinyTeX" });
            assert!(exe(&root, os).is_file());
            if os == platform() {
                for addon in &MANIFEST.packages {
                    let archive = source.join(&addon.file);
                    verify(&archive, addon).unwrap();
                    extract(addon, &archive, &root.join("addons")).unwrap();
                }
                edition::probe(&exe(&root, os), true).unwrap();
            }
            println!("PASS {os} integrity and native archive layout");
        }
    }
}
