use std::io::Write;
use std::path::Path;

use zip::write::SimpleFileOptions;

use crate::error::CoreError;

/// Generate a built-in demo EPUB so fresh installs can test reading and playback immediately.
pub fn write_demo_epub(path: &Path) -> Result<(), CoreError> {
    let file = std::fs::File::create(path)?;
    let mut zw = zip::ZipWriter::new(file);
    let opts = SimpleFileOptions::default();

    zw.start_file("META-INF/container.xml", opts)?;
    zw.write_all(
        r#"<?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/content.opf", opts)?;
    zw.write_all(
        r#"<?xml version="1.0" encoding="utf-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>山谷听风</dc:title>
            <dc:creator></dc:creator>
          </metadata>
          <manifest>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="ch2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine toc="ncx">
            <itemref idref="ch1"/>
            <itemref idref="ch2"/>
          </spine>
        </package>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/toc.ncx", opts)?;
    zw.write_all(
        r#"<?xml version="1.0" encoding="utf-8"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/">
          <navMap>
            <navPoint id="p1"><navLabel><text>第一章 清晨山谷</text></navLabel><content src="ch1.xhtml"/></navPoint>
            <navPoint id="p2"><navLabel><text>第二章 午后微风</text></navLabel><content src="ch2.xhtml"/></navPoint>
          </navMap>
        </ncx>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/ch1.xhtml", opts)?;
    zw.write_all(
        r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
        <h1>第一章 清晨山谷</h1>
        <p>清晨的薄雾笼罩着山谷，松林深处传来清脆的鸟鸣。旅人背起行囊，沿着青石小路缓缓向山顶走去。</p>
        <p>微风吹过耳畔，带来淡淡的松针清香。点击任意一句即可立刻跳转朗读，底部播放条支持倍速切换与锁屏控制。</p>
        <blockquote>静下来听一本书，时间会走得慢一些。</blockquote>
        </body></html>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/ch2.xhtml", opts)?;
    zw.write_all(
        r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
        <h1>第二章 午后微风</h1>
        <p>午后的阳光透过树梢洒在石阶上，远处的溪水声清晰可闻。翻开一页书，让声音陪着思绪慢慢远行。</p>
        <p>你可以在书架右上角导入自己的电子书，也可以在设置中自由切换本地语音、系统语音或在线语音。</p>
        </body></html>"#
            .as_bytes(),
    )?;

    zw.finish()?;
    Ok(())
}
