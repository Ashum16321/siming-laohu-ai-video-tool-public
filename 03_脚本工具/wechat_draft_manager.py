"""Compatibility entry for the unified WeChat draft manager.

The implementation lives in 07_公众号发布工具/01_正在使用 so existing
workflows that reference this historical path keep working.
"""

from pathlib import Path
import runpy


MANAGER = (
    Path(__file__).resolve().parents[1]
    / "07_公众号发布工具"
    / "01_正在使用"
    / "公众号草稿管理器.py"
)

if not MANAGER.is_file():
    raise SystemExit(f"未找到统一公众号草稿管理器：{MANAGER}")

runpy.run_path(str(MANAGER), run_name="__main__")
