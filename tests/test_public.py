"""在 Windows 项目根目录运行 python tests/test_public.py，无需联网。"""
from pathlib import Path
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class PublicCopy(unittest.TestCase):
    def test_templates(self):
        files = list((ROOT / "07_公众号发布工具/02_文章配置").glob("*.json"))
        self.assertGreaterEqual(len(files), 2)
        for path in files:
            config = json.loads(path.read_text(encoding="utf-8-sig"))
            self.assertFalse(config.get("media_id"))
            for key in ("html", "cover", "receipt"):
                self.assertFalse(Path(config[key]).is_absolute())

    def test_local_check(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            cover = next(ROOT.glob("06_Codex技能/*/assets/*.jpg"))
            shutil.copyfile(cover, folder / "cover.jpg")
            page = '<article id="wechat-article"><p>潮汐</p><img src="cover.jpg"></article>'
            (folder / "demo.html").write_text(page, encoding="utf-8")
            config = dict(title="潮汐", digest="课堂练习", html="demo.html",
                          cover="cover.jpg", receipt="result.json",
                          verification={"expected_image_count": 1, "required_text": ["潮汐"]})
            (folder / "demo.json").write_text(json.dumps(config), encoding="utf-8")
            command = [sys.executable, str(ROOT / "03_脚本工具/wechat_draft_manager.py"),
                       "--config", "demo.json"]
            result = subprocess.run(command, cwd=folder, check=True, capture_output=True,
                                    env={**os.environ, "PYTHONUTF8": "1"}, encoding="utf-8")
            self.assertIn("未连接微信", result.stdout)
            self.assertFalse((folder / "result.json").exists())

    @unittest.skipUnless(os.name == "nt", "需要 Windows PowerShell")
    def test_subtitles(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            script = folder / "03_脚本工具/subtitle_to_text.ps1"
            script.parent.mkdir()
            shutil.copyfile(ROOT / "03_脚本工具/subtitle_to_text.ps1", script)
            source = folder / "02_资料库/03_字幕文件/示例"
            source.mkdir(parents=True)
            for ext in ("srt", "vtt"):
                sample = "1\n00:00:01,000 --> 00:00:03,000\n<b>潮汐</b>\n潮汐\n"
                if ext == "vtt":
                    sample = "WEBVTT\n\n" + sample.replace(",", ".")
                (source / ("test." + ext)).write_text(sample, encoding="utf-8")
                subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
                                "-File", str(script)], check=True, capture_output=True)
                target = folder / "02_资料库/04_纯文本/示例/test.txt"
                self.assertEqual(target.read_text(encoding="utf-8-sig").strip(), "潮汐")
                target.unlink()
                (source / ("test." + ext)).unlink()


if __name__ == "__main__":
    unittest.main()
