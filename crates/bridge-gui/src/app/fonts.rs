use std::{fs, path::Path, path::PathBuf, process::Command};

use eframe::egui::{self, FontData, FontDefinitions, FontFamily};

pub(super) fn configure_fonts(context: &egui::Context) {
    let Some(font_bytes) = load_cjk_font() else {
        return;
    };

    let mut fonts = FontDefinitions::default();
    fonts.font_data.insert(
        "system_cjk".to_owned(),
        FontData::from_owned(font_bytes).into(),
    );
    for family in [FontFamily::Proportional, FontFamily::Monospace] {
        fonts
            .families
            .entry(family)
            .or_default()
            .insert(0, "system_cjk".to_owned());
    }
    context.set_fonts(fonts);
}

fn load_cjk_font() -> Option<Vec<u8>> {
    // Explicit override. NixOS packagers can point this at a store font so CJK
    // rendering never depends on hardcoded system paths.
    if let Some(path) = std::env::var_os("TRACTOR_BEAM_CJK_FONT")
        && let Ok(bytes) = fs::read(Path::new(&path))
    {
        return Some(bytes);
    }

    // Ask fontconfig for a CJK-capable font. This makes the client use whatever
    // font the system provides (notably NixOS, where fonts do not live under
    // /usr/share/fonts) instead of relying on fixed distribution paths.
    for pattern in ["Noto Sans CJK SC", "Noto Sans CJK", ":lang=zh-cn"] {
        if let Some(path) = fontconfig_match(pattern)
            && let Ok(bytes) = fs::read(&path)
        {
            return Some(bytes);
        }
    }

    // Last resort for minimal systems without fontconfig.
    [
        r"C:\Windows\Fonts\msyh.ttc",
        r"C:\Windows\Fonts\simhei.ttf",
        r"C:\Windows\Fonts\simsun.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc",
        "/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
        "/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf",
        "/usr/share/fonts/truetype/arphic/uming.ttc",
    ]
    .iter()
    .map(Path::new)
    .find_map(|path| fs::read(path).ok())
}

fn fontconfig_match(pattern: &str) -> Option<PathBuf> {
    let output = Command::new("fc-match")
        .arg("-f")
        .arg("%{file}")
        .arg(pattern)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let path = String::from_utf8_lossy(&output.stdout).trim().to_owned();
    (!path.is_empty()).then(|| PathBuf::from(path))
}
