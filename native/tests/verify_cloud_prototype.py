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
    expect(get('.goal-card') && get('.home-resume') && get('.shelf-grid'), 'Native Home sections and cover grid');
    expect(get('#sidebar [data-category="series"]') && get('#sidebar [data-nav="sources"]'), 'Desktop navigation retained');
    expect(get('#topbar [data-nav="sync"]') && get('#topbar [data-nav="settings"]'), 'Cloud beside existing settings');
    click('[data-platform="iPhone"]');
    expect(get('#app').dataset.device === 'phone', 'Phone layout');
    expect([...document.querySelectorAll('#mobilebar [data-nav]')].map(el => el.dataset.nav).join(',') === 'home,all,sources', 'Native three-tab mobile navigation');
    click('#mobilebar [data-nav="all"]');
    expect(get('[data-book="2"] .shelf-reading').textContent.includes('21%'), 'Mobile cover reading position');
    get('#layout').value='list'; get('#layout').dispatchEvent(new Event('change',{bubbles:true}));
    expect(get('[data-book="2"] .mobile-progress').textContent.includes('21%'), 'Native list reading position');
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
    click('#topbar [data-nav="sync"]');
    expect(get('[data-cancel="2"]'), 'Sync center sees same task');
    await new Promise(resolve => setTimeout(resolve, 8500));
    click('#mobilebar [data-nav="all"]');
    expect(get('[data-book="2"] [data-read]'), 'Downloaded original can open');
    click('[data-book="2"] [data-detail]');
    click('[data-remove-local="2"]');
    click('#confirm-dialog');
    expect(get('[data-download="2"]'), 'Removing local download preserves cloud original');
    click('#topbar [data-nav="sync"]');
    click('[data-online]');
    click('#mobilebar [data-nav="all"]');
    expect(get('[data-book="2"] [data-download]').disabled, 'Offline disables download');
    click('#topbar [data-nav="sync"]');
    click('[data-online]');
    click('[data-conflict="8"]');
    get('input[value=cloud]').checked = true;
    click('#confirm-dialog');
    click('#mobilebar [data-nav="all"]');
    expect(!get('[data-book="8"] [data-conflict]'), 'Conflict resolved after confirmation');
    for (const platform of ['Windows', 'macOS', 'iPad', 'Android']) {
      click('[data-platform="' + platform + '"]');
      expect(get('[data-book="2"]'), platform + ' uses merged list');
      if(platform==='iPad') expect(get('.ipad-tabs') && get('.ipad-tabs [data-nav="all"]') && get('.ipad-category [data-category="series"]'), 'iPad native top tabs and library sidebar');
    }
    click('#mobilebar [data-nav="home"]');
    click('.resume-section [data-nav="continue"]');
    click('[data-download="2"]');
    await new Promise(resolve => setTimeout(resolve, 8500));
    expect(get('.reader'), 'Download and continue opens reader');
    click('[data-page="1"]');
    click('.reader-footer [data-reader-tools]');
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
    get('#layout').value='grid'; get('#layout').dispatchEvent(new Event('change',{bubbles:true}));
    expect(get('.shelf-grid [data-book="2"]'), 'Switch back to cover layout');
    click('[data-book="2"] [data-menu]');
    expect(get('.book-menu [data-detail="2"]') && get('.book-menu [data-reading-state="2"]'), 'Existing book action menu');
    click('#close-book-menu');
    get('#app').style.width='300px';
    click('[data-book="4"] [data-download]');
    expect(get('[data-book="4"] [data-cancel]'), 'Compact phone cancel stays visible');
    expect(getComputedStyle(get('.shelf-grid')).gridTemplateColumns.split(' ').length === 2, 'Compact adaptive cover layout');
    expect(get('[data-book="4"] [data-cancel]').getBoundingClientRect().height >= 44, 'Compact touch target');
    expect(get('.content').scrollWidth <= get('.content').clientWidth + 1, 'Compact list does not overflow');
    click('[data-book="4"] [data-cancel]');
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
