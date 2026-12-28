# 1.1.0-beta

Previous commit 1fedf8a3498878aa8ad8fabeec818f2d561f4af8
- 17f61957580d3c59c193028f63b77bc4ad78cb5a Update compatibility and release links
- d9776f78d8e7de71292bdb644612772eab5a0e37 Themes, controls and Terminal access
- 8358f3aad96404ff6a815ae44c37f696b44f7085 CLI selection and session controls
- 1c30385b912e5dad501bdfd6bfa3a88413b50395 USB audio routing and device checks
- HEAD Updates and release notes

## en

Cinder is an audio burn-in app for Mac. Listen on your speakers while Cinder plays through a USB DAC.

**5.5.0 or earlier?** Install [5.5.1](https://github.com/alienatiz/Cinder/releases/tag/test-1.0.0-dev-5.5.1-11a24de) before moving to Beta.

- Unplugging a stereo USB DAC could briefly route burn-in to the speakers. Cinder now stops the plan on disconnect.
- `quickset` uses the idle app’s output and gain. Closing Terminal after opening the player keeps playback running.
- System themes use blue in light and dark mode. Playback controls keep the same size across themes.
- Tap a stage to see its duration or adjust the music player gain in 1 dB steps.

### Installation

- **5.5.0** — Install 5.5.1 from the Development channel. On earlier builds, install its DMG manually.
- **5.5.1 or 1.1.0-beta** — Choose **Beta** in **Settings → Updates**. Install `1.1.0-beta0` first to find later versions.
- These ad hoc packages lack Developer ID signing and notarization. macOS may block first launch.
- Desktop widgets are excluded. Long sessions and macOS 14, 15 and 26 still need testing.

## ko

Cinder는 Mac용 오디오 번인 앱입니다. Mac 스피커로 음악을 들으면서 USB DAC에 연결한 이어폰만 번인할 수 있습니다.

**5.5.0 이하**에서는 [5.5.1](https://github.com/alienatiz/Cinder/releases/tag/test-1.0.0-dev-5.5.1-11a24de)을 먼저 설치하세요.

- 스테레오 USB DAC를 뽑을 때 소리가 잠시 스피커로 넘어가던 문제를 수정했습니다. 연결이 끊기면 번인이 종료됩니다.
- `quickset`이 대기 중인 앱의 출력과 게인을 사용합니다. 플레이어를 연 뒤 터미널을 닫아도 재생이 계속됩니다.
- 시스템 라이트와 다크 모드 모두 파란색을 사용합니다. 테마를 바꿔도 재생 버튼 크기가 유지됩니다.
- 구간을 눌러 시간을 확인하고 음악 플레이어의 게인을 1 dB씩 조절할 수 있습니다.

### Installation

5.5.0은 개발판 채널에서, 그 이전 버전은 DMG로 5.5.1을 설치하세요. 5.5.1과 첫 베타에서는 **설정 → 업데이트 → 베타**에서 `1.1.0-beta0`을 먼저 설치해야 이후 버전을 찾을 수 있습니다. 공증을 받지 않아 첫 실행이 차단될 수 있습니다.

## ja

Cinder は Mac 用のオーディオバーンインアプリです。スピーカーで音楽を聴きながら、USB DAC につないだイヤホンをバーンインできます。

**5.5.0 以前** では先に [5.5.1](https://github.com/alienatiz/Cinder/releases/tag/test-1.0.0-dev-5.5.1-11a24de) をインストールしてください。

- ステレオ USB DAC を外すと一時的にスピーカーへ切り替わる問題を修正しました。切断時はプランが終了します。
- `quickset` は待機中のアプリの出力とゲインを使います。プレーヤーを開いた後にターミナルを閉じても再生が続きます。
- システムのライトとダークの両方で青を使い、テーマ変更時も再生ボタンのサイズを維持します。
- 区間をタップして時間を確認し、音楽プレーヤーのゲインを 1 dB ずつ調整できます。

### Installation

5.5.0 は開発版チャンネルから、それ以前は DMG で 5.5.1 に更新します。5.5.1 と最初のベータ版では、**設定 → アップデート → ベータ版** で先に `1.1.0-beta0` をインストールすると、以降の更新を確認できます。未公証のため初回起動がブロックされる場合があります。
