"""Stage only the static browser runtime for Firebase Hosting or GitHub Pages."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil


ROOT = Path(__file__).resolve().parents[1]
FILES = (
    "output/demo/freso-field-demo.mp4",
    "output/demo/freso-android-harvest-demo.mp4",
    "output/demo/freso-android-harvest-demo-landscape.mp4",
    "output/demo/freso-android-harvest-demo.srt",
    "output/demo/freso-android-harvest-demo-v2.mp4",
    "output/demo/freso-android-harvest-demo-v2-landscape.mp4",
    "output/demo/freso-android-harvest-demo-v2.srt",
    "output/demo/freso-android-harvest-demo-v2-landscape.srt",
    "data/tomato384.json",
    "index.html", "mobile-enquiry.html", "src/mobile-enquiry.js", "sw.js", "assets/harvest.jpg", "data/markets.json",
    "src/assistant.js", "src/firebase-ai.js", "src/journal-ui.js", "src/main.js",
    "src/notebook.js", "src/planner.js", "src/style.css", "vendor/LICENSE",
    "vendor/firebase-ai.js", "vendor/firebase-app-check.js", "vendor/firebase-app.js",
)


def prepare(destination):
    project = os.environ.get("FRESO_HOSTED_PROJECT", "")
    site_key = os.environ.get("FRESO_RECAPTCHA_SITE_KEY", "")
    model = os.environ.get("FRESO_HOSTED_MODEL", "gemini-3.5-flash-lite")
    app_id = os.environ.get("FRESO_FIREBASE_WEB_APP_ID", "")
    api_key = os.environ.get("FRESO_FIREBASE_WEB_API_KEY", "")
    if bool(project) != bool(site_key):
        raise ValueError("Supply both FRESO_HOSTED_PROJECT and FRESO_RECAPTCHA_SITE_KEY, or leave both unset.")
    if project and (not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", project)
                    or not re.fullmatch(r"[A-Za-z0-9_-]{20,100}", site_key)
                    or not re.fullmatch(r"gemini-[a-z0-9.-]+", model)):
        raise ValueError("Invalid hosted Firebase project, reCAPTCHA site key or Gemini model.")
    if (app_id or api_key) and (not project or not re.fullmatch(r"1:[0-9]+:web:[a-f0-9]+", app_id)
                               or not re.fullmatch(r"AIza[A-Za-z0-9_-]{35}", api_key)):
        raise ValueError("Hosted Firebase metadata requires a valid web app ID and browser API key.")
    manifest = {"projectId": project, "recaptchaSiteKey": site_key, "cloudModel": model} if project else {}
    if app_id:
        manifest["firebaseConfig"] = {"projectId": project, "appId": app_id, "apiKey": api_key}
    destination.mkdir(parents=True, exist_ok=True)
    existing = {path.relative_to(destination).as_posix() for path in destination.rglob("*") if path.is_file()}
    if existing - {*FILES, "hosted-cloud.json"}:
        raise ValueError("The output directory contains unrelated files. Use a fresh directory.")
    for relative in FILES:
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / relative, target)
    (destination / "hosted-cloud.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    prepare(parser.parse_args().destination)
