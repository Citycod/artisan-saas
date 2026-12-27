from fastapi.testclient import TestClient

from draft_api.main import app


def test_app_version_requires_complete_safe_configuration(monkeypatch):
    for key in ("APP_LATEST_VERSION", "APP_MINIMUM_VERSION", "APP_APK_URL"):
        monkeypatch.delenv(key, raising=False)
    with TestClient(app) as client:
        assert client.get("/app-version").status_code == 503
        monkeypatch.setenv("APP_LATEST_VERSION", "0.2.0+3")
        monkeypatch.setenv("APP_MINIMUM_VERSION", "0.1.0+2")
        monkeypatch.setenv("APP_APK_URL", "https://example.invalid/artisan-quote.apk")
        assert client.get("/app-version").json() == {
            "latest_version": "0.2.0+3",
            "minimum_version": "0.1.0+2",
            "apk_url": "https://example.invalid/artisan-quote.apk",
        }
        monkeypatch.setenv("APP_APK_URL", "http://example.invalid/app.apk")
        assert client.get("/app-version").status_code == 503
        monkeypatch.setenv("APP_APK_URL", "https://example.invalid/app.apk")
        monkeypatch.setenv("APP_MINIMUM_VERSION", "0.3.0+1")
        assert client.get("/app-version").status_code == 503
