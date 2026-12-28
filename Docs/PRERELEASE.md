# 1.1.0-beta

Previous commit c13ab585f46fdc1ad0510a6f254bc76fac411217

## en

**Terminal controls** are available to try in this beta. Official support is planned for a future release. Choose Settings → Terminal → Open in Terminal. Use `ui` or `compact` to open the running session. Finish playback before installing an update.

### Moving to Beta

- Download this beta manually if you use `1.0.0-dev`. Finish playback and quit the previous copy before installing. Your settings and session history carry over.
- Choose Beta in Settings → Updates for published betas only. To move to `1.1.0` when it ships, choose Stable. Changing channels leaves playback running.
- Run `cinder iem` to add, use, edit or delete profiles and link gain presets. Use ↑/↓ and Space to select a profile or an output in `cinder set-dac`.

### Separate audio outputs

- Select a DAC in Cinder and use your speakers for other apps. If the DAC disconnects, playback stops. Open Output → Output changes to review the last 30 changes.

### Light themes and meters

- System in light mode uses blue for the progress ring, playback controls and meters. Cinder Light keeps orange accents. Switching between Peak/RMS and Spectrum keeps the gain controls in place.

### Standalone burn-in

- From the app’s Contents/MacOS directory, run `./Cinder devices` to find your output. Remove earphones and lower the Mac and DAC volume before starting.
- Replace the name in `./Cinder run --device "USB DAC" --minutes 15 --gain -45` with the exact output name. The default signal is pink noise. Press Control-C to stop.
- One process owns the history. Quit the app before a standalone run. Your saved output, gain and plan stay unchanged.

### Control a running session

- Use `cinder quickset` to choose an output, gain, signal, track and duration. Confirm the summary before playback.
- Register the command in Settings → Terminal. Use `cinder` to open the app and `cinder cli` for the prompt. The button in Settings works without registration.
- Use `./Cinder status` to check the elapsed time, gain and output. Use `pause`, `resume` or `stop` for an active burn-in.
- To run the plan configured in the app, choose the output in Cinder, set gain to −30 dB or lower, then use `./Cinder start --device "USB DAC"` with the matching name. Check the status again after preparation.

## ko

**터미널 제어**는 이번 베타에서 미리 사용할 수 있으며 향후 버전에서 정식 지원할 예정입니다. 설정 → 터미널 → 터미널에서 열기를 선택하세요. `ui` 또는 `compact`로 진행 중인 번인을 화면에서 제어할 수 있습니다. 업데이트 설치는 재생이 끝난 뒤 진행하세요.

### 베타로 전환

- `1.0.0-dev`에서는 이번 베타를 직접 내려받으세요. 재생을 마치고 기존 앱을 종료한 뒤 설치하면 설정과 실행 기록이 유지됩니다.
- 설정 → 업데이트에서 베타를 선택하면 공개된 베타 버전만 확인합니다. `1.1.0`이 출시되면 정식판을 선택해 업데이트하세요. 채널을 바꿔도 재생은 계속됩니다.
- `cinder iem`에서 이어폰 프로필을 추가, 선택, 수정, 삭제하거나 게인 프리셋을 연결할 수 있습니다. 프로필과 `cinder set-dac`의 출력 장치는 방향키와 스페이스바로 선택합니다.

### 출력 장치 고정

- Cinder에서 DAC를 선택하면 다른 앱은 Mac 스피커로 들을 수 있습니다. DAC가 분리되면 번인이 멈춥니다. 출력 → 출력 변경 기록에서 최근 30건을 확인하세요.

### 라이트 테마와 미터

- 시스템 라이트에서는 진행 링과 재생 버튼, 미터가 파란색으로 표시됩니다. Cinder Light는 주황색을 유지합니다. Peak/RMS와 스펙트럼을 전환해도 게인 조절 위치가 바뀌지 않습니다.

### 창 없이 번인 실행

- 앱의 Contents/MacOS 폴더에서 `./Cinder devices`로 출력 장치 이름을 확인하세요. 이어폰을 귀에서 빼고 Mac과 DAC의 음량을 낮추세요.
- `./Cinder run --device "USB DAC" --minutes 15 --gain -45`에서 장치 이름을 바꿔 실행하세요. 기본 신호는 핑크 계열 노이즈입니다. Control-C로 정지합니다.
- 번인 기록을 보호하려면 단독 실행 전에 앱을 종료하세요. 앱에 저장한 출력과 게인, 실행 계획은 유지됩니다.

### 진행 중인 번인 제어

- `cinder quickset`으로 출력 장치, 게인, 신호, 곡과 시간을 고르고 마지막에 확인하면 번인이 시작됩니다.
- 설정 → 터미널에서 명령어를 등록하면 `cinder`로 앱을, `cinder cli`로 명령줄을 엽니다. 등록 없이 설정의 버튼으로도 열 수 있습니다.
- `./Cinder status`로 경과 시간과 게인, 출력을 확인하세요. 번인 중에는 `pause`, `resume`, `stop`으로 일시정지, 재개, 정지할 수 있습니다.
- 앱에서 설정한 계획을 실행하려면 게인을 −30 dB 이하로 낮추고 `./Cinder start --device "USB DAC"`에 앱에서 선택한 장치 이름을 입력하세요. 준비가 끝나면 상태를 다시 확인하세요.

## ja

**ターミナル操作**は今回のベータ版で試せます。正式サポートは今後のバージョンで予定しています。設定 → ターミナル → ターミナルで開くを選びます。`ui` または `compact` で実行中のセッションを表示できます。アップデートは再生終了後に行ってください。

### ベータ版への移行

- `1.0.0-dev` をお使いの場合は、このベータ版を手動でダウンロードしてください。再生を終えて以前のアプリを終了してからインストールします。設定と履歴は引き継がれます。
- 設定 → 更新 でベータ版を選ぶと、公開済みのベータ版だけを確認します。`1.1.0` の公開後に移行するには正式版を選びます。切り替えても再生は続きます。
- `cinder iem` でプロファイルを追加、選択、編集、削除し、ゲインプリセットを関連付けられます。プロファイルや `cinder set-dac` の出力先は矢印キーとスペースキーで選びます。

### 出力先を固定

- CinderでDACを選び、ほかのアプリではMacのスピーカーを使えます。DACを外すと再生が止まります。出力 → 出力履歴で直近30件を確認できます。

### ライト表示とメーター

- システムのライト表示では、進捗リング、再生ボタン、メーターが青になります。Cinder Lightはオレンジのままです。Peak/RMSとスペクトラムを切り替えてもゲインの操作位置は変わりません。

### ウインドウなしで実行

- アプリの Contents/MacOS フォルダで `./Cinder devices` を実行し、出力先を確認します。イヤホンを耳から外し、Mac と DAC の音量を下げてください。
- `./Cinder run --device "USB DAC" --minutes 15 --gain -45` の機器名を置き換えて実行します。既定の信号はピンクノイズです。Control-C で停止します。
- 履歴を保護するため、単独実行の前にアプリを終了してください。アプリに保存した出力、ゲイン、プランは維持されます。

### 実行中のセッションを操作

- `cinder quickset` で出力先、ゲイン、信号、曲、時間を選び、内容を確認してから開始できます。
- 設定 → ターミナルでコマンドを登録すると、`cinder` でアプリを、`cinder cli` でコマンド入力を開けます。設定のボタンは登録なしで使えます。
- `./Cinder status` で経過時間、ゲイン、出力先を確認します。再生中は `pause`、`resume`、`stop` で一時停止、再開、停止できます。
- アプリのプランを開始するときはゲインを −30 dB 以下にし、`./Cinder start --device "USB DAC"` に選択中の出力名を指定してください。準備が終わったら状態を確認してください。
