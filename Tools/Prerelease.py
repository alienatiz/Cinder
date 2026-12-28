"""Render a GitHub test release draft from the changes since the previous test."""
from datetime import datetime, timezone
import os
import re
from pathlib import Path


def render(*, version, date, repo, sha, tag, run, arm, intel, sections, warning, previous):
    highlight, english = sections["en"].split("\n### ", 1)
    compare = f"[Compare with the previous test]({repo}/compare/{previous}...{sha}) | " if previous else ""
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

    return f"""**Cinder {version}** | macOS pre-release | {date}

{highlight}\n\n## Downloads | 다운로드 | ダウンロード

| Mac | macOS | Disk image | App archive |
|---|---|---|---|
{downloads}

Choose the **DMG** for your Mac. The **ZIP** contains the same app. Both have SHA-256 checksums. {guides}

## Changes | 변경 사항 | 変更点

<details>
<summary>한국어 | 변경 사항과 설치 안내</summary>

{sections["ko"]}

### 설치와 주의사항

- Mac에 맞는 DMG 또는 ZIP 하나를 선택하세요. 번인이 끝나면 ⌘Q로 종료하고 응용 프로그램 폴더의 Cinder (Dev)를 교체하세요. 기존 설정은 유지됩니다.
- Apple Developer ID 서명과 공증을 거치지 않아 macOS가 첫 실행을 차단할 수 있습니다. 데스크톱 위젯은 포함되지 않습니다. [설치 안내]({source}/Docs/INSTALLING.md) | [사용 설명서]({source}/Docs/Locales/README.ko.md)
- 이어폰을 귀에서 빼고 Mac과 DAC의 음량을 낮춘 뒤 재생하세요. {warning["ko"]}
- 실제 장치에서의 끊김과 장시간 재생은 계속 확인 중입니다.{intel_ko}
- 오류를 제보할 때 이 게시물 링크와 macOS 버전, 출력 장치를 알려 주세요.

</details>

<details>
<summary>日本語 | 変更点とインストール</summary>

{sections["ja"]}

### インストールと注意事項

- Mac に合う DMG または ZIP を1つ選びます。再生が終わったら ⌘Q で終了し、「アプリケーション」の Cinder (Dev) を入れ替えてください。設定は引き継がれます。
- Apple Developer ID による署名と公証を受けていないため、macOS が初回起動をブロックする場合があります。デスクトップウィジェットは含まれません。[インストール手順]({source}/Docs/INSTALLING.md) | [使い方]({source}/Docs/Locales/README.ja.md)
- イヤホンを耳から外し、Mac と DAC の音量を下げてから再生してください。{warning["ja"]}
- 実機での音切れと長時間再生は引き続き検証中です。{intel_ja}
- 問題の報告にはこのページのリンク、macOS のバージョン、出力デバイスを添えてください。

</details>

### {english}

## Installation and testing

- Wait for playback to finish. Quit **Cinder (Dev)** with **⌘Q** before replacing it in Applications. Closing the window leaves the app in the menu bar. Test releases share your existing settings.
- These packages use ad hoc signing and lack Apple Developer ID signing and notarization. macOS may block the first launch. Desktop widgets are unavailable.
- Remove your earphones and lower the volume on your Mac and DAC before playback. {warning["en"]}
- Long sessions, physical output continuity and compatibility with macOS 14, 15 and 26 still need testing.{intel_en}
- When reporting a problem, include this release link, your macOS version, output device and steps to reproduce it.

[Current release notes]({repo}/blob/dev/RELEASE-NOTES.md) | [User guide]({source}/README.md) | {compare}[Source]({repo}/commit/{sha}) | [Test logs]({repo}/actions/runs/{run}) | [Report a problem]({repo}/issues)
"""


def read_notes(path, version, build):
    header, *parts = path.read_text(encoding="utf-8").strip().split("\n## ")
    title, _, previous = header.strip().partition("\n\nPrevious commit ")
    if title != f"# {version} ({build})" or (previous and not re.fullmatch("[0-9a-f]{40}", previous)):
        raise ValueError("Review Docs/PRERELEASE.md for the selected version, build and previous commit")
    sections = {}
    for part in parts:
        lang, _, text = part.partition("\n")
        intro, _, changes = text.strip().partition("\n### ")
        if lang in sections or not intro.strip() or "\n- " not in changes:
            raise ValueError(f"Expected a summary and grouped changes for {lang}")
        sections[lang] = text.strip()
    if set(sections) != {"en", "ko", "ja"}:
        raise ValueError("Expected English, Korean and Japanese release notes")
    return sections, previous


if __name__ == "__main__":
    env = os.environ
    version = env["VERSION"]
    sections, previous = read_notes(Path("Docs/PRERELEASE.md"), version, env["BUILD_VERSION"])
    print(render(
        version=version, date=datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
        repo=f"{env['GITHUB_SERVER_URL']}/{env['GH_REPO']}", sha=env["GITHUB_SHA"],
        tag=env["TEST_TAG"], run=env["GITHUB_RUN_ID"], arm=env["ARM_ARTIFACT"],
        intel=env.get("INTEL_ARTIFACT"), sections=sections, previous=previous,
        warning={"en": "Reset returns to −30 dB unless you saved a different default, including 0 dB.",
                 "ko": "게인 초기화는 따로 저장한 기본값이 없으면 −30 dB로 돌아갑니다. 0 dB를 직접 저장했다면 0 dB가 적용됩니다.",
                 "ja": "ゲインの既定値を保存していなければ、リセットで −30 dB に戻ります。0 dB を保存した場合は 0 dB が適用されます。"},
    ), end="")
