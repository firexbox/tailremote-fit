"""Smoke-test the Fit virtual display entry with an isolated mocked host."""
import functools
import http.server
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time

from e2e.smoke.cdp import CDPClient
from e2e.smoke.web_harness import MOCK_STATUS, SmokeHTTPHandler, find_chrome, launch_chrome


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    physical = dict(id="physical", name="Physical", width=1920, height=1080,
                    pixelWidth=1920, pixelHeight=1080, primary=True, isVirtual=False)
    state = dict(MOCK_STATUS, platform="macos", virtualManualSize=True, displays=[physical])
    created = []
    modes = []

    class FitHandler(SmokeHTTPHandler):
        status_state = state
        mode_requests = modes

        def do_POST(self):
            if self.path == "/api/displays":
                payload = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                created.append(payload)
                scale = 2 if payload["hiDPI"] else 1
                display = dict(id="virtual", name="TailRemote Display", width=payload["width"],
                               height=payload["height"], pixelWidth=payload["width"] * scale,
                               pixelHeight=payload["height"] * scale, primary=False, isVirtual=True,
                               manualSize=payload.get("manualSize", False))
                state["displays"] = [physical, display]
                self._send_json(display)
            else:
                super().do_POST()

    with tempfile.TemporaryDirectory(prefix="tailremote-fit-smoke-") as tmp:
        base = Path(tmp)
        web, profile = base / "web", base / "profile"
        profile.mkdir()
        shutil.copytree(root / "web", web)
        subprocess.run([sys.executable, str(root / "scripts/minify-web.py"), str(web)], check=True)
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(FitHandler, directory=str(web)))
        threading.Thread(target=server.serve_forever, daemon=True).start()
        proc, ws = launch_chrome(find_chrome(), profile)
        cdp = CDPClient(ws, timeout=15, handshake_timeout=15)
        try:
            target = cdp.call("Target.createTarget", {"url": "about:blank"})["targetId"]
            session = cdp.call("Target.attachToTarget", {"targetId": target, "flatten": True})["sessionId"]
            cdp.call("Page.enable", session_id=session)
            cdp.call("Runtime.enable", session_id=session)
            url = f"http://127.0.0.1:{server.server_address[1]}"
            def js(expr):
                return cdp.evaluate(expr, session)
            def wait(expr):
                deadline = time.monotonic() + 10
                while time.monotonic() < deadline:
                    if js(expr):
                        return
                    time.sleep(0.05)
                raise AssertionError(f"Timed out: {expr}")

            cdp.call("Page.navigate", {"url": url + "/display/physical"}, session_id=session)
            wait("document.querySelector('#displayButton')?.textContent.trim() === 'Physical'")
            js("""(() => {
              Object.defineProperty(window, 'devicePixelRatio', {configurable:true, get:()=>1});
              document.getElementById('stage').getBoundingClientRect=()=>({width:1001,height:801,left:0,top:0});
              document.getElementById('displayButton').click();
            })()""")
            wait("Boolean(document.querySelector('#panel .addWindowVirtualRow'))")
            assert js("document.querySelector('#panel .addWindowVirtualRow').textContent.includes('1000 × 800')")
            assert js("document.querySelectorAll('#panel .addVirtualRow').length") == 2
            js("document.querySelector('#panel .addWindowVirtualRow').click()")
            wait("location.pathname === '/display/virtual' && document.querySelector('#displayButton')?.textContent.trim() === 'TailRemote Display'")
            assert created == [dict(width=1000, height=800, hiDPI=False, manualSize=True)], created
            assert not modes, modes
            cdp.call("Page.navigate", {"url": url + "/display/virtual"}, session_id=session)
            wait("document.querySelector('#displayButton')?.textContent.trim() === 'TailRemote Display'")
            assert not modes, modes
            js("document.getElementById('displayButton').click()")
            wait("Boolean(document.querySelector('#panel .addWindowVirtualRow'))")
            assert js("document.querySelectorAll('#panel .addVirtualRow').length") == 1
            print("Fit window smoke: original + window-fit entries, exact viewport POST, immediate selection, reload without auto-resize PASS")
        finally:
            try:
                cdp.call("Browser.close")
            except Exception:
                pass
            cdp.close()
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    main()
