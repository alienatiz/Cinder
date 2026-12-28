# 1.1.0-beta0

Previous commit 1fedf8a3498878aa8ad8fabeec818f2d561f4af8
- 17f61957580d3c59c193028f63b77bc4ad78cb5a Update compatibility and release links
- d9776f78d8e7de71292bdb644612772eab5a0e37 Themes, controls and Terminal access
- 8358f3aad96404ff6a815ae44c37f696b44f7085 CLI selection and session controls
- 1c30385b912e5dad501bdfd6bfa3a88413b50395 USB audio routing and device checks
- HEAD Updates and release notes

## en

Cinder is an audio burn-in app for Mac. Listen on your speakers while Cinder plays through a USB DAC.

- Unplugging a stereo USB DAC could briefly route burn-in to the speakers. Cinder now stops the plan on disconnect.
- `quickset` uses the idle app’s output and gain. Closing Terminal after opening the player keeps playback running.
- System themes use blue in light and dark mode. Playback controls keep the same size across themes.
- Tap a stage to see its duration or adjust the music player gain in 1 dB steps.

### Installation

- Choose **Beta** in **Settings → Updates**, then click **Check for Updates**.
- To install manually, finish playback, quit with **⌘Q** and copy **Cinder (Beta)** to Applications.
- These ad hoc packages lack Developer ID signing and notarization. macOS may block first launch.
- Desktop widgets are excluded. Long sessions and macOS 14, 15 and 26 still need testing.

## ko

Cinder는 Mac용 오디오 번인 앱입니다. Mac 스피커로 음악을 들으면서 USB DAC에 연결한 이어폰만 번인할 수 있습니다.

- 스테레오 USB DAC를 뽑을 때 소리가 잠시 스피커로 넘어가던 문제를 수정했습니다. 연결이 끊기면 번인이 종료됩니다.
- `quickset`이 대기 중인 앱의 출력과 게인을 사용합니다. 플레이어를 연 뒤 터미널을 닫아도 재생이 계속됩니다.
- 시스템 라이트와 다크 모드 모두 파란색을 사용합니다. 테마를 바꿔도 재생 버튼 크기가 유지됩니다.
- 구간을 눌러 시간을 확인하고 음악 플레이어의 게인을 1 dB씩 조절할 수 있습니다.

### Installation

**설정 → 업데이트**에서 **개발판**을 선택하고 **업데이트 확인**을 누르세요. 이전 버전에서는 채널명이 **베타**일 수 있습니다.

직접 설치하려면 재생이 끝난 뒤 **⌘Q**로 종료하고 **Cinder (Beta)**를 응용 프로그램 폴더에 복사하세요. 공증을 받지 않아 첫 실행이 차단될 수 있습니다.

## ja

Cinder は Mac 用のオーディオバーンインアプリです。スピーカーで音楽を聴きながら、USB DAC につないだイヤホンをバーンインできます。

- ステレオ USB DAC を外すと一時的にスピーカーへ切り替わる問題を修正しました。切断時はプランが終了します。
- `quickset` は待機中のアプリの出力とゲインを使います。プレーヤーを開いた後にターミナルを閉じても再生が続きます。
- システムのライトとダークの両方で青を使い、テーマ変更時も再生ボタンのサイズを維持します。
- 区間をタップして時間を確認し、音楽プレーヤーのゲインを 1 dB ずつ調整できます。

### Installation

**設定 → アップデート** で **ベータ版** を選び、**アップデートを確認** をクリックします。

手動でインストールする場合は再生が終わったら **⌘Q** で終了し、**Cinder (Beta)** を「アプリケーション」にコピーします。未公証のため初回起動がブロックされる場合があります。
