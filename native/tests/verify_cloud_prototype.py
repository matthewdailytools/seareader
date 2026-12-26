"""Verify the cloud-library prototype in a disposable Chromium profile."""
import argparse
from pathlib import Path
import re
import subprocess
import tempfile

SCENARIO = """
<script>
(async () => {
  const get = selector => document.querySelector(selector);
  const click = selector => {
    const element = get(selector);
    if (!element || element.disabled) throw Error('Unavailable: ' + selector);
    element.click();
  };
  const expect = (condition, message) => {
    if (!condition) throw Error(message);
  };
  try {
    expect(get('[data-book="2"] [data-download]'), 'Cloud-only original appears on Home');
    click('[data-platform="iPhone"]');
    expect(get('#app').dataset.device === 'phone', 'Phone layout');
    click('#mobilebar [data-nav="all"]');
    expect(get('[data-book="2"] .mobile-progress').textContent.includes('21%'), 'Mobile reading position');
    expect(get('[data-book="5"]').textContent.includes('仅云端记录'), 'Metadata-only status');
    expect(!get('[data-book="5"] [data-download]'), 'Metadata-only cannot download');
    expect(get('[data-book="6"]').textContent.includes('暂不支持同步'), 'Unsupported format remains local');
    click('[data-filter="cloud"]');
    expect(!get('[data-book="1"]'), 'Cloud-only filter');
    click('[data-book="2"] [data-download]');
    expect(get('[data-book="2"] [data-cancel]'), 'Download progress in list');
    click('[data-book="2"] [data-cancel]');
    expect(get('[data-book="2"] [data-download]'), 'Cancelled download can retry');
    click('[data-book="2"] [data-download]');
    click('#mobilebar [data-nav="sync"]');
    expect(get('[data-cancel="2"]'), 'Sync center sees same task');
    await new Promise(resolve => setTimeout(resolve, 8500));
    click('#mobilebar [data-nav="all"]');
    expect(get('[data-book="2"] [data-read]'), 'Downloaded original can open');
    click('[data-book="2"] [data-detail]');
    click('[data-remove-local="2"]');
    click('#confirm-dialog');
    expect(get('[data-download="2"]'), 'Removing local download preserves cloud original');
    click('#mobilebar [data-nav="sync"]');
    click('[data-online]');
    click('#mobilebar [data-nav="all"]');
    expect(get('[data-book="2"] [data-download]').disabled, 'Offline disables download');
    click('#mobilebar [data-nav="sync"]');
    click('[data-online]');
    click('[data-conflict="8"]');
    get('input[value=cloud]').checked = true;
    click('#confirm-dialog');
    click('#mobilebar [data-nav="all"]');
    expect(!get('[data-book="8"] [data-conflict]'), 'Conflict resolved after confirmation');
    for (const platform of ['Windows', 'macOS', 'iPad', 'Android']) {
      click('[data-platform="' + platform + '"]');
      expect(get('[data-book="2"]'), platform + ' uses merged list');
    }
    click('#mobilebar [data-nav="continue"]');
    click('[data-download="2"]');
    await new Promise(resolve => setTimeout(resolve, 8500));
    expect(get('.reader'), 'Download and continue opens reader');
    click('[data-page="1"]');
    click('[data-mark="2"]');
    expect(get('[data-mark="2"]').textContent.includes('已添加书签'), 'Bookmark immediately visible');
    click('[data-back]');
    expect(get('[data-download="4"]') || get('[data-read="2"]'), 'Return to continue reading');
    click('#mobilebar [data-nav="all"]');
    click('[data-book="2"] [data-detail]');
    click('[data-read="2"]');
    click('[data-back]');
    expect(get('[data-remove-local="2"]'), 'Reader returns to details');
    click('[data-back]');
    expect(get('[data-book="2"]'), 'Details returns to all books');
    document.body.textContent = 'PASS';
  } catch (error) {
    document.body.textContent = 'FAIL ' + error.message;
  }
})();
</script>
"""


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("chromium", type=Path)
    args = parser.parse_args()
    source = (Path(__file__).resolve().parents[2] / "SeaReader-云同步交互原型.html").read_text()
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        page = root / "scenario.html"
        page.write_text(source.replace("</body>", SCENARIO + "</body>"))
        result = subprocess.run(
            [args.chromium, "--headless", "--disable-gpu", "--disable-background-networking",
             "--no-first-run", "--window-size=1280,1000", "--virtual-time-budget=26000",
             f"--user-data-dir={root / 'profile'}", "--dump-dom", page.as_uri()],
            capture_output=True, text=True, check=True, timeout=60
        )
        match = re.search(r"<body[^>]*>(PASS|FAIL [^<]*)\s*</body>", result.stdout)
        if not match or match[1] != "PASS":
            raise RuntimeError(match[1] if match else "Scenario did not finish")
        print("PASS cloud-only, progress, cancel, retry, offline, conflict and five platform previews")


if __name__ == "__main__":
    main()
