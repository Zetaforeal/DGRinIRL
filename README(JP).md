## PUKEY GODDESS SHOT TRICK リアルパーティー用エンタメモード Mod (PartyMode)

> **【非公式ファンメイド二次創作 & AI支援生成に関する表示】**  
> 本Modはファンが制作した非公式の二次創作物であり、**AI支援プログラミングによって生成されています**。WHO YOU / Alliance Arts Inc. とは一切関係がなく、公式の承認も受けておらず、いかなる公式コンテンツを代表するものでもありません。動作には正規版の『PUKEY GODDESS SHOT TRICK』が必要です。ゲーム内の飲酒描写はすべてフィクションですので、現実では真似しないでください。20歳未満の方、またはお住まいの地域の法定飲酒年齢に達していない方の飲酒は禁止です。
>
> **[Unofficial Fan-made Derivative Work & AI-Generated Notice]**  
> This mod is an unofficial fan-made derivative work **created with AI code generation** and is not affiliated with or endorsed by WHO YOU / Alliance Arts Inc., nor does it represent any official content. It requires a legitimate copy of PUKEY GODDESS SHOT TRICK. All drinking in the game is fictional. Do not imitate it in real life. No drinking under 20 or under your local legal drinking age.

---

### 機能紹介

本Modは **RE-UE4SS (v4.0.0+ UE 5.8 実験版)** をベースに開発された、Luaのみで実装されたModです。ゲーム本体や公式素材は一切含まず、いつでもアンインストールやワンタッチでの復元ができます。

1. **メインメニューのワンタッチ切り替え(取り消し可能)**:
   - タイトル画面の左上に、独立したネイティブUMGボタン(`エンタメモード [オフ]` / `エンタメモード [オン]`)を表示します。オフの間は、原作の動作に一切干渉しません。
   - ボタンや字幕の表示言語は、設定ファイルの `language` で中国語(`"zh"`、デフォルト)・英語(`"en"`)・日本語(`"ja"`)から選べます。日本語で遊ぶ場合は `"ja"` に変更してください。
2. **中国国家標準に基づくアルコール度数計算と、`F5` によるゲーム中のホットリロード (`PartyMode/party_config.json`)**:
   - 中国の白酒の国家標準に基づくアルコール度数(体積分率 `% vol`)を採用し、最大杯数(整数)$N_{\max} = \max(1, \lfloor A_{\max} / A_{\text{cup}} \rfloor)$ を自動計算します。
   - **1:1のわかりやすい杯数対応**:プレイヤーの酒量上限は $N_{\max}$ にそのまま設定されます(ゲーム内の酔い度1ポイント = 1杯)。悪魔の1ラウンドあたりの上限は、プレイヤー上限の半分 $\max(1, \lfloor N_{\max} / 2 \rfloor)$ です。最後の一口で上限を超える場合は、自動的に上限値に収めます。
   - ゲーム中いつでも `party_config.json` を編集し、**`F5`** を押せばホットリロードされ、上限が更新されます。上限を下げた結果、すでに飲んだ杯数が上限に達した場合は、自動的に敗北と判定されます。
3. **プレイヤーの酔い度は増える一方**:
   - 酔い度を下げる効果は悪魔にのみ有効です。プレイヤーに対しては一律で遮断され、効果がゼロになります。
4. **3ラウンド連続の勝ち抜き戦と、敗北時のトイレのドアからの痕跡を残さない退出**:
   - 悪魔は、酔いつぶれるたびに酔い度がリセットされて次のラウンドに進みます。一方、プレイヤーの酔い度はラウンドをまたいで必ず引き継がれます。`target_knockouts`(デフォルトは3)ラウンド連続で酔いつぶすと、最終的な勝利となります。
   - プレイヤーが上限まで飲むと、原作の敗北演出からトイレへ向かうまでの流れがそのまますべて再生されます。トイレのドア(`DoorToToilet`)を操作した瞬間に、元のセーブデータが自動で復元され、メインメニューに戻ります。
5. **フォルダ単位のセーブデータバックアップ、クラッシュからの自動復旧、`F12` による緊急リセット**:
   - Steam正式版のセーブデータフォルダ `AppData\LocalLow\AllianceArts\PUKEY_GODDESS_SHOT_TRICK` を自動で特定します(見つからない場合は `Saved\SaveGames` を使用)。新規プレイヤーの空フォルダ(`EMPTY_INIT`)と既存のセーブデータ(`BACKUP_OK`)の両方について、`.lock` を用いたアトミックなバックアップと、クラッシュ後の自動復元に対応しています。
   - いつでも **`F12`**(設定ファイルの `panic_key` で変更可能)を押せば、Modの無効化、UIの消去、元の上限とセーブデータファイルの復元、メインメニューへの復帰を一括で行えます。
6. **起動時の警告画面のフリーズを防ぐウォッチドッグ**:
   - `UBCS_BootNoticeWidget` のフリーズを自動検出し、メインメニューに復帰させます。また、起動中のフォーカス競合を避けるため、自動復旧時の復元処理は遅らせて実行します。

---

### 設定ファイルの説明 (`PartyMode/party_config.json`)

```json
{
  "max_degree": 52.0,
  "max_vol_ml": 250.0,
  "cup_degree": 40.0,
  "cup_vol_ml": 5.0,
  "target_knockouts": 3,
  "panic_key": "F12",
  "language": "zh"
}
```

| 項目 | 説明 | デフォルト値 |
| :--- | :--- | :--- |
| `max_degree` | プレイヤーが耐えられる最大アルコール度数(中国国家標準 `% vol`) | `52.0` |
| `max_vol_ml` | プレイヤーが耐えられる最大量(ミリリットル) | `250.0` |
| `cup_degree` | 実際に飲むお酒の度数(`% vol`) | `40.0` |
| `cup_vol_ml` | 1杯あたりの量(ミリリットル) | `5.0` |
| `target_knockouts` | 悪魔を連続で酔いつぶす必要があるラウンド数 | `3` |
| `panic_key` | セーブデータを復元し、Modを無効化する緊急ショートカットキー | `"F12"` |
| `language` | ゲーム内の表示言語：`"zh"`(中国語)/ `"en"`(英語)/ `"ja"`(日本語) | `"zh"` |

> 実際のお酒を使用してこのゲームを行う場合は、`max_vol_ml` の設定値にくれぐれも注意し、無理のない範囲で楽しむようにしてください。

---

### インストール方法

#### 事前準備(Windows・Linux共通)
1. [RE-UE4SS experimental-latest](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/experimental-latest) から、UE 5.8に対応した最新の **`UE4SS_v4.0.0-*.zip`** をダウンロードします(デバッグ版の `zDEV` はダウンロードしないでください)。
2. Steamでゲームのインストールフォルダを開きます。ゲームを右クリック → **管理** → **ローカルファイルを閲覧** を選び、次のフォルダに移動します。
   ```text
   PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/
   ```

---

#### Windowsでのインストール手順

1. **RE-UE4SSをインストールする**:  
   ダウンロードした `UE4SS_v4.0.0-*.zip` を上記の `Binaries\Win64\` フォルダに展開し、`dwmapi.dll` と `ue4ss\` フォルダがあることを確認します。
2. **競合する内蔵Modを無効化し、本Modを有効化する**:  
   メモ帳で `Binaries\Win64\ue4ss\Mods\mods.txt` を開きます。本ゲームの起動時クラッシュの原因になりやすい次の3つの内蔵Modを `0` に変更し、`; Built-in keybinds` の前に `PartyMode : 1` を追加します。
   ```ini
   CheatManagerEnablerMod : 0
   ConsoleCommandsMod : 0
   ConsoleEnablerMod : 0
   SplitScreenMod : 0
   LineTraceMod : 0
   BPML_GenericFunctions : 1
   BPModLoaderMod : 1
   PartyMode : 1

   ; Built-in keybinds, do not move up!
   Keybinds : 1
   ```
3. **PartyMode Modを配置する**:  
   本リポジトリ(またはReleaseの圧縮ファイル)をダウンロードし、**`PartyMode`** フォルダを丸ごと次の場所にコピーします。
   ```text
   Binaries\Win64\ue4ss\Mods\PartyMode\
   ```
   フォルダ内に `enabled.txt`、`party_config.json`、`Scripts\main.lua` があることを確認してください。
4. **ゲームを起動する**:  
   Steamから通常どおりゲームを起動すると、タイトル画面の左上に `エンタメモード [オフ]` ボタンが表示されます(`language` が `"ja"` の場合。デフォルトの `"zh"` では `娱乐模式 [已关闭]` と表示されます)。

---

#### Linux (Steam Proton / SteamOS) でのインストール手順

1. **RE-UE4SSをインストールする**:  
   `UE4SS_v4.0.0-*.zip` をゲームフォルダの `PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/` に展開します(Linuxのパスは大文字と小文字が区別されるので注意してください)。
   - 標準のSteam:`~/.local/share/Steam/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/`
   - Flatpak版Steam:`~/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/`
2. **競合する内蔵Modを無効化し、本Modを有効化する**:  
   `Win64/ue4ss/Mods/mods.txt` を編集し、Windowsと同様に `CheatManagerEnablerMod`、`ConsoleCommandsMod`、`ConsoleEnablerMod` を `0` に設定して、`PartyMode : 1` を追加します(記述例は上記と同じ)。
3. **Steam Protonの起動オプションを設定する(必須)**:  
   Steamでゲームを右クリック → **プロパティ** → **一般** → **起動オプション** に、次の内容を入力します。
   ```text
   WINEDLLOVERRIDES="dwmapi=n,b" %command%
   ```
   (この設定がないと、Wine/Protonが `dwmapi.dll` を無視し、UE4SSが読み込まれません。)
4. **Modを一括デプロイする**:  
   本リポジトリをクローンし、付属のデプロイスクリプトを実行します(標準のSteamとFlatpak版Steamのパスを自動検出します)。
   ```bash
   git clone https://github.com/Zetaforeal/PGSTinIRL.git
   cd PGSTinIRL
   ./deploy.sh --no-watch
   ```
   デプロイ後に `UE4SS.log` をリアルタイムで監視したい場合は、`./deploy.sh` をそのまま実行してください。編集済みの `party_config.json` を残したい場合は、`--keep-config` を付けてください。

---

### アンインストール方法

- `Binaries/Win64/ue4ss/Mods/PartyMode/` フォルダを削除し、`mods.txt` から `PartyMode : 1` を削除すれば、本Modを完全にアンインストールできます。
- RE-UE4SSも一緒にアンインストールする場合は、`Binaries/Win64/dwmapi.dll` と `Binaries/Win64/ue4ss/` フォルダを削除してください。

---

### オープンソースライセンス

本プロジェクトのコードは [MIT License](LICENSE) のもとで公開されています。内蔵のJSON解析ライブラリには [rxi/json.lua](https://github.com/rxi/json.lua)(MIT License)を使用しています。