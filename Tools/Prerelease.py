"""Render a GitHub test release draft from the app's localized change summary."""
from datetime import datetime, timezone
import json
import os
from pathlib import Path


def render(*, version, date, repo, sha, tag, run, arm, intel, sections, warning):
    files = f"{repo}/releases/download/{tag}"
    source = f"{repo}/blob/{sha}"

    def row(mac, systems, filename):
        return (f"| {mac} | {systems} | [DMG]({files}/{filename}.dmg) "
                f"| [ZIP]({files}/{filename}.zip) |")

    packages = [row("Apple Silicon (arm64)", "14+", arm)]
    if intel:
        packages.append(row("Intel Beta (x86_64)", "14–26", intel))
    intel_ko = ("\n- Intel 베타는 macOS 14~26용입니다. Rosetta로만 테스트했으며 "
                "macOS 28 정식 출시 시 레거시로 전환합니다.") if intel else ""
    intel_ja = ("\n- Intel ベータ版は macOS 14〜26 用です。動作確認は Rosetta 環境のみです。"
                "macOS 28 の正式リリース時にレガシー版へ移行します。") if intel else ""
    intel_en = ("\n- Intel Beta targets macOS 14–26. Testing used Rosetta on Apple Silicon only. "
                "Intel moves to Legacy when Apple releases macOS 28 to the public.") if intel else ""
    downloads = "\n".join(packages)
    guides = f"[Installation guide]({source}/Docs/INSTALLING.md)"
    if intel:
        guides += f" | [Intel Beta guide]({source}/Docs/INSTALLING-INTEL.md)"

    return f"""**Cinder {version}** · macOS pre-release · {date}

## Downloads · 다운로드 · ダウンロード

| Mac | macOS | Disk image | App archive |
|---|---|---|---|
{downloads}

Choose one file for your Mac. SHA-256 checksums are attached. {guides}

## Changes · 변경 사항 · 変更点

<details>
<summary>한국어 · 변경 사항과 설치 안내</summary>

{sections["ko"]}

### 설치와 주의사항

- Mac에 맞는 DMG 또는 ZIP 하나를 선택하세요. 기존 앱을 ⌘Q로 종료한 뒤 응용 프로그램 폴더의 Cinder (Dev)를 교체하세요. 기존 설정은 유지됩니다.
- Apple Developer ID 서명과 공증을 거치지 않아 macOS가 첫 실행을 차단할 수 있습니다. [설치 안내]({source}/Docs/INSTALLING.md) · [사용 설명서]({source}/Docs/Locales/README.ko.md)
- 이어폰을 귀에서 빼고 Mac과 DAC의 음량을 낮춘 뒤 재생하세요. {warning["ko"]}
- 실제 장치에서의 끊김과 장시간 재생은 계속 확인 중입니다.{intel_ko}
- 오류를 제보할 때 이 게시물 링크와 macOS 버전, 출력 장치를 알려 주세요.

</details>

<details>
<summary>日本語 · 変更点とインストール</summary>

{sections["ja"]}

### インストールと注意事項

- Mac に合う DMG または ZIP を1つ選びます。⌘Q で終了してから「アプリケーション」の Cinder (Dev) を入れ替えてください。設定は引き継がれます。
- Apple Developer ID による署名と公証を受けていないため、macOS が初回起動をブロックする場合があります。[インストール手順]({source}/Docs/INSTALLING.md) · [使い方]({source}/Docs/Locales/README.ja.md)
- イヤホンを耳から外し、Mac と DAC の音量を下げてから再生してください。{warning["ja"]}
- 実機での音切れと長時間再生は引き続き検証中です。{intel_ja}
- 問題の報告にはこのページのリンク、macOS のバージョン、出力デバイスを添えてください。

</details>

{sections["en"]}

## Installation and testing

- Quit **Cinder (Dev)** with **⌘Q** before replacing it in Applications. Closing the window leaves the app in the menu bar. Test releases share your existing settings.
- These packages use ad hoc signing and lack Apple Developer ID signing and notarization. macOS may block the first launch.
- Remove your earphones and lower the volume on your Mac and DAC before playback. {warning["en"]}
- Long sessions, physical output continuity and compatibility with macOS 14, 15 and 26 still need testing.{intel_en}
- When reporting a problem, include this release link, your macOS version, output device and steps to reproduce it.

[Current release notes]({repo}/blob/dev/RELEASE-NOTES.md) · [User guide]({source}/README.md) · [Source]({repo}/commit/{sha}) · [Test logs]({repo}/actions/runs/{run}) · [Report a problem]({repo}/issues)
"""


def summary(release):
    return {
        lang: "\n".join(f"- **{item['type']}** — {item['text']}" for item in release["changes"][lang])
        for lang in ("en", "ko", "ja")
    }


if __name__ == "__main__":
    env = os.environ
    version = env["VERSION"]
    data = json.loads(Path("Sources/CinderApp/Resources/changelog.json").read_text(encoding="utf-8"))
    release = next(entry for entry in data["releases"] if entry["version"] == version)
    print(render(
        version=version, date=datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
        repo=f"{env['GITHUB_SERVER_URL']}/{env['GH_REPO']}", sha=env["GITHUB_SHA"],
        tag=env["TEST_TAG"], run=env["GITHUB_RUN_ID"], arm=env["ARM_ARTIFACT"],
        intel=env.get("INTEL_ARTIFACT"), sections=summary(release),
        warning={"en": "Check the gain shown before using Reset.",
                 "ko": "초기화 전에 표시된 게인을 확인하세요.",
                 "ja": "リセットする前に表示されたゲインを確認してください。"},
    ), end="")
