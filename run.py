import json
import os
import secrets
import subprocess
import sys
import time
import webbrowser
from urllib.error import URLError
from urllib.request import Request, urlopen

root_dir = os.path.dirname(os.path.abspath(__file__))
backend_dir = os.path.join(root_dir, "backend")
frontend_index = os.path.join(root_dir, "frontend", "dist", "index.html")
app_url = "http://127.0.0.1:8000/"
heartbeat_status_url = "http://127.0.0.1:8000/api/app/heartbeat/status"
shutdown_url = "http://127.0.0.1:8000/api/app/shutdown"


def wait_for_server(process, timeout=30):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise RuntimeError(
                f"Backend exited before becoming ready (exit code {process.returncode})."
            )
        try:
            with urlopen(app_url, timeout=1) as response:
                if response.status == 200:
                    return
        except (URLError, OSError):
            time.sleep(0.25)
    raise TimeoutError(f"Backend did not become ready at {app_url}")


def wait_for_browser_clients(process, startup_timeout=180, disconnect_grace=15):
    started_at = time.monotonic()
    connected_once = False
    disconnected_at = None

    while process.poll() is None:
        try:
            with urlopen(heartbeat_status_url, timeout=2) as response:
                has_clients = json.load(response)["active"]
        except (URLError, OSError):
            time.sleep(2)
            continue

        now = time.monotonic()
        if has_clients:
            connected_once = True
            disconnected_at = None
        elif connected_once:
            if disconnected_at is None:
                disconnected_at = now
            elif now - disconnected_at >= disconnect_grace:
                print("[PROBA] No active browser tabs; shutting down.")
                return
        elif now - started_at >= startup_timeout:
            print("[PROBA] No browser tab connected; shutting down.")
            return

        time.sleep(2)

    raise RuntimeError(
        f"Backend exited unexpectedly (exit code {process.returncode})."
    )


def stop_backend(process, shutdown_token):
    if process.poll() is not None:
        return

    try:
        request = Request(
            shutdown_url,
            data=b"",
            headers={"X-PROBA-Shutdown-Token": shutdown_token},
            method="POST",
        )
        with urlopen(request, timeout=3):
            pass
    except (URLError, OSError):
        print("[PROBA] Could not request graceful backend shutdown.")

    try:
        process.wait(timeout=15)
    except subprocess.TimeoutExpired:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def main():
    if not os.path.isfile(frontend_index):
        raise FileNotFoundError(
            f"Built frontend not found at {frontend_index}. "
            "Build it with 'npm run build' from the frontend folder."
        )

    shutdown_token = secrets.token_urlsafe(32)
    backend_environment = os.environ.copy()
    backend_environment["PROBA_SHUTDOWN_TOKEN"] = shutdown_token

    backend_proc = subprocess.Popen(
        [sys.executable, "server.py"],
        cwd=backend_dir,
        env=backend_environment,
    )

    try:
        wait_for_server(backend_proc)
        if not webbrowser.open(app_url):
            print(f"Open this URL in your browser: {app_url}")
        wait_for_browser_clients(backend_proc)
    except KeyboardInterrupt:
        print("\n[Shutting down server...]")
    finally:
        stop_backend(backend_proc, shutdown_token)


if __name__ == "__main__":
    main()
